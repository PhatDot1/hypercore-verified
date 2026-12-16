// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

/// @notice Drives the vault with four depositors and a manager that never reports a loss, and
///         checks after every call that the share price did not fall.
/// @dev The price is the fraction `(totalAssets + 1) / (totalSupply + V)`, the one the
///      conversions use. "Did not fall" is checked exactly, by cross-multiplication.
contract VaultPriceHandler is Test {
    uint256 internal constant V = 1e6;
    uint256 public constant INITIAL = 1_000_000_000e6;

    MockERC20 public token;
    ReferenceShareVault public vault;
    address public manager;
    address[4] public actors = [address(0xB1), address(0xB2), address(0xB3), address(0xB4)];

    /// @dev Set when a call lowered the price. Checked by the invariant.
    bool public priceFell;
    /// @dev Set when a deposit followed at once by the redemption of its shares paid out more
    ///      than was deposited.
    bool public roundTripProfited;
    uint256 public calls;

    constructor(MockERC20 token_, ReferenceShareVault vault_, address manager_) {
        token = token_;
        vault = vault_;
        manager = manager_;
        for (uint256 i = 0; i < 4; i++) {
            token.mint(actors[i], INITIAL);
            vm.prank(actors[i]);
            token.approve(address(vault), type(uint256).max);
        }
        token.mint(manager, INITIAL);
        vm.prank(manager);
        token.approve(address(vault), type(uint256).max);
    }

    modifier pricePreserved() {
        uint256 a0 = vault.totalAssets() + 1;
        uint256 s0 = vault.totalSupply() + V;
        _;
        uint256 a1 = vault.totalAssets() + 1;
        uint256 s1 = vault.totalSupply() + V;
        // a1 / s1 >= a0 / s0
        if (a1 * s0 < a0 * s1) priceFell = true;
        calls++;
    }

    function deposit(uint256 actorSeed, uint256 assets) external pricePreserved {
        address a = actors[actorSeed % 4];
        assets = bound(assets, 0, token.balanceOf(a));
        vm.prank(a);
        try vault.deposit(assets, a) {} catch {}
    }

    function redeem(uint256 actorSeed, uint256 shares) external pricePreserved {
        address a = actors[actorSeed % 4];
        shares = bound(shares, 0, vault.balanceOf(a));
        vm.prank(a);
        try vault.redeem(shares, a) {} catch {}
    }

    function depositThenRedeem(uint256 actorSeed, uint256 assets) external pricePreserved {
        address a = actors[actorSeed % 4];
        assets = bound(assets, 0, token.balanceOf(a));
        vm.startPrank(a);
        try vault.deposit(assets, a) returns (uint256 shares) {
            try vault.redeem(shares, a) returns (uint256 out) {
                if (out > assets) roundTripProfited = true;
            } catch {}
        } catch {}
        vm.stopPrank();
    }

    function transferShares(uint256 fromSeed, uint256 toSeed, uint256 shares) external pricePreserved {
        address from = actors[fromSeed % 4];
        shares = bound(shares, 0, vault.balanceOf(from));
        vm.prank(from);
        vault.transfer(actors[toSeed % 4], shares);
    }

    function deploy(uint256 assets) external pricePreserved {
        assets = bound(assets, 0, vault.idleAssets());
        vm.prank(manager);
        vault.deploy(assets);
    }

    function recall(uint256 assets) external pricePreserved {
        uint256 max = vault.externalAssets();
        uint256 held = token.balanceOf(manager);
        if (held < max) max = held;
        assets = bound(assets, 0, max);
        vm.prank(manager);
        vault.recall(assets);
    }

    /// @dev Reports the current external value or a higher one: never a loss.
    function reportGain(uint256 gain) external pricePreserved {
        gain = bound(gain, 0, 1_000_000e6);
        vm.prank(manager);
        try vault.report(vault.externalAssets() + gain) {} catch {}
    }

    function donate(uint256 amount) external pricePreserved {
        token.mint(address(vault), bound(amount, 0, 1_000_000e6));
    }

    function warp(uint256 dt) external pricePreserved {
        vm.warp(block.timestamp + bound(dt, 0, 30 minutes));
    }
}

/// @notice Stateful fuzzing. The corresponding statements about the share formulas are the
///         no-dilution theorems of the Lean model listed in `proofs/PROPERTIES.md`.
contract VaultPriceInvariantTest is Test {
    MockERC20 internal token;
    ReferenceShareVault internal vault;
    VaultPriceHandler internal handler;
    address internal constant MANAGER = address(0xA11CE);

    function setUp() public {
        token = new MockERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 1 hours);
        handler = new VaultPriceHandler(token, vault, MANAGER);
        targetContract(address(handler));
    }

    /// @dev Without a reported loss, no deposit, redemption, share transfer, deploy, recall,
    ///      gain report or donation lowers `(totalAssets + 1) / (totalSupply + V)`.
    function invariant_sharePriceNeverFallsWithoutReportedLoss() public view {
        assertFalse(handler.priceFell());
    }

    /// @dev A deposit followed at once by the redemption of the minted shares never pays out
    ///      more than the deposit, in any reachable state.
    function invariant_depositThenRedeemNeverProfits() public view {
        assertFalse(handler.roundTripProfited());
    }
}
