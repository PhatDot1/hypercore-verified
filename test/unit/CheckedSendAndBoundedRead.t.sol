// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ICoreWriter} from "../../src/interfaces/ICoreWriter.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {CoreActionSender as S} from "../../src/CoreActionSender.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";
import {MockCoreWriter} from "./CoreActionSender.t.sol";
import {FailingPrecompile} from "./CoreRead.t.sol";

/// @dev External entry points for the functions under test.
contract CheckedCaller {
    function limitOrderChecked(uint8 szDecimals, bool isSpot, uint32 asset, uint64 px, uint64 sz) external {
        S.limitOrderChecked(szDecimals, isSpot, asset, true, px, sz, false, C.Tif.Gtc, 0);
    }

    function rawReadBounded(address precompile, bytes memory input, uint256 gasLimit, uint256 maxBytes)
        external
        view
        returns (bool ok, bytes memory r, bytes32 guard)
    {
        (ok, r) = R.rawReadBounded(precompile, input, gasLimit, maxBytes);
        // An allocation after the read: it must not overlap the response.
        bytes memory next = new bytes(64);
        for (uint256 i = 0; i < 64; i++) {
            next[i] = 0xAA;
        }
        guard = keccak256(next);
    }

    function perpAssetInfoOfAsset(uint32 assetId) external view returns (R.PerpAssetInfo memory) {
        return R.perpAssetInfoOfAsset(assetId);
    }
}

/// @dev Returns `n` bytes of 0x11, where `n` is the single word of calldata.
contract SizedPrecompile {
    fallback(bytes calldata input) external returns (bytes memory out) {
        uint256 n = abi.decode(input, (uint256));
        out = new bytes(n);
        for (uint256 i = 0; i < n; i++) {
            out[i] = 0x11;
        }
    }
}

/// @notice `limitOrderChecked`, `rawReadBounded`, `perpAssetInfoOfAsset` and the exact-length rule
///         of the fixed-size decoders. Unit and fuzz tests.
contract CheckedSendAndBoundedReadTest is Test {
    address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;
    CheckedCaller internal caller;

    function setUp() public {
        vm.etch(CORE_WRITER, address(new MockCoreWriter()).code);
        caller = new CheckedCaller();
    }

    function test_limitOrderChecked_sendsValidOrder() public {
        // Perp with szDecimals 5: price 47162 (integer), size 0.00050 = 50 lots.
        vm.expectEmit(true, false, false, true, CORE_WRITER);
        emit ICoreWriter.RawAction(
            address(caller), C.encodeLimitOrder(0, true, 47_162e8, 50_000, false, C.Tif.Gtc, 0)
        );
        caller.limitOrderChecked(5, false, 0, 47_162e8, 50_000);
    }

    function test_limitOrderChecked_rejectsPriceOffTick() public {
        // Six significant figures with a fractional part.
        vm.expectRevert(abi.encodeWithSelector(S.InvalidLimitPx.selector, uint64(4_716_245_000_000)));
        caller.limitOrderChecked(5, false, 0, 4_716_245_000_000, 50_000);
        vm.expectRevert(abi.encodeWithSelector(S.InvalidLimitPx.selector, uint64(0)));
        caller.limitOrderChecked(5, false, 0, 0, 50_000);
    }

    function test_limitOrderChecked_rejectsSizeOffLot() public {
        vm.expectRevert(abi.encodeWithSelector(S.InvalidSz.selector, uint64(50_001)));
        caller.limitOrderChecked(5, false, 0, 47_162e8, 50_001);
        vm.expectRevert(abi.encodeWithSelector(S.InvalidSz.selector, uint64(0)));
        caller.limitOrderChecked(5, false, 0, 47_162e8, 0);
    }

    function test_rawReadBounded_copiesUpToTheBound() public {
        address p = address(0x0800);
        vm.etch(p, address(new SizedPrecompile()).code);
        bytes32 expectGuard = keccak256(
            abi.encodePacked(
                bytes32(uint256(0xAA) * (type(uint256).max / 0xFF)),
                bytes32(uint256(0xAA) * (type(uint256).max / 0xFF))
            )
        );
        for (uint256 n = 0; n <= 70; n++) {
            (bool ok, bytes memory r, bytes32 guard) = caller.rawReadBounded(p, abi.encode(n), 100_000, 64);
            assertEq(guard, expectGuard);
            if (n <= 64) {
                assertTrue(ok);
                assertEq(r.length, n);
                for (uint256 i = 0; i < n; i++) {
                    assertEq(uint8(r[i]), 0x11);
                }
            } else {
                assertFalse(ok);
                assertEq(r.length, 0);
            }
        }
    }

    function test_rawReadBounded_failedCall() public {
        vm.etch(R.ORACLE_PX, address(new FailingPrecompile()).code);
        uint256 gasBefore = gasleft();
        (bool ok, bytes memory r,) = caller.rawReadBounded(R.ORACLE_PX, abi.encode(uint32(0)), 30_000, 32);
        assertLt(gasBefore - gasleft(), 80_000);
        assertFalse(ok);
        (bool decoded,) = R.decodeUint64(ok, r);
        assertFalse(decoded);
    }

    function test_rawReadBounded_thenDecode() public {
        vm.mockCall(R.ORACLE_PX, abi.encode(uint32(3)), abi.encode(uint64(471_153)));
        (bool ok, bytes memory r,) = caller.rawReadBounded(R.ORACLE_PX, abi.encode(uint32(3)), 30_000, 32);
        (bool decoded, uint64 px) = R.decodeUint64(ok, r);
        assertTrue(decoded);
        assertEq(px, 471_153);
    }

    function test_perpAssetInfoOfAsset_readsWithPerpIndex() public {
        R.PerpAssetInfo memory info = R.PerpAssetInfo({
            coin: "dex:MKT", marginTableId: 1, szDecimals: 2, maxLeverage: 10, onlyIsolated: true
        });
        // Asset id 110007 is read at perp index 10007.
        vm.mockCall(R.PERP_ASSET_INFO, abi.encode(uint32(10_007)), abi.encode(info));
        R.PerpAssetInfo memory got = caller.perpAssetInfoOfAsset(110_007);
        assertEq(got.coin, "dex:MKT");
        assertEq(got.szDecimals, 2);
        assertTrue(got.onlyIsolated);
    }

    /// A fixed-size response is accepted at its exact length only.
    function testFuzz_fixedDecoders_exactLength(uint8 extra) public pure {
        uint256 pad = uint256(extra) % 64 + 1;
        bytes memory tail = new bytes(pad);
        bool ok;
        (ok,) = R.decodePosition(true, abi.encode(int64(1), uint64(2), int64(3), uint32(4), true));
        assertTrue(ok);
        (ok,) = R.decodePosition(
            true, bytes.concat(abi.encode(int64(1), uint64(2), int64(3), uint32(4), true), tail)
        );
        assertFalse(ok);
        (ok,) = R.decodeSpotBalance(true, abi.encode(uint64(1), uint64(2), uint64(3)));
        assertTrue(ok);
        (ok,) = R.decodeSpotBalance(true, bytes.concat(abi.encode(uint64(1), uint64(2), uint64(3)), tail));
        assertFalse(ok);
        (ok,) = R.decodeUserVaultEquity(true, bytes.concat(abi.encode(uint64(1), uint64(2)), tail));
        assertFalse(ok);
        (ok,) = R.decodeDelegatorSummary(
            true, bytes.concat(abi.encode(uint64(1), uint64(2), uint64(3), uint64(4)), tail)
        );
        assertFalse(ok);
        (ok,) = R.decodeBbo(true, bytes.concat(abi.encode(uint64(1), uint64(2)), tail));
        assertFalse(ok);
        (ok,) = R.decodeAccountMarginSummary(true, abi.encode(int64(1), uint64(2), uint64(3), int64(4)));
        assertTrue(ok);
        (ok,) = R.decodeAccountMarginSummary(
            true, bytes.concat(abi.encode(int64(1), uint64(2), uint64(3), int64(4)), tail)
        );
        assertFalse(ok);
        (ok,) = R.decodeBorrowLendUserState(
            true, bytes.concat(abi.encode(uint64(1), uint64(2), uint64(3), uint64(4)), tail)
        );
        assertFalse(ok);
        (ok,) = R.decodeBorrowLendReserveState(
            true,
            bytes.concat(
                abi.encode(
                    uint64(1), uint64(2), uint64(3), uint64(4), uint64(5), uint64(6), uint64(7), uint64(8)
                ),
                tail
            )
        );
        assertFalse(ok);
        (ok,) = R.decodeOutcomeStatus(true, bytes.concat(abi.encode(uint8(1), uint64(2), uint32(3)), tail));
        assertFalse(ok);
        (ok,) = R.decodeUint64(true, bytes.concat(abi.encode(uint64(1)), tail));
        assertFalse(ok);
        (ok,) = R.decodeBool(true, abi.encode(true));
        assertTrue(ok);
        (ok,) = R.decodeBool(true, bytes.concat(abi.encode(true), tail));
        assertFalse(ok);
    }
}
