// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

// The text between the two markers is the integration example of README.md, character for
// character (tools/check_readme_example.py compares them). It compiles here through the
// remapping `hypercore-verified/=src/` of foundry.toml.

// README-EXAMPLE-BEGIN
import {CoreActionCodec} from "hypercore-verified/CoreActionCodec.sol";
import {CoreActionSender} from "hypercore-verified/CoreActionSender.sol";
import {CoreRead} from "hypercore-verified/CoreRead.sol";
import {CoreUnits} from "hypercore-verified/CoreUnits.sol";

/// Buys a perp at the oracle price plus a margin, as its own HyperCore account.
contract MinimalPerpBuyer {
    address public immutable owner = msg.sender;

    /// @param asset Asset id as used in orders: the index for a default-dex perp,
    ///        100000 + dex * 10000 + index for a builder-deployed perp.
    /// @param lots Size in units of 10^-szDecimals.
    function buy(uint32 asset, uint64 lots, uint16 slippageBps) external returns (uint64 limitPx) {
        require(msg.sender == owner, "not owner");
        // An action from an address that is not yet a HyperCore account has no effect.
        require(CoreRead.coreUserExists(address(this)), "no HyperCore account");

        // The reads take the perp index; the ...OfAsset forms derive it from the asset id.
        uint8 szDecimals = CoreRead.perpAssetInfoOfAsset(asset).szDecimals;
        uint64 oracle = CoreUnits.perpPxToWire(CoreRead.oraclePxOfAsset(asset), szDecimals);

        // Wire prices are human prices times 10^8. Round down onto the tick grid.
        uint256 px = uint256(oracle) * (10_000 + slippageBps) / 10_000;
        require(px <= type(uint64).max, "price out of range");
        limitPx = CoreUnits.floorWirePx(uint64(px), szDecimals, false);

        // Reverts unless price and size satisfy the tick and lot rules. The order is only
        // submitted: HyperCore processes it after the block and may still reject it.
        CoreActionSender.limitOrderChecked({
            szDecimals: szDecimals,
            isSpot: false,
            asset: asset,
            isBuy: true,
            limitPx: limitPx,
            sz: CoreUnits.lotsToWireSz(lots, szDecimals),
            reduceOnly: false,
            tif: CoreActionCodec.Tif.Ioc,
            cloid: CoreActionCodec.NO_CLOID
        });
    }
}
// README-EXAMPLE-END

import {Test} from "forge-std/Test.sol";
import {ICoreWriter} from "hypercore-verified/interfaces/ICoreWriter.sol";
import {MockCoreWriter} from "./CoreActionSender.t.sol";

/// @notice Runs the README example against mocked system contracts, on a default-dex perp and
///         on a builder-deployed perp.
contract ReadmeExampleTest is Test {
    address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;
    MinimalPerpBuyer internal buyer;

    function setUp() public {
        vm.etch(CORE_WRITER, address(new MockCoreWriter()).code);
        buyer = new MinimalPerpBuyer();
        vm.mockCall(CoreRead.CORE_USER_EXISTS, abi.encode(address(buyer)), abi.encode(true));
    }

    function _mockMarket(uint32 perpIndex, uint8 szDecimals, uint64 rawOraclePx) internal {
        CoreRead.PerpAssetInfo memory info = CoreRead.PerpAssetInfo({
            coin: "X", marginTableId: 1, szDecimals: szDecimals, maxLeverage: 10, onlyIsolated: false
        });
        vm.mockCall(CoreRead.PERP_ASSET_INFO, abi.encode(perpIndex), abi.encode(info));
        vm.mockCall(CoreRead.ORACLE_PX, abi.encode(perpIndex), abi.encode(rawOraclePx));
    }

    function test_defaultDexPerp() public {
        _mockMarket(0, 5, 471_153); // 47115.3
        vm.expectEmit(true, false, false, true, CORE_WRITER);
        emit ICoreWriter.RawAction(
            address(buyer),
            CoreActionCodec.encodeLimitOrder(0, true, 47_162e8, 50_000_000, false, CoreActionCodec.Tif.Ioc, 0)
        );
        assertEq(buyer.buy(0, 50_000, 10), 47_162e8);
    }

    function test_builderPerp_readsIndexOrdersAssetId() public {
        // Dex 1, market 0: asset id 110000, perp index 10000.
        _mockMarket(10_000, 2, 25_000_000); // 2500.0000
        vm.expectEmit(true, false, false, true, CORE_WRITER);
        emit ICoreWriter.RawAction(
            address(buyer),
            CoreActionCodec.encodeLimitOrder(110_000, true, 2512.5e8, 1e6, false, CoreActionCodec.Tif.Ioc, 0)
        );
        assertEq(buyer.buy(110_000, 1, 50), 2512.5e8);
    }

    function test_withoutCoreAccount_reverts() public {
        vm.mockCall(CoreRead.CORE_USER_EXISTS, abi.encode(address(buyer)), abi.encode(false));
        vm.expectRevert("no HyperCore account");
        buyer.buy(0, 1, 10);
    }

    function test_onlyOwner() public {
        vm.prank(address(0xBAD));
        vm.expectRevert("not owner");
        buyer.buy(0, 1, 10);
    }
}
