// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

/// @notice Drives the vault through random sequences of deposits, redemptions, share transfers,
///         manager moves, value reports and direct token donations.
contract VaultHandler is Test {
    MockERC20 public token;
    ReferenceShareVault public vault;
    address public manager;
    address[3] public actors = [address(0xA1), address(0xA2), address(0xA3)];

    uint256 public constant INITIAL = 1_000_000_000e6;

    /// @dev Net assets each actor has paid into the vault minus assets received from it.
    mapping(address => int256) public netPaid;
    uint256 public donated;
    /// @dev Sum over reports of (new external value - previous external value).
    int256 public reportedPnl;

    constructor(MockERC20 token_, ReferenceShareVault vault_, address manager_) {
        token = token_;
        vault = vault_;
        manager = manager_;
        for (uint256 i = 0; i < 3; i++) {
            token.mint(actors[i], INITIAL);
            vm.prank(actors[i]);
            token.approve(address(vault), type(uint256).max);
        }
        token.mint(manager, INITIAL);
        vm.prank(manager);
        token.approve(address(vault), type(uint256).max);
    }

    function deposit(uint256 actorSeed, uint256 assets) external {
        address a = actors[actorSeed % 3];
        assets = bound(assets, 0, token.balanceOf(a));
        vm.prank(a);
        try vault.deposit(assets, a) {
            netPaid[a] += int256(assets);
        } catch {}
    }

    function redeem(uint256 actorSeed, uint256 shares) external {
        address a = actors[actorSeed % 3];
        shares = bound(shares, 0, vault.balanceOf(a));
        vm.prank(a);
        try vault.redeem(shares, a) returns (uint256 assets) {
            netPaid[a] -= int256(assets);
        } catch {}
    }

    function transferShares(uint256 fromSeed, uint256 toSeed, uint256 shares) external {
        address from = actors[fromSeed % 3];
        address to = actors[toSeed % 3];
        shares = bound(shares, 0, vault.balanceOf(from));
        vm.prank(from);
        vault.transfer(to, shares);
    }

    function deploy(uint256 assets) external {
        assets = bound(assets, 0, vault.idleAssets());
        vm.prank(manager);
        vault.deploy(assets);
    }

    function recall(uint256 assets) external {
        uint256 max = vault.externalAssets();
        uint256 held = token.balanceOf(manager);
        if (held < max) max = held;
        assets = bound(assets, 0, max);
        vm.prank(manager);
        vault.recall(assets);
    }

    function report(uint256 newExternal) external {
        newExternal = bound(newExternal, 0, 4 * INITIAL);
        int256 delta = int256(newExternal) - int256(vault.externalAssets());
        vm.prank(manager);
        try vault.report(newExternal) {
            reportedPnl += delta;
        } catch {}
    }

    function donate(uint256 amount) external {
        amount = bound(amount, 0, 1_000_000e6);
        token.mint(address(vault), amount);
        donated += amount;
    }

    function warp(uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 0, 2 hours));
    }

    function sumShares() external view returns (uint256 total) {
        for (uint256 i = 0; i < 3; i++) {
            total += vault.balanceOf(actors[i]);
        }
    }
}

/// @notice Stateful fuzzing (Foundry invariant testing). These properties are fuzzed, not proven.
///         The per-operation proofs are in `test/symbolic/VaultSym.t.sol`.
contract VaultInvariantTest is Test {
    MockERC20 internal token;
    ReferenceShareVault internal vault;
    VaultHandler internal handler;
    address internal constant MANAGER = address(0xA11CE);

    function setUp() public {
        token = new MockERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 1 hours);
        handler = new VaultHandler(token, vault, MANAGER);
        targetContract(address(handler));
    }

    /// @dev The vault always holds at least the tokens it accounts for as idle.
    function invariant_idleAssetsAreBacked() public view {
        assertLe(vault.idleAssets(), token.balanceOf(address(vault)));
    }

    /// @dev Tokens held beyond the idle accounting are exactly the donations.
    function invariant_surplusEqualsDonations() public view {
        assertEq(token.balanceOf(address(vault)) - vault.idleAssets(), handler.donated());
    }

    /// @dev Total supply equals the sum of all share balances.
    function invariant_supplyEqualsSumOfBalances() public view {
        assertEq(vault.totalSupply(), handler.sumShares());
    }

    /// @dev Total assets equal net deposits plus the reported profit and loss.
    function invariant_totalAssetsEqualNetFlowsPlusReportedPnl() public view {
        int256 net;
        for (uint256 i = 0; i < 3; i++) {
            net += handler.netPaid(handler.actors(i));
        }
        assertEq(int256(vault.totalAssets()), net + handler.reportedPnl());
    }

    /// @dev Redeeming every outstanding share never claims more than the total assets.
    function invariant_allSharesClaimAtMostTotalAssets() public view {
        assertLe(vault.previewRedeem(vault.totalSupply()), vault.totalAssets());
    }

    function invariant_totalAssetsWithinCap() public view {
        assertLe(vault.totalAssets(), vault.MAX_TOTAL_ASSETS());
    }
}
