// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {ShareMath} from "../../src/vault/ShareMath.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

/// @dev A token that credits the recipient of `transferFrom` with 1 % less than the amount.
contract FeeOnTransferERC20 is MockERC20 {
    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount - amount / 100;
        return true;
    }
}

/// @notice Properties of the reference design that a user of the vault must know, and the guards
///         on its inputs.
contract VaultDesignTest is Test {
    ReferenceShareVault internal vault;
    MockERC20 internal token;
    address internal constant MANAGER = address(0xAA11);
    address internal constant ALICE = address(0xA1);
    address internal constant BOB = address(0xB0B);

    function setUp() public {
        token = new MockERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 1 hours);
        address[3] memory us = [ALICE, BOB, MANAGER];
        for (uint256 i = 0; i < 3; i++) {
            token.mint(us[i], 1e30);
            vm.prank(us[i]);
            token.approve(address(vault), type(uint256).max);
        }
    }

    /// @dev Deposits and redemptions execute at the last reported value. A deposit made before a
    ///      report of a gain, redeemed after it, receives part of a gain earned before the deposit.
    function test_depositBeforeGainReport_sharesTheGain() public {
        vm.prank(ALICE);
        vault.deposit(1_000_000e6, ALICE);
        vm.prank(MANAGER);
        vault.deploy(900_000e6);
        token.mint(MANAGER, 90_000e6);

        vm.prank(BOB);
        uint256 s = vault.deposit(100_000e6, BOB);
        vm.prank(MANAGER);
        vault.report(990_000e6);
        vm.prank(BOB);
        uint256 out = vault.redeem(s, BOB);

        assertGt(out, 100_000e6);
        assertLt(vault.previewRedeem(vault.balanceOf(ALICE)), 1_090_000e6 - 8_000e6);
    }

    /// @dev A holder who redeems from idle assets before a loss is reported leaves the whole loss
    ///      to the remaining holders.
    function test_redeemBeforeLossReport_avoidsTheLoss() public {
        vm.prank(ALICE);
        vault.deposit(500_000e6, ALICE);
        vm.prank(BOB);
        uint256 sb = vault.deposit(500_000e6, BOB);
        vm.prank(MANAGER);
        vault.deploy(500_000e6);
        vm.prank(BOB);
        uint256 out = vault.redeem(sb, BOB);
        assertGe(out, 500_000e6 - 1);
        vm.prank(MANAGER);
        vault.report(250_000e6);
        assertLt(vault.previewRedeem(vault.balanceOf(ALICE)), 250_001e6);
    }

    function test_vaultAsReceiver_reverts() public {
        vm.startPrank(ALICE);
        uint256 s = vault.deposit(1_000e6, ALICE);
        vm.expectRevert(ReferenceShareVault.ReceiverIsVault.selector);
        vault.transfer(address(vault), s / 2);
        vm.expectRevert(ReferenceShareVault.ReceiverIsVault.selector);
        vault.redeem(s / 4, address(vault));
        vm.expectRevert(ReferenceShareVault.ReceiverIsVault.selector);
        vault.deposit(1e6, address(vault));
        vm.stopPrank();
    }

    function test_redeemPayingZero_reverts() public {
        vm.startPrank(ALICE);
        uint256 s = vault.deposit(10, ALICE);
        assertEq(s, 10_000_000);
        vm.expectRevert(ReferenceShareVault.ZeroAssets.selector);
        vault.redeem(1_099_999, ALICE);
        assertEq(vault.balanceOf(ALICE), s);
        vm.stopPrank();
    }

    /// @dev A deposit of one unit into the empty vault mints shares whose claim rounds to zero.
    function test_oneUnitDeposit_cannotBeRedeemed() public {
        vm.startPrank(ALICE);
        uint256 s = vault.deposit(1, ALICE);
        assertEq(vault.previewRedeem(s), 0);
        vm.expectRevert(ReferenceShareVault.ZeroAssets.selector);
        vault.redeem(s, ALICE);
        vm.stopPrank();
    }

    function test_feeOnTransferAsset_depositReverts() public {
        FeeOnTransferERC20 ft = new FeeOnTransferERC20();
        ReferenceShareVault v = new ReferenceShareVault(IERC20Minimal(address(ft)), MANAGER, 1 hours);
        ft.mint(ALICE, 1e12);
        vm.startPrank(ALICE);
        ft.approve(address(v), type(uint256).max);
        vm.expectRevert(ReferenceShareVault.UnexpectedAssetAmount.selector);
        v.deposit(1e12, ALICE);
        vm.stopPrank();
    }

    function test_amountsAboveTheCap_revertWithTypedError() public {
        vm.prank(ALICE);
        vault.deposit(1e6, ALICE);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.TotalAssetsCapExceeded.selector);
        vault.deposit(type(uint256).max, ALICE);
        vm.prank(MANAGER);
        vm.expectRevert(ReferenceShareVault.TotalAssetsCapExceeded.selector);
        vault.report(type(uint256).max);
    }

    function test_constructor_boundsMaxReportAge() public {
        vm.expectRevert(ReferenceShareVault.ReportAgeOutOfRange.selector);
        new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 0);
        vm.expectRevert(ReferenceShareVault.ReportAgeOutOfRange.selector);
        new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 30 days + 1);
        new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 30 days);
    }

    /// @dev With assets held externally, a report older than `maxReportAge` blocks deposits and
    ///      redemptions alike; at exactly `maxReportAge` both are accepted.
    function test_staleReport_blocksDepositsAndRedemptions() public {
        vm.warp(1_000_000);
        vm.prank(ALICE);
        vault.deposit(1e9, ALICE);
        vm.prank(MANAGER);
        vault.deploy(5e8);
        vm.warp(1_000_000 + 1 hours);
        vm.prank(BOB);
        vault.deposit(1e6, BOB);
        vm.warp(1_000_000 + 1 hours + 1);
        vm.prank(BOB);
        vm.expectRevert(ReferenceShareVault.StaleReport.selector);
        vault.deposit(1e6, BOB);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.StaleReport.selector);
        vault.redeem(1e12, ALICE);
    }

    /// @dev `deploy` restarts the report clock only when nothing was held externally before it.
    function test_deploy_restartsClockOnlyFromZeroExternal() public {
        vm.warp(1_000_000);
        vm.prank(ALICE);
        vault.deposit(1e9, ALICE);
        vm.prank(MANAGER);
        vault.deploy(1e8);
        assertEq(vault.lastReportAt(), 1_000_000);
        vm.warp(1_000_000 + 30 minutes);
        vm.prank(MANAGER);
        vault.deploy(1e8);
        assertEq(vault.lastReportAt(), 1_000_000);
        vm.warp(1_000_000 + 1 hours + 1);
        vm.prank(MANAGER);
        vault.deploy(1e8);
        vm.prank(BOB);
        vm.expectRevert(ReferenceShareVault.StaleReport.selector);
        vault.deposit(1e6, BOB);
    }

    function test_slippageBounds() public {
        vm.startPrank(ALICE);
        uint256 preview = vault.previewDeposit(1e9);
        vm.expectRevert(ReferenceShareVault.SlippageExceeded.selector);
        vault.depositMin(1e9, ALICE, preview + 1);
        uint256 s = vault.depositMin(1e9, ALICE, preview);
        assertEq(s, preview);
        uint256 out = vault.previewRedeem(s);
        vm.expectRevert(ReferenceShareVault.SlippageExceeded.selector);
        vault.redeemMin(s, ALICE, out + 1);
        assertEq(vault.redeemMin(s, ALICE, out), out);
        vm.stopPrank();
    }

    /// @dev Splitting a redemption or a deposit never beats doing it at once.
    function testFuzz_splitNeverBeatsWhole(uint256 A, uint256 S, uint256 s1, uint256 s2) public pure {
        A = bound(A, 0, type(uint112).max);
        S = bound(S, 2, 1e36);
        s1 = bound(s1, 1, S - 1);
        s2 = bound(s2, 1, S - s1);
        uint256 whole = ShareMath.toAssets(s1 + s2, A, S);
        uint256 o1 = ShareMath.toAssets(s1, A, S);
        uint256 o2 = ShareMath.toAssets(s2, A - o1, S - s1);
        assertLe(o1 + o2, whole);
    }

    function testFuzz_splitDepositNeverBeatsWhole(uint256 A, uint256 S, uint256 a1, uint256 a2) public pure {
        A = bound(A, 0, 1e30);
        S = bound(S, 0, 1e30);
        a1 = bound(a1, 1, 1e30);
        a2 = bound(a2, 1, 1e30);
        uint256 whole = ShareMath.toShares(a1 + a2, A, S);
        uint256 m1 = ShareMath.toShares(a1, A, S);
        vm.assume(S + whole <= ShareMath.MAX_AMOUNT);
        uint256 m2 = ShareMath.toShares(a2, A + a1, S + m1);
        assertLe(m1 + m2, whole);
    }

    /// @dev Round trip with a third party in between: A deposits, B deposits, A redeems, B redeems.
    function testFuzz_twoPartyNoGain(uint256 a, uint256 b, uint256 A0, uint256 S0) public pure {
        A0 = bound(A0, 0, 1e30);
        S0 = bound(S0, 0, 1e30);
        a = bound(a, 1, 1e30);
        b = bound(b, 1, 1e30);
        uint256 sa = ShareMath.toShares(a, A0, S0);
        vm.assume(S0 + sa <= 1e37);
        uint256 sb = ShareMath.toShares(b, A0 + a, S0 + sa);
        vm.assume(S0 + sa + sb <= ShareMath.MAX_AMOUNT);
        uint256 oa = ShareMath.toAssets(sa, A0 + a + b, S0 + sa + sb);
        uint256 ob = ShareMath.toAssets(sb, A0 + a + b - oa, S0 + sb);
        assertLe(oa + ob, a + b);
        // One party can come out ahead by the other party's rounding loss, which is below
        // (A + 1) / V + 2.
        uint256 slack = (A0 + a + b + 1) / ShareMath.VIRTUAL_SHARES + 2;
        assertLe(oa, a + slack);
        assertLe(ob, b + slack);
    }
}
