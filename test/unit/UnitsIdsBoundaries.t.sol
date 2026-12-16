// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {CoreUnits as U} from "../../src/CoreUnits.sol";
import {CoreAssetIds as A} from "../../src/CoreAssetIds.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {ExampleCoreTrader} from "../../src/examples/ExampleCoreTrader.sol";

/// @notice External wrappers, so that a revert of a library function can be observed.
contract UnitsIdsExt {
    function lotsToWireSz(uint64 l, uint8 d) external pure returns (uint64) {
        return U.lotsToWireSz(l, d);
    }

    function perpPxToWire(uint64 p, uint8 d) external pure returns (uint64) {
        return U.perpPxToWire(p, d);
    }

    function spotPxToWire(uint64 p, uint8 d) external pure returns (uint64) {
        return U.spotPxToWire(p, d);
    }

    function isValid(uint64 p, uint8 d, bool s) external pure returns (bool) {
        return U.isValidWirePx(p, d, s);
    }

    function floorPx(uint64 p, uint8 d, bool s) external pure returns (uint64) {
        return U.floorWirePx(p, d, s);
    }

    function ceilPx(uint64 p, uint8 d, bool s) external pure returns (uint64) {
        return U.ceilWirePx(p, d, s);
    }

    function tokenIndexOfSystemAddress2(address a, uint64 hype) external pure returns (uint64) {
        return A.tokenIndexOfSystemAddress(a, hype);
    }

    function evmToCore(uint256 a, int8 e) external pure returns (uint64, uint256) {
        return U.evmToCoreWei(a, e);
    }

    function coreToEvm(uint64 a, int8 e) external pure returns (uint256, uint64) {
        return U.coreToEvmWei(a, e);
    }

    function perpIndexOfAssetId(uint32 a) external pure returns (uint32) {
        return A.perpIndexOfAssetId(a);
    }

    function builderPerpAssetId(uint32 d, uint32 n) external pure returns (uint32) {
        return A.builderPerpAssetId(d, n);
    }

    function spotAssetId(uint32 n) external pure returns (uint32) {
        return A.spotAssetId(n);
    }

    function outcomeAssetId(uint32 o, uint8 s) external pure returns (uint32) {
        return A.outcomeAssetId(o, s);
    }

    function tokenIndexOfSystemAddress(address a) external pure returns (uint64) {
        return A.tokenIndexOfSystemAddress(a);
    }

    function assetIdOfPerpIndex(uint32 a) external pure returns (uint32) {
        return A.assetIdOfPerpIndex(a);
    }
}

/// @notice Records the last action sent to the CoreWriter address.
contract RecordingCoreWriter {
    bytes public last;
    uint256 public n;

    function sendRawAction(bytes calldata data) external {
        last = data;
        n++;
    }
}

/// @notice Boundary values of the unit conversions and asset ids, the tick rule against a
///         reference written by digit counting, and the trader example on a builder-deployed
///         perp. Unit and fuzz tests.
contract UnitsIdsBoundariesTest is Test {
    UnitsIdsExt internal ext = new UnitsIdsExt();

    // ---- independent reference for the documented tick rule: digit stripping ----
    function _refValid(uint64 p, uint8 szDecimals, bool isSpot) internal pure returns (bool) {
        if (p == 0) return false;
        uint256 maxDec = isSpot ? 8 : 6;
        uint256 allowedDecimals = maxDec - szDecimals; // decimal places allowed
        // number of decimal places used by p / 1e8
        uint256 q = p;
        uint256 trailing = 0;
        while (trailing < 8 && q % 10 == 0) {
            q /= 10;
            trailing++;
        }
        uint256 decimalsUsed = 8 - trailing;
        if (decimalsUsed > allowedDecimals) return false;
        if (decimalsUsed == 0) return true; // integer price
        // significant figures: strip all trailing zeros, count digits
        uint256 m = p;
        while (m % 10 == 0) m /= 10;
        uint256 digits = 0;
        while (m != 0) {
            m /= 10;
            digits++;
        }
        return digits <= 5;
    }

    /// isValidWirePx equals an independently written reference of the documented rule.
    function testFuzz_isValid_matchesReference(uint64 p, uint8 d, bool isSpot, uint8 shape) public view {
        d = uint8(bound(d, 0, isSpot ? 8 : 6));
        // bias towards few significant figures
        if (shape % 3 == 0) {
            uint256 m = bound(p, 1, 199_999);
            uint256 e = shape % 15;
            uint256 v = m * 10 ** e;
            if (v > type(uint64).max) v = m;
            p = uint64(v);
        }
        assertEq(ext.isValid(p, d, isSpot), _refValid(p, d, isSpot));
    }

    /// floorWirePx output is zero or valid by the independent reference; never above input;
    ///     and no valid price lies strictly between the floor and the input.
    function testFuzz_floor_validByReference(uint64 p, uint8 d, bool isSpot) public view {
        d = uint8(bound(d, 0, isSpot ? 8 : 6));
        uint64 f = ext.floorPx(p, d, isSpot);
        assertLe(f, p);
        if (f != 0) assertTrue(_refValid(f, d, isSpot), "floor not valid");
        if (_refValid(p, d, isSpot)) assertEq(f, p);
    }

    function test_floor_isGreatestValidBelow_smallExhaustive() public view {
        // exhaustive on a window around magnitude changes, perp szDecimals 0 (unit 100)
        uint64[4] memory starts = [uint64(1), 9_999_900, 99_999_000, 999_990_000];
        for (uint256 s = 0; s < starts.length; s++) {
            uint64 lastValid = 0;
            for (uint64 p = starts[s] > 3000 ? starts[s] - 3000 : 1; p < starts[s] + 3000; p++) {
                if (_refValid(p, 0, false)) lastValid = p;
                uint64 f = ext.floorPx(p, 0, false);
                if (lastValid != 0) assertEq(f, lastValid, "floor is not the greatest valid price <= p");
            }
        }
    }

    /// Boundaries of unit conversions.
    function test_unitBoundaries() public {
        assertEq(ext.lotsToWireSz(type(uint64).max, 8), type(uint64).max);
        vm.expectRevert();
        ext.lotsToWireSz(type(uint64).max, 7);
        vm.expectRevert();
        ext.lotsToWireSz(1, 9);
        assertEq(ext.lotsToWireSz(184467440737, 0), 184467440737 * 1e8);
        vm.expectRevert();
        ext.lotsToWireSz(184467440738, 0);
        vm.expectRevert();
        ext.perpPxToWire(1, 7);
        assertEq(ext.perpPxToWire(type(uint64).max / 100, 0), (type(uint64).max / 100) * 100);
        vm.expectRevert();
        ext.perpPxToWire(type(uint64).max / 100 + 1, 0);
        assertEq(ext.spotPxToWire(type(uint64).max, 0), type(uint64).max);
        // int8 extremes
        vm.expectRevert();
        ext.evmToCore(1, type(int8).min);
        vm.expectRevert();
        ext.coreToEvm(1, type(int8).min);
        vm.expectRevert();
        ext.evmToCore(1, -3);
        vm.expectRevert();
        ext.evmToCore(1, 19);
        (uint64 c, uint256 dust) = ext.evmToCore(uint256(type(uint64).max) * 1e18 + 1e18 - 1, 18);
        assertEq(c, type(uint64).max);
        assertEq(dust, 1e18 - 1);
        vm.expectRevert();
        ext.evmToCore(uint256(type(uint64).max) * 1e18 + 1e18, 18);
        (c,) = ext.evmToCore(type(uint64).max / 100, -2);
        assertEq(c, (type(uint64).max / 100) * 100);
        vm.expectRevert();
        ext.evmToCore(type(uint64).max / 100 + 1, -2);
        vm.expectRevert();
        ext.evmToCore(type(uint256).max, -2);
        (uint256 e, uint64 cd) = ext.coreToEvm(199, -2);
        assertEq(e, 1);
        assertEq(cd, 99);
    }

    function testFuzz_weiRoundTrip(uint256 evm, int8 extra) public view {
        extra = int8(bound(extra, -2, 18));
        try ext.evmToCore(evm, extra) returns (uint64 core, uint256 dust) {
            (uint256 back, uint64 cdust) = ext.coreToEvm(core, extra);
            assertEq(cdust, 0);
            assertEq(back + dust, evm);
        } catch {}
    }

    /// Asset-id space: partition and the helpers' edge cases.
    function testFuzz_assetIdPartition(uint32 id) public view {
        bool isPerp;
        try ext.perpIndexOfAssetId(id) returns (uint32 idx) {
            isPerp = true;
            assertEq(ext.assetIdOfPerpIndex(idx), id);
        } catch {}
        bool isSpot = id >= 10_000 && id < 100_000;
        bool isOutcome = id >= 100_000_000;
        uint256 classes = (isPerp ? 1 : 0) + (isSpot ? 1 : 0) + (isOutcome ? 1 : 0);
        // everything except the gap 100000..109999 is in exactly one class
        if (id >= 100_000 && id < 110_000) assertEq(classes, 0);
        else assertEq(classes, 1);
    }

    /// The default dex has no builder perps: dex 0 is rejected, so no id in the unused range
    /// 100000 to 109999 is produced.
    function testFuzz_builderPerpAssetId_dexZeroReverts(uint32 n) public {
        vm.expectRevert(abi.encodeWithSelector(A.IndexOutOfRange.selector, uint256(0)));
        ext.builderPerpAssetId(0, n);
    }

    /// HYPE: the one-argument form does not apply the exception; the two-argument forms do.
    function test_systemAddress_hype() public {
        assertTrue(A.tokenSystemAddress(150) != A.HYPE_SYSTEM_ADDRESS);
        vm.expectRevert();
        ext.tokenIndexOfSystemAddress(A.HYPE_SYSTEM_ADDRESS);
        assertEq(A.tokenSystemAddress(200), 0x20000000000000000000000000000000000000C8); // doc example
        assertEq(ext.tokenIndexOfSystemAddress(A.tokenSystemAddress(type(uint64).max)), type(uint64).max);

        assertEq(A.tokenSystemAddress(A.HYPE_TOKEN_MAINNET, A.HYPE_TOKEN_MAINNET), A.HYPE_SYSTEM_ADDRESS);
        assertEq(A.tokenSystemAddress(A.HYPE_TOKEN_TESTNET, A.HYPE_TOKEN_TESTNET), A.HYPE_SYSTEM_ADDRESS);
        assertEq(A.tokenSystemAddress(200, A.HYPE_TOKEN_MAINNET), A.tokenSystemAddress(200));
        assertEq(ext.tokenIndexOfSystemAddress2(A.HYPE_SYSTEM_ADDRESS, 150), 150);
        assertEq(ext.tokenIndexOfSystemAddress2(A.tokenSystemAddress(200), 150), 200);
        vm.expectRevert();
        ext.tokenIndexOfSystemAddress2(A.tokenSystemAddress(150), 150);
    }

    function testFuzz_systemAddress_roundTripWithHype(uint64 token, uint64 hype) public view {
        assertEq(ext.tokenIndexOfSystemAddress2(A.tokenSystemAddress(token, hype), hype), token);
    }

    /// ceilWirePx: the result is valid by the reference, not below the input, equal to the input
    /// when the input is valid, and above it by less than one increment.
    function testFuzz_ceil_validByReference(uint64 p, uint8 d, bool isSpot, uint8 shape) public view {
        d = uint8(bound(d, 0, isSpot ? 8 : 6));
        p = uint64(bound(p, 1, type(uint64).max / 2));
        if (shape % 2 == 0) p = uint64(bound(p, 1, 10 ** (shape % 19)));
        uint64 c = ext.ceilPx(p, d, isSpot);
        assertGe(c, p);
        assertTrue(_refValid(c, d, isSpot), "ceil not valid");
        if (_refValid(p, d, isSpot)) assertEq(c, p);
        assertLt(uint256(c) - p, U.wirePxIncrement(p, d, isSpot));
    }

    function test_ceil_isLeastValidAbove_smallExhaustive() public view {
        uint64[4] memory starts = [uint64(1), 9_999_900, 99_999_000, 999_990_000];
        for (uint256 s = 0; s < starts.length; s++) {
            uint64 lo = starts[s] > 3000 ? starts[s] - 3000 : 1;
            uint64 nextValid = 0;
            for (uint64 p = starts[s] + 3000; p >= lo; p--) {
                if (_refValid(p, 0, false)) nextValid = p;
                if (nextValid != 0) {
                    assertEq(ext.ceilPx(p, 0, false), nextValid, "not the least valid price >= p");
                }
            }
        }
    }

    function test_ceil_zeroAndOverflowRevert() public {
        vm.expectRevert(U.ZeroPrice.selector);
        ext.ceilPx(0, 0, false);
        vm.expectRevert();
        ext.ceilPx(type(uint64).max, 0, false);
    }

    function test_idBoundaries() public {
        assertEq(ext.spotAssetId(89_999), 99_999);
        vm.expectRevert();
        ext.spotAssetId(90_000);
        assertEq(ext.builderPerpAssetId(1, 0), 110_000); // doc example
        assertEq(ext.builderPerpAssetId(9989, 9999), 99_999_999);
        vm.expectRevert();
        ext.builderPerpAssetId(9990, 0);
        vm.expectRevert();
        ext.builderPerpAssetId(1, 10_000);
        assertEq(ext.outcomeAssetId(1, 0), 100_000_010); // doc example
        assertEq(ext.outcomeAssetId(419_496_729, 1), 100_000_000 + 4_194_967_291);
        vm.expectRevert();
        ext.outcomeAssetId(419_496_730, 0);
    }

    // ---------------------------------------------------------------------
    // ExampleCoreTrader / README snippet on a builder-deployed perp.
    // ---------------------------------------------------------------------

    function _mockReads(uint32 readIndex, uint64 rawPx, uint8 szDecimals) internal {
        vm.mockCall(R.CORE_USER_EXISTS, bytes(""), abi.encode(true));
        R.PerpAssetInfo memory info = R.PerpAssetInfo("X", 1, szDecimals, 10, false);
        vm.mockCall(R.PERP_ASSET_INFO, abi.encode(readIndex), abi.encode(info));
        vm.mockCall(R.ORACLE_PX, abi.encode(readIndex), abi.encode(rawPx));
    }

    /// Builder market: dex 1, market 0. Asset id 110000 (orders), perp index 10000 (reads).
    function test_exampleTrader_builderPerp_readsIndexOrdersAssetId() public {
        RecordingCoreWriter cw = new RecordingCoreWriter();
        vm.etch(0x3333333333333333333333333333333333333333, address(cw).code);
        ExampleCoreTrader t = new ExampleCoreTrader();
        uint32 assetId = A.builderPerpAssetId(1, 0); // 110000
        _mockReads(A.builderPerpIndex(1, 0), 25_000_000, 2); // 2500.0000 at szDecimals 2
        uint64 px = t.buyAtOracle(assetId, 1, 50);
        bytes memory sent = RecordingCoreWriter(0x3333333333333333333333333333333333333333).last();
        (uint32 asset, bool isBuy, uint64 limitPx, uint64 sz,,,) = C.decodeLimitOrder(sent);
        assertEq(asset, assetId);
        assertTrue(isBuy);
        assertEq(limitPx, px);
        assertEq(px, 2512.5e8); // 2500 * 1.005, five significant figures
        assertEq(sz, 1e6); // one lot of 10^-2
    }

    /// The perp index of a builder market is the asset id of a spot market; the example rejects it.
    function test_exampleTrader_rejectsPerpIndexOfBuilderMarket() public {
        ExampleCoreTrader t = new ExampleCoreTrader();
        vm.mockCall(R.CORE_USER_EXISTS, bytes(""), abi.encode(true));
        vm.expectRevert(abi.encodeWithSelector(A.NotAPerpAssetId.selector, uint32(10_000)));
        t.buyAtOracle(10_000, 1, 50);
    }
}
