// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {ReentrantERC20} from "../mocks/ReentrantERC20.sol";

/// @notice Re-entry from a token transfer hook into every state-changing function is rejected.
contract VaultReentrancyTest is Test {
    ReentrantERC20 internal token;
    ReferenceShareVault internal vault;
    address internal constant MANAGER = address(0xA11CE);
    address internal constant ALICE = address(0xA);

    function setUp() public {
        token = new ReentrantERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 1 hours);
        token.mint(ALICE, 1000e6);
        token.mint(MANAGER, 1000e6);
        vm.prank(ALICE);
        token.approve(address(vault), type(uint256).max);
        vm.prank(MANAGER);
        token.approve(address(vault), type(uint256).max);
        vm.prank(ALICE);
        vault.deposit(100e6, ALICE);
    }

    function _assertHookBlocked() internal view {
        assertFalse(token.lastHookSucceeded());
        assertEq(bytes4(token.lastHookReturn()), ReferenceShareVault.Reentrancy.selector);
    }

    function _tryAll(function() internal action) internal {
        bytes[6] memory calls = [
            abi.encodeCall(ReferenceShareVault.deposit, (1e6, ALICE)),
            abi.encodeCall(ReferenceShareVault.redeem, (1e12, ALICE)),
            abi.encodeCall(ReferenceShareVault.transfer, (ALICE, 0)),
            abi.encodeCall(ReferenceShareVault.report, (0)),
            abi.encodeCall(ReferenceShareVault.deploy, (0)),
            abi.encodeCall(ReferenceShareVault.recall, (0))
        ];
        for (uint256 i = 0; i < calls.length; i++) {
            token.h_setHook(address(vault), calls[i]);
            action();
            _assertHookBlocked();
        }
    }

    function _deposit() internal {
        vm.prank(ALICE);
        vault.deposit(1e6, ALICE);
    }

    function _redeem() internal {
        vm.prank(ALICE);
        vault.redeem(1e12, ALICE);
    }

    function _deploy() internal {
        vm.prank(MANAGER);
        vault.deploy(1);
    }

    function _recall() internal {
        vm.prank(MANAGER);
        vault.recall(1);
    }

    function test_reentryFromDeposit_blocked() public {
        _tryAll(_deposit);
    }

    function test_reentryFromRedeem_blocked() public {
        _tryAll(_redeem);
    }

    function test_reentryFromDeployAndRecall_blocked() public {
        vm.prank(MANAGER);
        vault.deploy(10);
        _tryAll(_deploy);
        _tryAll(_recall);
    }

    /// @dev The lock is released after each call: normal use continues to work.
    function test_lockIsReleased() public {
        _deposit();
        _redeem();
        _deposit();
    }
}
