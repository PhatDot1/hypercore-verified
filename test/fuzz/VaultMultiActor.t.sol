// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

/// @dev Multi-actor handler. Reports are restricted to "honest" values: the manager's real token
/// @dev balance attributable to the vault plus/minus a bounded pnl that is actually minted/burned,
/// @dev so that value cannot be created by the report itself.
contract VaultMultiActorHandler is Test {
    ReferenceShareVault public vault;
    MockERC20 public token;
    address public manager;
    address[5] public actors;

    mapping(address => uint256) public paidIn;
    mapping(address => uint256) public paidOut;
    uint256 public totalIn;
    uint256 public totalOut;
    int256 public pnl; // realised external pnl, actually minted to / burned from the manager
    bool public usePnl;

    constructor(ReferenceShareVault v, MockERC20 t, address m, bool usePnl_) {
        vault = v;
        token = t;
        manager = m;
        usePnl = usePnl_;
        for (uint256 i = 0; i < 5; i++) {
            actors[i] = address(uint160(0xA000 + i));
            vm.prank(actors[i]);
            token.approve(address(v), type(uint256).max);
        }
        vm.prank(m);
        token.approve(address(v), type(uint256).max);
    }

    function _fresh() internal {
        // keep the report fresh so staleness does not mask accounting paths
        uint256 ext = vault.externalAssets();
        if (ext != 0) {
            vm.prank(manager);
            vault.report(ext);
        }
    }

    function deposit(uint256 seed, uint256 assets, uint8 shape) external {
        address a = actors[seed % 5];
        // mix of dust, mid and huge deposits
        if (shape % 3 == 0) assets = bound(assets, 1, 1000);
        else if (shape % 3 == 1) assets = bound(assets, 1, 1e12);
        else assets = bound(assets, 1, 1e30);
        token.mint(a, assets);
        _fresh();
        vm.prank(a);
        try vault.deposit(assets, a) returns (uint256) {
            paidIn[a] += assets;
            totalIn += assets;
        } catch {
            vm.prank(a);
            token.transfer(address(0xdead), assets);
        }
    }

    function redeem(uint256 seed, uint256 shares, uint8 shape) external {
        address a = actors[seed % 5];
        uint256 bal = vault.balanceOf(a);
        if (bal == 0) return;
        if (shape % 3 == 0) shares = bound(shares, 1, bal > 2_000_000 ? 2_000_000 : bal);
        else shares = bound(shares, 1, bal);
        _fresh();
        vm.prank(a);
        try vault.redeem(shares, a) returns (uint256 assets) {
            paidOut[a] += assets;
            totalOut += assets;
        } catch {}
    }

    function transferShares(uint256 f, uint256 t, uint256 shares) external {
        address from = actors[f % 5];
        address to = actors[t % 5];
        shares = bound(shares, 0, vault.balanceOf(from));
        // value moved between actors is booked as a payment so per-actor gain stays meaningful
        uint256 value = vault.previewRedeem(shares);
        vm.prank(from);
        vault.transfer(to, shares);
        paidOut[from] += value;
        paidIn[to] += value;
    }

    function deploy(uint256 assets) external {
        assets = bound(assets, 0, vault.idleAssets());
        vm.prank(manager);
        vault.deploy(assets);
    }

    function recall(uint256 assets) external {
        uint256 max = vault.externalAssets();
        uint256 mb = token.balanceOf(manager);
        if (mb < max) max = mb;
        assets = bound(assets, 0, max);
        vm.prank(manager);
        vault.recall(assets);
    }

    /// @dev Honest report with real pnl: mint or burn manager tokens, then report the manager balance.
    function reportPnl(uint256 amt, bool gain) external {
        if (!usePnl) return;
        uint256 mb = token.balanceOf(manager);
        if (gain) {
            amt = bound(amt, 0, mb / 2 + 1e6);
            if (vault.idleAssets() + mb + amt > vault.MAX_TOTAL_ASSETS()) return;
            token.mint(manager, amt);
            pnl += int256(amt);
        } else {
            amt = bound(amt, 0, mb);
            vm.prank(manager);
            token.transfer(address(0xdead), amt);
            pnl -= int256(amt);
        }
        uint256 nb = token.balanceOf(manager);
        vm.prank(manager);
        vault.report(nb);
    }

    function donate(uint256 amount) external {
        amount = bound(amount, 0, 1e30);
        token.mint(address(vault), amount);
    }

    function sumShares() external view returns (uint256 s) {
        for (uint256 i = 0; i < 5; i++) {
            s += vault.balanceOf(actors[i]);
        }
    }

    function sumClaims() external view returns (uint256 s) {
        for (uint256 i = 0; i < 5; i++) {
            s += vault.previewRedeem(vault.balanceOf(actors[i]));
        }
    }
}

/// @dev Invariants with NO reports at all: nothing but rounding can move value.
contract VaultMultiActorNoPnlInvariantTest is Test {
    ReferenceShareVault vault;
    MockERC20 token;
    VaultMultiActorHandler h;
    address manager = address(0xAA11);

    function setUp() public virtual {
        token = new MockERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), manager, 1 hours);
        h = new VaultMultiActorHandler(vault, token, manager, _usePnl());
        targetContract(address(h));
    }

    function _usePnl() internal pure virtual returns (bool) {
        return false;
    }

    /// @dev The vault never pays out more than it took in plus realised pnl.
    function invariant_noValueCreated() public view {
        assertLe(int256(h.totalOut()), int256(h.totalIn()) + (h.pnl() > 0 ? h.pnl() : int256(0)));
    }

    /// @dev Accounting identity: totalAssets == in - out + pnl.
    function invariant_totalAssetsIdentity() public view {
        assertEq(int256(vault.totalAssets()), int256(h.totalIn()) - int256(h.totalOut()) + h.pnl());
    }

    /// @dev The sum of the holders' claims, each computed and rounded separately, is at most the total
    /// @dev assets.
    function invariant_sumOfClaimsLeTotal() public view {
        assertLe(h.sumClaims(), vault.totalAssets());
    }

    function invariant_supplyIsSum() public view {
        assertEq(vault.totalSupply(), h.sumShares());
    }

    /// @dev With no pnl, no set of actors is collectively ahead: paid out + claims <= paid in.
    function invariant_noCollectiveProfitWithoutPnl() public view {
        if (h.usePnl()) return;
        assertLe(h.totalOut() + h.sumClaims(), h.totalIn());
    }

    /// @dev With no pnl, an individual actor can be ahead only by rounding dust left by others.
    /// @dev Records the largest individual gain seen; fails if it exceeds a dust bound.
    function invariant_individualGainIsDust() public view {
        if (h.usePnl()) return;
        for (uint256 i = 0; i < 5; i++) {
            address a = h.actors(i);
            uint256 have = h.paidOut(a) + vault.previewRedeem(vault.balanceOf(a));
            if (have > h.paidIn(a)) {
                // every deposit/redeem leaves < 1 unit + virtual-share dust; 4096 calls max
                assertLe(have - h.paidIn(a), 1e4, "individual gain beyond dust");
            }
        }
    }

    /// @dev Liveness: once everything is recalled, every holder can redeem all shares whose claim is at
    /// @dev least one asset unit. A balance whose claim rounds to zero cannot be redeemed.
    function invariant_everyoneCanExit() public {
        uint256 snap = vm.snapshotState();
        uint256 ext = vault.externalAssets();
        uint256 mb = token.balanceOf(manager);
        if (ext > mb) {
            vm.revertToState(snap);
            return; // manager cannot cover (only possible with pnl handler mid-loss); skip
        }
        vm.prank(manager);
        vault.recall(ext);
        for (uint256 i = 0; i < 5; i++) {
            address a = h.actors(i);
            uint256 bal = vault.balanceOf(a);
            if (bal == 0) continue;
            if (vault.previewRedeem(bal) == 0) continue;
            vm.prank(a);
            vault.redeem(bal, a);
        }
        assertLe(vault.idleAssets(), token.balanceOf(address(vault)));
        vm.revertToState(snap);
    }
}

contract VaultMultiActorPnlInvariantTest is VaultMultiActorNoPnlInvariantTest {
    function _usePnl() internal pure override returns (bool) {
        return true;
    }
}

