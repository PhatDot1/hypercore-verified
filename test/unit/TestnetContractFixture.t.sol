// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {CoreAssetIds as A} from "../../src/CoreAssetIds.sol";

/// @notice Offline check of the contract-sender testnet session of 2026-12-16 (UTC): the payload
///         of the `RawAction` log of each of the 29 transactions that sent an action equals the
///         output of the library encoder for the parameters of that step
///         (docs/CONTRACT_SENDER.md, docs/testnet-run/c*.json).
/// @dev The sender of each log is the contract (`ExampleCoreAccount`), replaced by the placeholder
///      address `ACCOUNT` in the fixture and here; its owner is replaced by `OWNER`. All other
///      bytes are as emitted.
contract TestnetContractFixtureTest is Test {
    address internal constant ACCOUNT = 0x1000000000000000000000000000000000000007;
    address internal constant OWNER = 0x1000000000000000000000000000000000000001;

    string internal json;
    uint256 internal checked;

    function setUp() public {
        json = vm.readFile("test/fixtures/testnet-run-contract-2026-12-16.json");
    }

    function _expect(string memory label, uint256 actionId, bytes memory encoded) internal {
        string memory at = string.concat(".steps[", vm.toString(checked), "]");
        assertEq(vm.parseJsonString(json, string.concat(at, ".label")), label, "step order");
        assertEq(vm.parseJsonUint(json, string.concat(at, ".actionId")), actionId, "action id");
        assertEq(vm.parseJsonAddress(json, string.concat(at, ".sender")), ACCOUNT, "RawAction sender");
        assertEq(vm.parseJsonBytes(json, string.concat(at, ".rawAction")), encoded, label);
        checked++;
    }

    /// @dev Asset ids of the session: BTC on the default dex, a USDC-collateral builder market,
    ///      a builder market whose collateral token is not USDC, and a spot market.
    function test_assetIdsOfTheSession() public pure {
        assertEq(A.builderPerpAssetId(60, 2), 700_002);
        assertEq(A.builderPerpAssetId(152, 1), 1_620_001);
        assertEq(A.spotAssetId(1338), 11_338);
        assertEq(A.perpIndexOfAssetId(700_002), 600_002);
    }

    function test_emittedBytesEqualEncoderOutput() public {
        _expect(
            "c03-set-unified-before-account-exists",
            16,
            C.encodeSetAbstraction(ACCOUNT, C.Abstraction.UnifiedAccount)
        );
        _expect("c06-class-transfer-to-perp", 7, C.encodeUsdClassTransfer(30_000_000, true));
        _expect("c07-class-transfer-and-observe-same-tx", 7, C.encodeUsdClassTransfer(5_000_000, true));
        _expect("c09-class-transfer-to-spot", 7, C.encodeUsdClassTransfer(5_000_000, false));
        _expect(
            "c10-resting-order-main-dex",
            1,
            C.encodeLimitOrder(3, true, 4_200_000_000_000, 30_000, false, C.Tif.Gtc, 201)
        );
        _expect("c11-cancel-by-cloid-main-dex", 11, C.encodeCancelByCloid(3, 201));
        _expect(
            "c12-ioc-buy-main-dex",
            1,
            C.encodeLimitOrder(3, true, 4_500_000_000_000, 30_000, false, C.Tif.Ioc, 202)
        );
        _expect(
            "c14-reduce-only-close-main-dex",
            1,
            C.encodeLimitOrder(3, false, 4_400_000_000_000, 30_000, true, C.Tif.Ioc, 203)
        );
        _expect(
            "c15-order-builder-dex-no-margin",
            1,
            C.encodeLimitOrder(700_002, true, 92_000_000, 1_300_000_000, false, C.Tif.Ioc, 204)
        );
        _expect("c16-usdc-main-dex-to-builder-dex", 13, C.encodeDexUsdcTransfer(ACCOUNT, 0, 60, 14_000_000));
        _expect(
            "c17-ioc-buy-builder-dex",
            1,
            C.encodeLimitOrder(700_002, true, 92_000_000, 1_300_000_000, false, C.Tif.Ioc, 205)
        );
        _expect(
            "c19-reduce-only-close-builder-dex",
            1,
            C.encodeLimitOrder(700_002, false, 89_000_000, 1_300_000_000, true, C.Tif.Ioc, 206)
        );
        _expect(
            "c20-usdc-builder-dex-to-spot", 13, C.encodeDexUsdcTransfer(ACCOUNT, 60, C.SPOT_DEX, 13_000_000)
        );
        _expect("c21-set-unified-account", 16, C.encodeSetAbstraction(ACCOUNT, C.Abstraction.UnifiedAccount));
        _expect(
            "c22-ioc-buy-builder-dex-unified",
            1,
            C.encodeLimitOrder(700_002, true, 92_000_000, 1_300_000_000, false, C.Tif.Ioc, 207)
        );
        _expect(
            "c23-reduce-only-close-unified",
            1,
            C.encodeLimitOrder(700_002, false, 89_000_000, 1_300_000_000, true, C.Tif.Ioc, 208)
        );
        _expect(
            "c24-set-portfolio-margin", 16, C.encodeSetAbstraction(ACCOUNT, C.Abstraction.PortfolioMargin)
        );
        _expect("c26-set-disabled", 16, C.encodeSetAbstraction(ACCOUNT, C.Abstraction.Disabled));
        _expect("c27-spot-send-to-owner", 6, C.encodeSpotSend(OWNER, 0, 5_946_000_000));
        _expect(
            "c28-spot-buy-usdh",
            1,
            C.encodeLimitOrder(11_338, true, 80_000_000, 2_000_000_000, false, C.Tif.Ioc, 209)
        );
        _expect(
            "c29-order-usdh-dex-no-collateral",
            1,
            C.encodeLimitOrder(1_620_001, true, 4_600_000_000, 25_000_000, false, C.Tif.Gtc, 210)
        );
        _expect(
            "c30-send-usdh-spot-to-dex",
            13,
            C.encodeSendAsset(ACCOUNT, address(0), C.SPOT_DEX, 152, 1_452, 1_500_000_000)
        );
        _expect(
            "c31-resting-order-usdh-dex",
            1,
            C.encodeLimitOrder(1_620_001, true, 4_600_000_000, 25_000_000, false, C.Tif.Gtc, 211)
        );
        _expect("c32-cancel-usdh-dex", 11, C.encodeCancelByCloid(1_620_001, 211));
        _expect(
            "c33-send-usdh-dex-to-spot",
            13,
            C.encodeSendAsset(ACCOUNT, address(0), 152, C.SPOT_DEX, 1_452, 1_500_000_000)
        );
        _expect(
            "c34-spot-sell-usdh",
            1,
            C.encodeLimitOrder(11_338, false, 77_000_000, 1_999_000_000, false, C.Tif.Ioc, 212)
        );
        _expect(
            "c35-spot-sell-usdh-at-bid",
            1,
            C.encodeLimitOrder(11_338, false, 77_550_000, 1_999_000_000, false, C.Tif.Ioc, 213)
        );
        _expect("c36-spot-send-usdc-to-owner", 6, C.encodeSpotSend(OWNER, 0, 1_400_000_000));
        _expect("c37-spot-send-usdh-to-owner", 6, C.encodeSpotSend(OWNER, 1_452, 1_999_720_002));
        assertEq(checked, 29, "steps checked");
        assertEq(vm.parseJsonUint(json, ".count"), 29, "steps in fixture");
    }
}
