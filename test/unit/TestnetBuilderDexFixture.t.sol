// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {CoreAssetIds as A} from "../../src/CoreAssetIds.sol";

/// @notice Offline check of the builder-dex testnet session of 2026-12-15 (UTC): the payload of
///         the `RawAction` log of every transaction equals the output of the library encoder for
///         the parameters of that step (docs/BUILDER_DEX.md, docs/testnet-run/b*.json).
/// @dev The sending account is withheld and replaced by the placeholder address below, in the
///      fixture and here. All other bytes are as emitted. Transfers of USDC between dexes are
///      recomputed with `encodeDexUsdcTransfer`, except the step whose wei amount is not a
///      multiple of 100, which that function cannot produce.
contract TestnetBuilderDexFixtureTest is Test {
    address internal constant ACCOUNT = 0x1000000000000000000000000000000000000001;

    string internal json;
    uint256 internal checked;

    function setUp() public {
        json = vm.readFile("test/fixtures/testnet-run-builder-dex-2026-12-15.json");
    }

    function _expect(string memory label, uint256 actionId, bytes memory encoded) internal {
        string memory at = string.concat(".steps[", vm.toString(checked), "]");
        assertEq(vm.parseJsonString(json, string.concat(at, ".label")), label, "step order");
        assertEq(vm.parseJsonUint(json, string.concat(at, ".actionId")), actionId, "action id");
        assertEq(vm.parseJsonAddress(json, string.concat(at, ".sender")), ACCOUNT, "RawAction sender");
        assertEq(vm.parseJsonBytes(json, string.concat(at, ".rawAction")), encoded, label);
        checked++;
    }

    /// @dev The asset ids of the four markets of the session, from dex index and market index.
    function test_assetIdsOfTheSession() public pure {
        assertEq(A.builderPerpAssetId(60, 2), 700_002);
        assertEq(A.builderPerpAssetId(65, 29), 750_029);
        assertEq(A.builderPerpAssetId(65, 0), 750_000);
        assertEq(A.builderPerpAssetId(208, 0), 2_180_000);
    }

    function test_emittedBytesEqualEncoderOutput() public {
        _expect(
            "b01-a01-order-strict-isolated-no-margin",
            1,
            C.encodeLimitOrder(700_002, true, 80_000_000, 1_300_000_000, false, C.Tif.Gtc, 101)
        );
        _expect("b02-a07-class-transfer-to-perp", 7, C.encodeUsdClassTransfer(60_000_000, true));
        _expect(
            "b03-a01-order-strict-isolated-margin-in-main-dex",
            1,
            C.encodeLimitOrder(700_002, true, 80_000_000, 1_300_000_000, false, C.Tif.Gtc, 102)
        );
        _expect(
            "b04-a13-send-usdc-main-dex-to-builder-dex",
            13,
            C.encodeDexUsdcTransfer(ACCOUNT, 0, 60, 30_000_000)
        );
        _expect(
            "b05-a01-resting-order-strict-isolated",
            1,
            C.encodeLimitOrder(700_002, true, 80_000_000, 1_300_000_000, false, C.Tif.Gtc, 103)
        );
        _expect("b06-a11-cancel-by-cloid-builder", 11, C.encodeCancelByCloid(700_002, 103));
        _expect(
            "b07-a01-ioc-buy-strict-isolated",
            1,
            C.encodeLimitOrder(700_002, true, 93_000_000, 1_200_000_000, false, C.Tif.Ioc, 104)
        );
        _expect(
            "b08-a01-reduce-only-close-strict-isolated",
            1,
            C.encodeLimitOrder(700_002, false, 88_000_000, 1_200_000_000, true, C.Tif.Ioc, 105)
        );
        _expect(
            "b09-a13-send-builder-to-builder-sub-cent",
            13,
            C.encodeSendAsset(ACCOUNT, address(0), 60, 65, 0, 123_456_789)
        );
        _expect(
            "b10-a13-send-builder-to-builder-six-decimals",
            13,
            C.encodeDexUsdcTransfer(ACCOUNT, 60, 65, 1_234_567)
        );
        _expect("b11-a13-send-builder-to-builder", 13, C.encodeDexUsdcTransfer(ACCOUNT, 60, 65, 27_000_000));
        _expect(
            "b12-a01-ioc-buy-no-cross",
            1,
            C.encodeLimitOrder(750_029, true, 7_320_000_000, 15_000_000, false, C.Tif.Ioc, 106)
        );
        _expect(
            "b13-a01-reduce-only-close-no-cross",
            1,
            C.encodeLimitOrder(750_029, false, 7_200_000_000, 15_000_000, true, C.Tif.Ioc, 107)
        );
        _expect(
            "b14-a13-send-to-third-builder-dex", 13, C.encodeDexUsdcTransfer(ACCOUNT, 65, 252, 27_000_000)
        );
        _expect(
            "b15-a01-ioc-sell-cross-eligible",
            1,
            C.encodeLimitOrder(750_000, false, 2_780_000_000_000, 40_000, false, C.Tif.Ioc, 108)
        );
        _expect(
            "b16-a01-reduce-only-close-cross-eligible",
            1,
            C.encodeLimitOrder(750_000, true, 3_100_000_000_000, 40_000, true, C.Tif.Ioc, 109)
        );
        _expect(
            "b17-a01-reduce-only-close-cross-eligible-inside-band",
            1,
            C.encodeLimitOrder(750_000, true, 3_095_000_000_000, 40_000, true, C.Tif.Ioc, 110)
        );
        _expect(
            "b18-a01-reduce-only-close-cross-eligible-near-oracle",
            1,
            C.encodeLimitOrder(750_000, true, 2_830_000_000_000, 40_000, true, C.Tif.Ioc, 111)
        );
        _expect(
            "b19-a16-set-unified-account", 16, C.encodeSetAbstraction(ACCOUNT, C.Abstraction.UnifiedAccount)
        );
        _expect(
            "b20-a01-ioc-buy-strict-isolated-unified",
            1,
            C.encodeLimitOrder(700_002, true, 93_000_000, 1_200_000_000, false, C.Tif.Ioc, 112)
        );
        _expect(
            "b21-a01-reduce-only-close-unified",
            1,
            C.encodeLimitOrder(700_002, false, 88_000_000, 1_200_000_000, true, C.Tif.Ioc, 113)
        );
        _expect(
            "b22-a13-send-to-builder-dex-unified",
            13,
            C.encodeDexUsdcTransfer(ACCOUNT, C.SPOT_DEX, 60, 5_000_000)
        );
        _expect("b23-a16-set-disabled", 16, C.encodeSetAbstraction(ACCOUNT, C.Abstraction.Disabled));
        _expect(
            "b24-a01-order-disabled-mode-spot-only",
            1,
            C.encodeLimitOrder(700_002, true, 80_000_000, 1_300_000_000, false, C.Tif.Gtc, 114)
        );
        _expect("b25-a07-class-transfer-to-perp-disabled", 7, C.encodeUsdClassTransfer(40_000_000, true));
        _expect(
            "b26-a01-ioc-buy-disabled-margin-in-main-dex",
            1,
            C.encodeLimitOrder(700_002, true, 93_000_000, 1_200_000_000, false, C.Tif.Ioc, 115)
        );
        _expect(
            "b27-a13-send-spot-to-builder-dex",
            13,
            C.encodeDexUsdcTransfer(ACCOUNT, C.SPOT_DEX, 208, 52_000_000)
        );
        _expect(
            "b28-a01-ioc-buy-toward-cap",
            1,
            C.encodeLimitOrder(2_180_000, true, 61_161_000_000, 76_000_000, false, C.Tif.Ioc, 116)
        );
        _expect(
            "b29-a01-ioc-buy-over-cap",
            1,
            C.encodeLimitOrder(2_180_000, true, 61_161_000_000, 4_000_000, false, C.Tif.Ioc, 117)
        );
        _expect(
            "b30-a01-reduce-only-close-at-cap",
            1,
            C.encodeLimitOrder(2_180_000, false, 61_161_000_000, 76_000_000, true, C.Tif.Ioc, 118)
        );
        _expect(
            "b31-a13-send-builder-dex-to-spot",
            13,
            C.encodeDexUsdcTransfer(ACCOUNT, 208, C.SPOT_DEX, 51_160_000)
        );
        _expect("b32-a07-class-transfer-to-spot", 7, C.encodeUsdClassTransfer(18_000_000, false));
        assertEq(checked, vm.parseJsonUint(json, ".count"), "every step of the fixture is checked");
    }
}
