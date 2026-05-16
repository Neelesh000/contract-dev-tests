// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";
import "../src/StakingPool.sol";

contract StakingPoolTest is Test {
    MockERC20 stakeToken;
    MockERC20 rewardToken;
    StakingPool pool;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    uint256 constant DURATION = 7 days;
    uint256 constant REWARD_AMOUNT = 100_000e18;
    uint256 constant STAKE_AMOUNT = 1_000e18;

    function setUp() public {
        stakeToken = new MockERC20("Stake Token", "STK", 10_000_000e18);
        rewardToken = new MockERC20("Reward Token", "RWD", 10_000_000e18);
        pool = new StakingPool(address(stakeToken), address(rewardToken));

        // Fund users
        stakeToken.transfer(alice, STAKE_AMOUNT * 10);
        stakeToken.transfer(bob, STAKE_AMOUNT * 10);

        // Fund the pool with rewards and start an epoch
        rewardToken.transfer(address(pool), REWARD_AMOUNT);
        pool.notifyRewardAmount(REWARD_AMOUNT, DURATION);
    }

    // ── Staking ──────────────────────────────────────────────────────────────

    function test_Stake() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.stopPrank();

        assertEq(pool.stakedBalance(alice), STAKE_AMOUNT);
        assertEq(pool.totalStaked(), STAKE_AMOUNT);
    }

    function test_Revert_StakeZero() public {
        vm.prank(alice);
        vm.expectRevert(StakingPool.ZeroAmount.selector);
        pool.stake(0);
    }

    function test_Withdraw() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        pool.withdraw(STAKE_AMOUNT);
        vm.stopPrank();

        assertEq(pool.stakedBalance(alice), 0);
        assertEq(pool.totalStaked(), 0);
    }

    function test_Revert_WithdrawMoreThanStaked() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.expectRevert(StakingPool.InsufficientStake.selector);
        pool.withdraw(STAKE_AMOUNT + 1);
        vm.stopPrank();
    }

    // ── Rewards ──────────────────────────────────────────────────────────────

    function test_EarnedIncreasesOverTime() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.stopPrank();

        uint256 earnedBefore = pool.earned(alice);
        vm.warp(block.timestamp + 1 days);
        uint256 earnedAfter = pool.earned(alice);

        assertGt(earnedAfter, earnedBefore);
    }

    function test_ClaimReward() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.stopPrank();

        vm.warp(block.timestamp + DURATION);

        uint256 expected = pool.earned(alice);
        assertGt(expected, 0);

        vm.prank(alice);
        pool.claimReward();

        assertApproxEqRel(rewardToken.balanceOf(alice), expected, 1e15); // within 0.1%
        assertEq(pool.rewards(alice), 0);
    }

    function test_TwoStakersShareRewards() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.stopPrank();

        vm.startPrank(bob);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.stopPrank();

        vm.warp(block.timestamp + DURATION);

        uint256 aliceEarned = pool.earned(alice);
        uint256 bobEarned = pool.earned(bob);

        // Equal stakes → equal rewards (within rounding)
        assertApproxEqRel(aliceEarned, bobEarned, 1e15);
        // Total distributed ≤ REWARD_AMOUNT
        assertLe(aliceEarned + bobEarned, REWARD_AMOUNT);
    }

    function test_Exit() public {
        vm.startPrank(alice);
        stakeToken.approve(address(pool), STAKE_AMOUNT);
        pool.stake(STAKE_AMOUNT);
        vm.stopPrank();

        vm.warp(block.timestamp + DURATION / 2);

        uint256 balanceBefore = stakeToken.balanceOf(alice);
        vm.prank(alice);
        pool.exit();

        assertEq(pool.stakedBalance(alice), 0);
        assertEq(stakeToken.balanceOf(alice), balanceBefore + STAKE_AMOUNT);
        assertGt(rewardToken.balanceOf(alice), 0);
    }

    // ── Epoch rollover ────────────────────────────────────────────────────────

    function test_NewEpoch_AfterPrevious() public {
        vm.warp(block.timestamp + DURATION + 1);

        uint256 newReward = 50_000e18;
        rewardToken.transfer(address(pool), newReward);
        pool.notifyRewardAmount(newReward, DURATION);

        assertGt(pool.rewardRate(), 0);
        assertGt(pool.periodFinish(), block.timestamp);
    }

    // ── Fuzz ─────────────────────────────────────────────────────────────────

    function testFuzz_StakeWithdraw(uint256 amount) public {
        amount = bound(amount, 1e18, STAKE_AMOUNT * 5);
        stakeToken.transfer(alice, amount);

        vm.startPrank(alice);
        stakeToken.approve(address(pool), amount);
        pool.stake(amount);
        pool.withdraw(amount);
        vm.stopPrank();

        assertEq(pool.stakedBalance(alice), 0);
    }
}
