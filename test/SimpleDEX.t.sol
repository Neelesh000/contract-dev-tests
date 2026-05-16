// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";
import "../src/SimpleDEX.sol";

contract SimpleDEXTest is Test {
    MockERC20 tokenA;
    MockERC20 tokenB;
    SimpleDEX dex;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    uint256 constant INITIAL_A = 1_000_000e18;
    uint256 constant INITIAL_B = 2_000_000e18; // tokenB is 2x priced
    uint256 constant SWAP_AMOUNT = 1_000e18;

    function setUp() public {
        tokenA = new MockERC20("Token A", "TKA", 100_000_000e18);
        tokenB = new MockERC20("Token B", "TKB", 100_000_000e18);
        dex = new SimpleDEX(address(tokenA), address(tokenB));

        // Seed alice
        tokenA.transfer(alice, 10_000_000e18);
        tokenB.transfer(alice, 10_000_000e18);

        // Seed bob
        tokenA.transfer(bob, 5_000_000e18);
        tokenB.transfer(bob, 5_000_000e18);

        // Alice provides initial liquidity
        vm.startPrank(alice);
        tokenA.approve(address(dex), type(uint256).max);
        tokenB.approve(address(dex), type(uint256).max);
        dex.addLiquidity(INITIAL_A, INITIAL_B, 0, 0);
        vm.stopPrank();
    }

    // ── Liquidity ─────────────────────────────────────────────────────────────

    function test_InitialLiquidity() public view {
        (uint256 rA, uint256 rB) = dex.getReserves();
        assertEq(rA, INITIAL_A);
        assertEq(rB, INITIAL_B);
        assertGt(dex.totalShares(), 0);
        assertGt(dex.shares(alice), 0);
    }

    function test_AddLiquidity_Second() public {
        uint256 addA = 100_000e18;
        uint256 addB = 200_000e18; // must match ratio

        vm.startPrank(bob);
        tokenA.approve(address(dex), type(uint256).max);
        tokenB.approve(address(dex), type(uint256).max);
        (uint256 usedA, uint256 usedB,) = dex.addLiquidity(addA, addB, 0, 0);
        vm.stopPrank();

        assertEq(usedA, addA);
        assertApproxEqRel(usedB, addB, 1e15);
    }

    function test_RemoveLiquidity() public {
        uint256 sharesToBurn = dex.shares(alice) / 2;
        uint256 totalSharesBefore = dex.totalShares();

        vm.prank(alice);
        (uint256 reclaimedA, uint256 reclaimedB) = dex.removeLiquidity(sharesToBurn, 0, 0);

        assertGt(reclaimedA, 0);
        assertGt(reclaimedB, 0);
        assertEq(dex.totalShares(), totalSharesBefore - sharesToBurn);
    }

    function test_Revert_RemoveLiquidity_InsufficientShares() public {
        vm.prank(bob);
        vm.expectRevert(SimpleDEX.InsufficientShares.selector);
        dex.removeLiquidity(1, 0, 0);
    }

    function test_Revert_AddLiquidity_SlippageExceeded() public {
        vm.startPrank(bob);
        tokenA.approve(address(dex), type(uint256).max);
        tokenB.approve(address(dex), type(uint256).max);
        // Provide less tokenB than required but set a too-high min
        vm.expectRevert(SimpleDEX.SlippageExceeded.selector);
        dex.addLiquidity(1_000e18, 1e18, 1_000e18, 0); // amountAMin too high for the optimal
        vm.stopPrank();
    }

    // ── Swaps ─────────────────────────────────────────────────────────────────

    function test_SwapAForB() public {
        uint256 bobBBefore = tokenB.balanceOf(bob);

        vm.startPrank(bob);
        tokenA.approve(address(dex), SWAP_AMOUNT);
        uint256 amountOut = dex.swap(address(tokenA), SWAP_AMOUNT, 0);
        vm.stopPrank();

        assertGt(amountOut, 0);
        assertEq(tokenB.balanceOf(bob), bobBBefore + amountOut);
    }

    function test_SwapBForA() public {
        uint256 bobABefore = tokenA.balanceOf(bob);

        vm.startPrank(bob);
        tokenB.approve(address(dex), SWAP_AMOUNT);
        uint256 amountOut = dex.swap(address(tokenB), SWAP_AMOUNT, 0);
        vm.stopPrank();

        assertGt(amountOut, 0);
        assertEq(tokenA.balanceOf(bob), bobABefore + amountOut);
    }

    function test_Revert_Swap_InvalidToken() public {
        address fake = makeAddr("fake");
        vm.prank(bob);
        vm.expectRevert(SimpleDEX.InvalidToken.selector);
        dex.swap(fake, SWAP_AMOUNT, 0);
    }

    function test_Revert_Swap_SlippageExceeded() public {
        vm.startPrank(bob);
        tokenA.approve(address(dex), SWAP_AMOUNT);
        vm.expectRevert(SimpleDEX.SlippageExceeded.selector);
        dex.swap(address(tokenA), SWAP_AMOUNT, type(uint256).max);
        vm.stopPrank();
    }

    function test_Revert_Swap_ZeroAmount() public {
        vm.prank(bob);
        vm.expectRevert(SimpleDEX.ZeroAmount.selector);
        dex.swap(address(tokenA), 0, 0);
    }

    // ── Constant product invariant ────────────────────────────────────────────

    function test_ConstantProductMaintained() public {
        (uint256 rABefore, uint256 rBBefore) = dex.getReserves();
        uint256 kBefore = rABefore * rBBefore;

        vm.startPrank(bob);
        tokenA.approve(address(dex), SWAP_AMOUNT);
        dex.swap(address(tokenA), SWAP_AMOUNT, 0);
        vm.stopPrank();

        (uint256 rAAfter, uint256 rBAfter) = dex.getReserves();
        uint256 kAfter = rAAfter * rBAfter;

        // k should increase (fee accrues to LPs)
        assertGe(kAfter, kBefore);
    }

    // ── getAmountOut ──────────────────────────────────────────────────────────

    function test_GetAmountOut_Symmetry() public view {
        uint256 out1 = dex.getAmountOut(SWAP_AMOUNT, INITIAL_A, INITIAL_B);
        uint256 out2 = dex.getAmountOut(SWAP_AMOUNT, INITIAL_B, INITIAL_A);
        // With 2:1 reserve ratio, swapping A→B yields more than B→A
        assertGt(out1, out2);
    }

    // ── Fuzz ──────────────────────────────────────────────────────────────────

    function testFuzz_Swap_DoesNotDrainReserves(uint256 swapIn) public {
        swapIn = bound(swapIn, 1e15, 50_000e18); // cap at 5% of reserve

        vm.startPrank(bob);
        tokenA.approve(address(dex), swapIn);
        dex.swap(address(tokenA), swapIn, 0);
        vm.stopPrank();

        (uint256 rA, uint256 rB) = dex.getReserves();
        assertGt(rA, 0);
        assertGt(rB, 0);
    }

    function testFuzz_AddRemoveLiquidity_RoundTrip(uint256 addA) public {
        addA = bound(addA, 1e18, 500_000e18);
        uint256 addB = (addA * INITIAL_B) / INITIAL_A;

        vm.startPrank(bob);
        tokenA.approve(address(dex), addA);
        tokenB.approve(address(dex), addB);
        (,, uint256 sharesMinted) = dex.addLiquidity(addA, addB, 0, 0);

        uint256 aBalBefore = tokenA.balanceOf(bob);
        uint256 bBalBefore = tokenB.balanceOf(bob);
        dex.removeLiquidity(sharesMinted, 0, 0);
        vm.stopPrank();

        // Should get back within 0.1% of what was deposited (fee-free LP round-trip)
        assertApproxEqRel(tokenA.balanceOf(bob), aBalBefore + addA, 1e15);
        assertApproxEqRel(tokenB.balanceOf(bob), bBalBefore + addB, 1e15);
    }
}
