// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {ShareMath} from "../../src/vault/ShareMath.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {VaultHarness} from "../mocks/VaultHarness.sol";

/// @notice Symbolic checks of the reference vault contract, checked with Halmos.
/// @dev Each check is an inductive step. The vault is placed in an arbitrary accounting state
///      (symbolic idle assets, external assets, total supply, report time, share balances and
///      token balances) that satisfies the solvency invariant
///
///          idleAssets <= asset.balanceOf(vault)
///
///      and one operation is executed with symbolic arguments and a symbolic caller. The check
///      asserts the exact effect of the operation on every accounting variable and that the
///      invariant still holds. Paths on which the operation reverts leave the state unchanged
///      and are not reported. The token is `MockERC20`, a plain ERC-20; the results do not cover
///      fee-on-transfer, rebasing or re-entrant tokens.
contract VaultSymTest is SymTest, Test {
    MockERC20 internal token;
    VaultHarness internal vault;

    address internal constant MANAGER = address(0xA11CE);
    uint256 internal constant MAX_REPORT_AGE = 1 hours;

    struct Snapshot {
        uint256 idle;
        uint256 ext;
        uint256 supply;
        uint256 reportAt;
        uint256 vaultTokens;
        uint256 callerTokens;
        uint256 receiverTokens;
        uint256 managerTokens;
        uint256 callerShares;
        uint256 receiverShares;
        uint256 otherShares;
    }

    address internal caller;
    address internal receiver;
    address internal other;

    function setUp() public {
        token = new MockERC20();
        vault = new VaultHarness(IERC20Minimal(address(token)), MANAGER, MAX_REPORT_AGE);
    }

    /// @dev Places the system in an arbitrary state satisfying the solvency invariant.
    function _arbitraryState() internal {
        _arbitraryStateWithReceiver(svm.createAddress("receiver"));
    }

    function _arbitraryStateWithReceiver(address receiver_) internal {
        caller = svm.createAddress("caller");
        receiver = receiver_;
        other = svm.createAddress("other");
        vm.assume(caller != address(vault) && caller != address(token));
        vm.assume(other != caller && other != receiver);

        uint256 idle = svm.createUint256("idle");
        uint256 vaultTokens = svm.createUint256("vaultTokens");
        vm.assume(idle <= vaultTokens);

        vault.h_setState(
            idle, svm.createUint256("external"), svm.createUint256("supply"), svm.createUint256("reportAt")
        );
        vault.h_setBalance(caller, svm.createUint256("callerShares"));
        vault.h_setBalance(receiver, svm.createUint256("receiverShares"));
        vault.h_setBalance(other, svm.createUint256("otherShares"));

        token.h_setBalance(caller, svm.createUint256("callerTokens"));
        token.h_setBalance(receiver, svm.createUint256("receiverTokens"));
        token.h_setBalance(MANAGER, svm.createUint256("managerTokens"));
        // Last, so that the solvency assumption holds also when the receiver is the vault itself.
        token.h_setBalance(address(vault), vaultTokens);
        token.h_setAllowance(caller, address(vault), svm.createUint256("callerAllowance"));
        token.h_setAllowance(MANAGER, address(vault), svm.createUint256("managerAllowance"));

        vm.warp(svm.createUint(64, "now"));
    }

    function _snapshot() internal view returns (Snapshot memory s) {
        s.idle = vault.idleAssets();
        s.ext = vault.externalAssets();
        s.supply = vault.totalSupply();
        s.reportAt = vault.lastReportAt();
        s.vaultTokens = token.balanceOf(address(vault));
        s.callerTokens = token.balanceOf(caller);
        s.receiverTokens = token.balanceOf(receiver);
        s.managerTokens = token.balanceOf(MANAGER);
        s.callerShares = vault.balanceOf(caller);
        s.receiverShares = vault.balanceOf(receiver);
        s.otherShares = vault.balanceOf(other);
    }

    function _assertSolvent() internal view {
        assert(vault.idleAssets() <= token.balanceOf(address(vault)));
    }

    // -- initial state ----------------------------------------------------

    function check_initialState() public view {
        assert(vault.totalSupply() == 0);
        assert(vault.idleAssets() == 0);
        assert(vault.externalAssets() == 0);
        assert(vault.totalAssets() == 0);
        // The constants used by the transition system in lean/HyperCoreVerified/Vault.lean.
        assert(vault.MAX_TOTAL_ASSETS() == (uint256(1) << 112) - 1);
        assert(ShareMath.MAX_AMOUNT == (uint256(1) << 127) - 1);
        _assertSolvent();
    }

    // -- deposit ----------------------------------------------------------

    function check_deposit_effects(uint256 assets) public {
        _arbitraryState();
        Snapshot memory pre = _snapshot();
        uint256 expectedShares = vault.previewDeposit(assets);

        vm.prank(caller);
        uint256 shares = vault.deposit(assets, receiver);
        Snapshot memory post = _snapshot();

        // The depositor receives exactly the previewed shares, and never zero.
        assert(shares == expectedShares);
        assert(shares > 0);
        // Supply and the receiver balance grow by the same amount; nobody else is touched.
        assert(post.supply == pre.supply + shares);
        assert(post.otherShares == pre.otherShares);
        if (receiver != caller) {
            assert(post.receiverShares == pre.receiverShares + shares);
            assert(post.callerShares == pre.callerShares);
        } else {
            assert(post.callerShares == pre.callerShares + shares);
        }
        // Accounting: idle assets grow by exactly the deposit, the external value is untouched.
        assert(post.idle == pre.idle + assets);
        assert(post.ext == pre.ext);
        assert(post.reportAt == pre.reportAt);
        assert(post.idle + post.ext <= vault.MAX_TOTAL_ASSETS());
        assert(post.supply <= ShareMath.MAX_AMOUNT);
        // Tokens: exactly `assets` moved from the caller to the vault.
        assert(post.vaultTokens == pre.vaultTokens + assets);
        assert(post.callerTokens == pre.callerTokens - assets);
        _assertSolvent();
    }

    // -- redeem -----------------------------------------------------------

    /// @dev Receiver other than the vault. The case receiver == vault is the next check; the two
    ///      together cover every receiver.
    function check_redeem_effects(uint256 shares) public {
        _arbitraryState();
        vm.assume(receiver != address(vault));
        Snapshot memory pre = _snapshot();
        uint256 expectedAssets = vault.previewRedeem(shares);

        vm.prank(caller);
        uint256 assets = vault.redeem(shares, receiver);
        Snapshot memory post = _snapshot();

        _assertRedeemAccounting(pre, post, shares, assets, expectedAssets);
        // Tokens: exactly `assets` moved from the vault to the receiver.
        assert(post.vaultTokens == pre.vaultTokens - assets);
        if (receiver != caller) {
            assert(post.receiverTokens == pre.receiverTokens + assets);
            assert(post.callerTokens == pre.callerTokens);
        } else {
            assert(post.callerTokens == pre.callerTokens + assets);
        }
        _assertSolvent();
    }

    /// @dev Receiver equal to the vault: the accounting changes as usual and no token moves.
    function check_redeem_toVault_effects(uint256 shares) public {
        _arbitraryStateWithReceiver(address(vault));
        Snapshot memory pre = _snapshot();
        uint256 expectedAssets = vault.previewRedeem(shares);

        vm.prank(caller);
        uint256 assets = vault.redeem(shares, receiver);
        Snapshot memory post = _snapshot();

        _assertRedeemAccounting(pre, post, shares, assets, expectedAssets);
        assert(post.vaultTokens == pre.vaultTokens);
        assert(post.callerTokens == pre.callerTokens);
        _assertSolvent();
    }

    function _assertRedeemAccounting(
        Snapshot memory pre,
        Snapshot memory post,
        uint256 shares,
        uint256 assets,
        uint256 expectedAssets
    ) internal view {
        // The payment is exactly the previewed amount and is covered by idle assets.
        assert(assets == expectedAssets);
        assert(assets <= pre.idle);
        assert(shares <= pre.callerShares);
        // Supply and the caller balance shrink by the same amount; nobody else is touched.
        assert(post.supply == pre.supply - shares);
        assert(post.callerShares == pre.callerShares - shares);
        assert(post.otherShares == pre.otherShares);
        if (receiver != caller) assert(post.receiverShares == pre.receiverShares);
        // Accounting.
        assert(post.idle == pre.idle - assets);
        assert(post.ext == pre.ext);
        assert(post.reportAt == pre.reportAt);
    }

    // -- share transfer ---------------------------------------------------

    function check_transfer_effects(uint256 shares) public {
        _arbitraryState();
        Snapshot memory pre = _snapshot();

        vm.prank(caller);
        vault.transfer(receiver, shares);
        Snapshot memory post = _snapshot();

        assert(shares <= pre.callerShares);
        assert(post.supply == pre.supply);
        assert(post.idle == pre.idle && post.ext == pre.ext && post.reportAt == pre.reportAt);
        assert(post.vaultTokens == pre.vaultTokens);
        assert(post.otherShares == pre.otherShares);
        if (receiver != caller) {
            assert(post.callerShares == pre.callerShares - shares);
            assert(post.receiverShares == pre.receiverShares + shares);
        } else {
            assert(post.callerShares == pre.callerShares);
        }
        _assertSolvent();
    }

    // -- manager operations -----------------------------------------------

    function check_report_effects(uint256 newExternal) public {
        _arbitraryState();
        Snapshot memory pre = _snapshot();

        vm.prank(caller);
        vault.report(newExternal);
        Snapshot memory post = _snapshot();

        assert(caller == MANAGER);
        assert(post.ext == newExternal);
        assert(post.reportAt == block.timestamp);
        assert(post.idle == pre.idle && post.supply == pre.supply);
        assert(post.vaultTokens == pre.vaultTokens);
        assert(post.callerShares == pre.callerShares && post.otherShares == pre.otherShares);
        assert(post.idle + post.ext <= vault.MAX_TOTAL_ASSETS());
        _assertSolvent();
    }

    function check_deploy_effects(uint256 assets) public {
        _arbitraryState();
        Snapshot memory pre = _snapshot();
        uint256 totalBefore = vault.totalAssets();

        vm.prank(caller);
        vault.deploy(assets);
        Snapshot memory post = _snapshot();

        assert(caller == MANAGER);
        assert(assets <= pre.idle);
        // Value-neutral: assets move from idle to external.
        assert(vault.totalAssets() == totalBefore);
        assert(post.idle == pre.idle - assets);
        assert(post.ext == pre.ext + assets);
        assert(post.supply == pre.supply);
        assert(post.callerShares == pre.callerShares && post.otherShares == pre.otherShares);
        assert(post.vaultTokens == pre.vaultTokens - assets);
        assert(post.managerTokens == pre.managerTokens + assets);
        _assertSolvent();
    }

    function check_recall_effects(uint256 assets) public {
        _arbitraryState();
        Snapshot memory pre = _snapshot();
        uint256 totalBefore = vault.totalAssets();

        vm.prank(caller);
        vault.recall(assets);
        Snapshot memory post = _snapshot();

        assert(caller == MANAGER);
        assert(assets <= pre.ext);
        // Value-neutral: assets move from external to idle.
        assert(vault.totalAssets() == totalBefore);
        assert(post.idle == pre.idle + assets);
        assert(post.ext == pre.ext - assets);
        assert(post.supply == pre.supply);
        assert(post.reportAt == pre.reportAt);
        assert(post.callerShares == pre.callerShares && post.otherShares == pre.otherShares);
        assert(post.vaultTokens == pre.vaultTokens + assets);
        assert(post.managerTokens == pre.managerTokens - assets);
        _assertSolvent();
    }

    // -- donations --------------------------------------------------------

    /// @dev Tokens sent directly to the vault do not change any accounting variable or preview.
    function check_donation_doesNotMovePrice(uint256 donation, uint256 probe) public {
        _arbitraryState();
        Snapshot memory pre = _snapshot();
        uint256 totalBefore = vault.totalAssets();
        uint256 previewDepositBefore = vault.previewDeposit(probe);
        uint256 previewRedeemBefore = vault.previewRedeem(probe);

        vm.assume(donation <= type(uint256).max - pre.vaultTokens);
        token.mint(address(vault), donation);
        Snapshot memory post = _snapshot();

        assert(post.idle == pre.idle && post.ext == pre.ext && post.supply == pre.supply);
        assert(vault.totalAssets() == totalBefore);
        assert(vault.previewDeposit(probe) == previewDepositBefore);
        assert(vault.previewRedeem(probe) == previewRedeemBefore);
        _assertSolvent();
    }
}
