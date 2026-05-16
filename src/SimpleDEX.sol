// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./interfaces/IERC20.sol";

/// @notice Constant-product AMM (x*y=k) for a single token pair.
///         LP shares are tracked internally; no separate LP token is minted.
contract SimpleDEX {
    IERC20 public immutable tokenA;
    IERC20 public immutable tokenB;

    uint256 public reserveA;
    uint256 public reserveB;
    uint256 public totalShares;

    mapping(address => uint256) public shares;

    uint256 public constant FEE_BPS = 30;   // 0.30 % swap fee
    uint256 public constant BPS = 10_000;

    event LiquidityAdded(address indexed provider, uint256 amountA, uint256 amountB, uint256 sharesMinted);
    event LiquidityRemoved(address indexed provider, uint256 amountA, uint256 amountB, uint256 sharesBurned);
    event Swap(address indexed user, address tokenIn, uint256 amountIn, uint256 amountOut);

    error ZeroAmount();
    error InsufficientLiquidity();
    error InsufficientShares();
    error SlippageExceeded();
    error InvalidToken();

    constructor(address _tokenA, address _tokenB) {
        tokenA = IERC20(_tokenA);
        tokenB = IERC20(_tokenB);
    }

    // ── View ────────────────────────────────────────────────────────────────

    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        public
        pure
        returns (uint256 amountOut)
    {
        if (amountIn == 0) revert ZeroAmount();
        if (reserveIn == 0 || reserveOut == 0) revert InsufficientLiquidity();
        uint256 amountInWithFee = amountIn * (BPS - FEE_BPS);
        amountOut = (amountInWithFee * reserveOut) / (reserveIn * BPS + amountInWithFee);
    }

    function getReserves() external view returns (uint256 _reserveA, uint256 _reserveB) {
        return (reserveA, reserveB);
    }

    // ── Liquidity ────────────────────────────────────────────────────────────

    /// @notice Add liquidity. First provider sets the price; subsequent providers must
    ///         match the current ratio (amountBMax is used as the cap).
    function addLiquidity(uint256 amountADesired, uint256 amountBDesired, uint256 amountAMin, uint256 amountBMin)
        external
        returns (uint256 amountA, uint256 amountB, uint256 sharesMinted)
    {
        if (totalShares == 0) {
            amountA = amountADesired;
            amountB = amountBDesired;
            sharesMinted = _sqrt(amountA * amountB);
        } else {
            uint256 amountBOptimal = (amountADesired * reserveB) / reserveA;
            if (amountBOptimal <= amountBDesired) {
                if (amountBOptimal < amountBMin) revert SlippageExceeded();
                amountA = amountADesired;
                amountB = amountBOptimal;
            } else {
                uint256 amountAOptimal = (amountBDesired * reserveA) / reserveB;
                if (amountAOptimal < amountAMin) revert SlippageExceeded();
                amountA = amountAOptimal;
                amountB = amountBDesired;
            }
            sharesMinted = _min(
                (amountA * totalShares) / reserveA,
                (amountB * totalShares) / reserveB
            );
        }

        if (sharesMinted == 0) revert ZeroAmount();
        tokenA.transferFrom(msg.sender, address(this), amountA);
        tokenB.transferFrom(msg.sender, address(this), amountB);

        reserveA += amountA;
        reserveB += amountB;
        totalShares += sharesMinted;
        shares[msg.sender] += sharesMinted;

        emit LiquidityAdded(msg.sender, amountA, amountB, sharesMinted);
    }

    /// @param shareAmount LP shares to burn.
    function removeLiquidity(uint256 shareAmount, uint256 amountAMin, uint256 amountBMin)
        external
        returns (uint256 amountA, uint256 amountB)
    {
        if (shareAmount == 0) revert ZeroAmount();
        if (shares[msg.sender] < shareAmount) revert InsufficientShares();

        amountA = (shareAmount * reserveA) / totalShares;
        amountB = (shareAmount * reserveB) / totalShares;

        if (amountA < amountAMin || amountB < amountBMin) revert SlippageExceeded();

        shares[msg.sender] -= shareAmount;
        totalShares -= shareAmount;
        reserveA -= amountA;
        reserveB -= amountB;

        tokenA.transfer(msg.sender, amountA);
        tokenB.transfer(msg.sender, amountB);

        emit LiquidityRemoved(msg.sender, amountA, amountB, shareAmount);
    }

    // ── Swap ─────────────────────────────────────────────────────────────────

    /// @param tokenIn  Must be tokenA or tokenB.
    /// @param amountIn Exact input amount.
    /// @param amountOutMin Minimum output (slippage guard).
    function swap(address tokenIn, uint256 amountIn, uint256 amountOutMin) external returns (uint256 amountOut) {
        if (amountIn == 0) revert ZeroAmount();
        if (reserveA == 0 || reserveB == 0) revert InsufficientLiquidity();

        bool aToB = tokenIn == address(tokenA);
        if (!aToB && tokenIn != address(tokenB)) revert InvalidToken();

        (uint256 reserveIn, uint256 reserveOut) = aToB ? (reserveA, reserveB) : (reserveB, reserveA);
        amountOut = getAmountOut(amountIn, reserveIn, reserveOut);

        if (amountOut < amountOutMin) revert SlippageExceeded();

        IERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn);

        if (aToB) {
            reserveA += amountIn;
            reserveB -= amountOut;
            tokenB.transfer(msg.sender, amountOut);
        } else {
            reserveB += amountIn;
            reserveA -= amountOut;
            tokenA.transfer(msg.sender, amountOut);
        }

        emit Swap(msg.sender, tokenIn, amountIn, amountOut);
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    function _sqrt(uint256 y) internal pure returns (uint256 z) {
        if (y > 3) {
            z = y;
            uint256 x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
