// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/MockERC20.sol";
import "../src/StakingPool.sol";
import "../src/SimpleDEX.sol";

contract Deploy is Script {
    uint256 constant INITIAL_SUPPLY = 10_000_000e18;
    uint256 constant REWARD_AMOUNT  = 1_000_000e18;
    uint256 constant LIQUIDITY_A    = 500_000e18;
    uint256 constant LIQUIDITY_B    = 1_000_000e18;
    uint256 constant EPOCH_DURATION = 30 days;

    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        vm.startBroadcast(deployerKey);

        // 1. Tokens
        MockERC20 tokenA = new MockERC20("Alpha Token", "ALPHA", INITIAL_SUPPLY);
        MockERC20 tokenB = new MockERC20("Beta Token",  "BETA",  INITIAL_SUPPLY);
        console.log("TokenA:", address(tokenA));
        console.log("TokenB:", address(tokenB));

        // 2. Staking pool (stake ALPHA, earn BETA)
        StakingPool pool = new StakingPool(address(tokenA), address(tokenB));
        tokenB.transfer(address(pool), REWARD_AMOUNT);
        pool.notifyRewardAmount(REWARD_AMOUNT, EPOCH_DURATION);
        console.log("StakingPool:", address(pool));

        // 3. DEX (ALPHA / BETA pair)
        SimpleDEX dex = new SimpleDEX(address(tokenA), address(tokenB));
        tokenA.approve(address(dex), LIQUIDITY_A);
        tokenB.approve(address(dex), LIQUIDITY_B);
        dex.addLiquidity(LIQUIDITY_A, LIQUIDITY_B, 0, 0);
        console.log("SimpleDEX:", address(dex));
        console.log("Deployer:", deployer);

        vm.stopBroadcast();
    }
}
