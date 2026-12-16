// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {ShareMath} from "../../src/vault/ShareMath.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

contract ReferenceShareVaultTest is Test {
    MockERC20 internal token;
    ReferenceShareVault internal vault;

    address internal constant MANAGER = address(0xA11CE);
    address internal constant ALICE = address(0xA);
    address internal constant BOB = address(0xB);
    uint256 internal constant V = 1e6;

    function setUp() public {
        token = new MockERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 1 hours);
        for (uint256 i = 0; i < 3; i++) {
            address a = [ALICE, BOB, MANAGER][i];
            token.mint(a, 1_000_000e6);
            vm.prank(a);
            token.approve(address(vault), type(uint256).max);
        }
        vm.warp(1_000_000);
    }

    function test_constructor_rejectsZeroAddresses() public {
        vm.expectRevert(ReferenceShareVault.ZeroAddress.selector);
        new ReferenceShareVault(IERC20Minimal(address(0)), MANAGER, 1);
        vm.expectRevert(ReferenceShareVault.ZeroAddress.selector);
        new ReferenceShareVault(IERC20Minimal(address(token)), address(0), 1);
    }

    function test_constructor_rejectsAssetWithoutCode() public {
        vm.expectRevert(ReferenceShareVault.AssetNotContract.selector);
        new ReferenceShareVault(IERC20Minimal(address(0xDEAD)), MANAGER, 1);
    }

    /// @dev A redemption whose payment rounds to zero reverts and burns nothing.
    function test_redeem_dustSharesRevert() public {
        vm.prank(ALICE);
        vault.deposit(1e6, ALICE);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.ZeroAssets.selector);
        vault.redeem(999_999, ALICE);
    }

    /// @dev Zero supply with a non-zero reported value: the depositor's loss stays within the
    ///      stated bound (A + 1) / VIRTUAL_SHARES + 2, and the pre-existing value stays in the vault.
    function test_zeroSupplyWithValue_lossWithinBound() public {
        vm.prank(MANAGER);
        vault.report(1_000e6);
        uint256 a = 500e6;
        vm.startPrank(ALICE);
        uint256 shares = vault.deposit(a, ALICE);
        uint256 out = vault.redeem(shares, ALICE);
        vm.stopPrank();
        assertLe(out, a);
        assertLt(a - out, uint256(1_000e6 + 1) / V + 2);
    }

    /// @dev Zero total assets with a non-zero supply (a total loss was reported): a new deposit is
    ///      either refused by the share supply cap or loses at most two units on immediate exit.
    function test_zeroAssetsWithSupply_newDepositorIsNotDiluted() public {
        vm.prank(ALICE);
        vault.deposit(100e6, ALICE);
        vm.startPrank(MANAGER);
        vault.deploy(100e6);
        vault.report(0);
        vm.stopPrank();
        assertEq(vault.totalAssets(), 0);
        vm.startPrank(BOB);
        uint256 shares = vault.deposit(50e6, BOB);
        uint256 out = vault.redeem(shares, BOB);
        vm.stopPrank();
        assertLe(out, 50e6);
        assertLe(50e6 - out, 2);
    }

    function test_firstDeposit_mintsVirtualShareRate() public {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(100e6, ALICE);
        assertEq(shares, 100e6 * V);
        assertEq(vault.totalSupply(), shares);
        assertEq(vault.balanceOf(ALICE), shares);
        assertEq(vault.idleAssets(), 100e6);
        assertEq(vault.totalAssets(), 100e6);
        assertEq(token.balanceOf(address(vault)), 100e6);
    }

    function test_depositThenRedeem_losesAtMostOneUnit() public {
        vm.startPrank(ALICE);
        uint256 shares = vault.deposit(100e6, ALICE);
        uint256 assets = vault.redeem(shares, ALICE);
        vm.stopPrank();
        assertLe(assets, 100e6);
        assertGe(assets, 100e6 - 1);
        assertEq(vault.totalSupply(), 0);
    }

    function test_secondDepositorPaysCurrentPrice() public {
        vm.prank(ALICE);
        vault.deposit(100e6, ALICE);
        // The manager takes the assets out and later reports a 10 % gain.
        vm.startPrank(MANAGER);
        vault.deploy(100e6);
        vault.report(110e6);
        vm.stopPrank();

        vm.prank(BOB);
        uint256 bobShares = vault.deposit(110e6, BOB);
        // Bob pays 110 for what Alice paid 100, so both hold (almost exactly) the same shares.
        assertApproxEqRel(bobShares, vault.balanceOf(ALICE), 1e12);
        // Bob's shares are worth what he paid, less rounding in favour of the vault.
        uint256 bobValue = vault.previewRedeem(bobShares);
        assertLe(bobValue, 110e6);
        assertGe(bobValue, 110e6 - 2);
        // Alice's shares carry the reported gain.
        assertApproxEqAbs(vault.previewRedeem(vault.balanceOf(ALICE)), 110e6, 2);
    }

    function test_redeem_limitedToIdleAssets() public {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(100e6, ALICE);
        vm.prank(MANAGER);
        vault.deploy(60e6);

        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.InsufficientIdleAssets.selector);
        vault.redeem(shares, ALICE);

        vm.prank(MANAGER);
        vault.recall(60e6);
        vm.prank(ALICE);
        vault.redeem(shares, ALICE);
    }

    function test_staleReport_blocksDepositAndRedeem() public {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(100e6, ALICE);
        vm.prank(MANAGER);
        vault.deploy(50e6);

        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.StaleReport.selector);
        vault.deposit(1e6, ALICE);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.StaleReport.selector);
        vault.redeem(shares / 10, ALICE);

        vm.prank(MANAGER);
        vault.report(50e6);
        vm.prank(ALICE);
        vault.deposit(1e6, ALICE);
    }

    function test_noExternalAssets_neverStale() public {
        vm.prank(ALICE);
        vault.deposit(100e6, ALICE);
        vm.warp(block.timestamp + 365 days);
        vm.prank(ALICE);
        vault.deposit(1e6, ALICE);
    }

    function test_onlyManager() public {
        vm.startPrank(ALICE);
        vm.expectRevert(ReferenceShareVault.NotManager.selector);
        vault.report(1);
        vm.expectRevert(ReferenceShareVault.NotManager.selector);
        vault.deploy(0);
        vm.expectRevert(ReferenceShareVault.NotManager.selector);
        vault.recall(0);
        vm.stopPrank();
    }

    function test_deposit_revertsOnZeroShares() public {
        vm.prank(ALICE);
        vault.deposit(1, ALICE);
        // Inflate the reported value so that one unit buys less than one share.
        vm.startPrank(MANAGER);
        vault.deploy(1);
        vault.report(10e6 * V);
        vm.stopPrank();
        vm.prank(BOB);
        vm.expectRevert(ReferenceShareVault.ZeroShares.selector);
        vault.deposit(1, BOB);
    }

    function test_totalAssetsCap() public {
        uint256 cap = vault.MAX_TOTAL_ASSETS();
        token.mint(ALICE, cap);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.TotalAssetsCapExceeded.selector);
        vault.deposit(cap + 1, ALICE);
        vm.prank(MANAGER);
        vm.expectRevert(ReferenceShareVault.TotalAssetsCapExceeded.selector);
        vault.report(cap + 1);
    }

    function test_donation_isIgnored() public {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(100e6, ALICE);
        uint256 before = vault.previewRedeem(shares);
        token.mint(address(vault), 1_000_000e6);
        assertEq(vault.previewRedeem(shares), before);
        assertEq(vault.totalAssets(), 100e6);
    }

    function test_transfer_movesShares() public {
        vm.startPrank(ALICE);
        uint256 shares = vault.deposit(100e6, ALICE);
        vault.transfer(BOB, shares / 4);
        vm.expectRevert(ReferenceShareVault.InsufficientShares.selector);
        vault.transfer(BOB, shares);
        vm.stopPrank();
        assertEq(vault.balanceOf(BOB), shares / 4);
        assertEq(vault.balanceOf(ALICE), shares - shares / 4);
        assertEq(vault.totalSupply(), shares);
    }

    function test_redeem_revertsWithoutShares() public {
        vm.prank(ALICE);
        vault.deposit(100e6, ALICE);
        vm.prank(BOB);
        vm.expectRevert(ReferenceShareVault.InsufficientShares.selector);
        vault.redeem(1, BOB);
    }

    /// @dev The classic first-depositor attack through an inflated total-assets figure, played
    ///      with the trusted manager acting as the attacker's accomplice.
    function test_inflationAttack_isUnprofitable() public {
        // Attacker deposits 1 unit, then total assets are inflated by 1000e6.
        vm.prank(ALICE);
        uint256 attackerShares = vault.deposit(1, ALICE);
        vm.startPrank(MANAGER);
        vault.deploy(1);
        vault.report(1000e6 + 1);
        vm.stopPrank();

        // Victim deposits 500e6.
        vm.prank(BOB);
        uint256 victimShares = vault.deposit(500e6, BOB);
        uint256 victimValue = vault.previewRedeem(victimShares);
        // The victim's loss is within the stated bound (A + 1) / V + 2.
        assertLe(500e6 - victimValue, (1000e6 + 2) / V + 2);
        // The attacker's claim is below what was put in (1 + 1000e6).
        assertLt(vault.previewRedeem(attackerShares), 1000e6 + 1);
    }
}
