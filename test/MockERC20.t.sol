// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";

contract MockERC20Test is Test {
    MockERC20 token;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    uint256 constant INITIAL = 1_000_000e18;

    function setUp() public {
        token = new MockERC20("Test Token", "TST", INITIAL);
    }

    // ── Basic ERC20 ──────────────────────────────────────────────────────────

    function test_InitialState() public view {
        assertEq(token.totalSupply(), INITIAL);
        assertEq(token.balanceOf(address(this)), INITIAL);
        assertEq(token.name(), "Test Token");
        assertEq(token.symbol(), "TST");
        assertEq(token.decimals(), 18);
    }

    function test_Transfer() public {
        token.transfer(alice, 100e18);
        assertEq(token.balanceOf(alice), 100e18);
        assertEq(token.balanceOf(address(this)), INITIAL - 100e18);
    }

    function test_TransferFrom() public {
        token.approve(alice, 50e18);
        vm.prank(alice);
        token.transferFrom(address(this), bob, 50e18);
        assertEq(token.balanceOf(bob), 50e18);
        assertEq(token.allowance(address(this), alice), 0);
    }

    function test_Revert_TransferInsufficientBalance() public {
        vm.expectRevert(MockERC20.InsufficientBalance.selector);
        token.transfer(alice, INITIAL + 1);
    }

    function test_Revert_TransferFromInsufficientAllowance() public {
        token.approve(alice, 10e18);
        vm.prank(alice);
        vm.expectRevert(MockERC20.InsufficientAllowance.selector);
        token.transferFrom(address(this), bob, 11e18);
    }

    function test_Revert_TransferToZeroAddress() public {
        vm.expectRevert(MockERC20.ZeroAddress.selector);
        token.transfer(address(0), 1e18);
    }

    // ── Mint / Burn ──────────────────────────────────────────────────────────

    function test_Mint() public {
        token.mint(alice, 500e18);
        assertEq(token.balanceOf(alice), 500e18);
        assertEq(token.totalSupply(), INITIAL + 500e18);
    }

    function test_Revert_MintUnauthorized() public {
        vm.prank(alice);
        vm.expectRevert(MockERC20.Unauthorized.selector);
        token.mint(alice, 1e18);
    }

    function test_Burn() public {
        token.burn(100e18);
        assertEq(token.totalSupply(), INITIAL - 100e18);
    }

    function test_Revert_BurnInsufficientBalance() public {
        vm.expectRevert(MockERC20.InsufficientBalance.selector);
        token.burn(INITIAL + 1);
    }

    // ── Unlimited allowance ──────────────────────────────────────────────────

    function test_UnlimitedAllowance_DoesNotDecrement() public {
        token.approve(alice, type(uint256).max);
        vm.prank(alice);
        token.transferFrom(address(this), bob, 1e18);
        assertEq(token.allowance(address(this), alice), type(uint256).max);
    }

    // ── Fuzz ─────────────────────────────────────────────────────────────────

    function testFuzz_Transfer(address to, uint256 amount) public {
        vm.assume(to != address(0) && to != address(this));
        amount = bound(amount, 1, INITIAL);
        token.transfer(to, amount);
        assertEq(token.balanceOf(to), amount);
    }

    function testFuzz_MintAndBurn(uint256 mintAmt, uint256 burnAmt) public {
        mintAmt = bound(mintAmt, 1, 1e27);
        burnAmt = bound(burnAmt, 1, mintAmt);
        token.mint(alice, mintAmt);
        vm.prank(alice);
        token.burn(burnAmt);
        assertEq(token.balanceOf(alice), mintAmt - burnAmt);
    }
}
