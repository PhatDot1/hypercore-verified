// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreUnits as U} from "../../src/CoreUnits.sol";

contract UnitsCaller {
    function lotsToWireSz(uint64 lots, uint8 d) external pure returns (uint64) {
        return U.lotsToWireSz(lots, d);
    }

    function wireSzToLotsExact(uint64 w, uint8 d) external pure returns (uint64) {
        return U.wireSzToLotsExact(w, d);
    }

    function perpPxToWire(uint64 px, uint8 d) external pure returns (uint64) {
        return U.perpPxToWire(px, d);
    }

    function spotPxToWire(uint64 px, uint8 d) external pure returns (uint64) {
        return U.spotPxToWire(px, d);
    }

    function evmToCoreWei(uint256 a, int8 e) external pure returns (uint64, uint256) {
        return U.evmToCoreWei(a, e);
    }

    function coreToEvmWei(uint64 a, int8 e) external pure returns (uint256, uint64) {
        return U.coreToEvmWei(a, e);
    }

    function pow10(uint256 n) external pure returns (uint256) {
        return U.pow10(n);
    }

    function isValidWirePx(uint64 px, uint8 d, bool isSpot) external pure returns (bool) {
        return U.isValidWirePx(px, d, isSpot);
    }
}

/// @notice Examples taken from the documentation, plus edge cases and fuzz tests.
contract CoreUnitsTest is Test {
    UnitsCaller internal caller = new UnitsCaller();

    // -- sizes ------------------------------------------------------------

    function test_sizes_examples() public pure {
        // szDecimals = 3: 1.001 is 1001 lots and 1.001 * 10^8 on the wire.
        assertEq(U.lotsToWireSz(1001, 3), 100_100_000);
        assertEq(U.wireSzToLotsExact(100_100_000, 3), 1001);
        // 1.0001 is not a multiple of the lot size.
        assertFalse(U.isValidWireSz(100_010_000, 3));
        assertEq(U.wireSzToLotsDown(100_010_000, 3), 1000);
        assertEq(U.floorWireSz(100_010_000, 3), 100_000_000);
        // szDecimals = 8: one lot is one wire unit. szDecimals = 0: one lot is 10^8 wire units.
        assertEq(U.lotsToWireSz(5, 8), 5);
        assertEq(U.lotsToWireSz(5, 0), 5e8);
    }

    function test_sizes_reverts() public {
        vm.expectRevert(abi.encodeWithSelector(U.SzDecimalsTooLarge.selector, 9, 8));
        caller.lotsToWireSz(1, 9);
        vm.expectRevert(
            abi.encodeWithSelector(U.ResultExceedsUint64.selector, uint256(type(uint64).max) * 10)
        );
        caller.lotsToWireSz(type(uint64).max, 7);
        vm.expectRevert(abi.encodeWithSelector(U.InexactConversion.selector, 100_010_000, 100_000));
        caller.wireSzToLotsExact(100_010_000, 3);
    }

    // -- prices -----------------------------------------------------------

    function test_perpPx_mainnetSample() public pure {
        // Mark price of perp 0 recorded from mainnet: 0x7306e = 471150 with szDecimals = 5.
        // The documented divisor is 10^(6 - 5) = 10, so the price is 47115.0 and the wire value
        // is 47115.0 * 10^8.
        assertEq(U.perpPxToWire(471_150, 5), 4_711_500_000_000);
        assertEq(U.wireToPerpPxDown(4_711_500_000_000, 5), 471_150);
        assertEq(U.wireToPerpPxUp(4_711_500_000_001, 5), 471_151);
        assertEq(U.wireToPerpPxDown(4_711_500_000_001, 5), 471_150);
    }

    function test_spotPx_examples() public pure {
        // szDecimals = 2: raw spot price is scaled by 10^6, so 1.5 is 1_500_000 raw.
        assertEq(U.spotPxToWire(1_500_000, 2), 150_000_000);
        assertEq(U.wireToSpotPxDown(150_000_099, 2), 1_500_000);
        assertEq(U.wireToSpotPxUp(150_000_001, 2), 1_500_001);
        // szDecimals = 0: raw is already 8 decimals.
        assertEq(U.spotPxToWire(123, 0), 123);
    }

    function test_px_reverts() public {
        vm.expectRevert(abi.encodeWithSelector(U.SzDecimalsTooLarge.selector, 7, 6));
        caller.perpPxToWire(1, 7);
        vm.expectRevert(abi.encodeWithSelector(U.SzDecimalsTooLarge.selector, 9, 8));
        caller.spotPxToWire(1, 9);
        vm.expectRevert(
            abi.encodeWithSelector(U.ResultExceedsUint64.selector, uint256(type(uint64).max) * 100)
        );
        caller.perpPxToWire(type(uint64).max, 0);
    }

    // -- tick rules: the examples of the "Tick and lot size" page ---------

    function test_tick_perpExamples() public pure {
        // 1234.5 is valid, 1234.56 is not (too many significant figures).
        assertTrue(U.isValidWirePx(123_450_000_000, 0, false));
        assertFalse(U.isValidWirePx(123_456_000_000, 0, false));
        // 0.001234 is valid, 0.0012345 is not (more than 6 decimal places).
        assertTrue(U.isValidWirePx(123_400, 0, false));
        assertFalse(U.isValidWirePx(123_450, 0, false));
        // szDecimals = 1: 0.01234 is valid, 0.012345 is not (more than 6 - 1 decimal places).
        assertTrue(U.isValidWirePx(1_234_000, 1, false));
        assertFalse(U.isValidWirePx(1_234_500, 1, false));
        // Integer prices are always allowed: 123456 is valid although 12345.6 is not.
        assertTrue(U.isValidWirePx(12_345_600_000_000, 0, false));
        assertFalse(U.isValidWirePx(1_234_560_000_000, 0, false));
    }

    function test_tick_spotExamples() public pure {
        // 0.0001234 (7 decimal places) is valid for szDecimals 0 or 1.
        assertTrue(U.isValidWirePx(12_340, 0, true));
        assertTrue(U.isValidWirePx(12_340, 1, true));
        // For larger szDecimals fewer than 7 decimal places are allowed (8 - szDecimals).
        assertFalse(U.isValidWirePx(12_340, 2, true));
        assertFalse(U.isValidWirePx(12_340, 3, true));
    }

    function test_tick_zeroIsNotValid() public pure {
        assertFalse(U.isValidWirePx(0, 0, false));
        assertFalse(U.isValidWirePx(0, 0, true));
    }

    function test_floorWirePx_examples() public pure {
        // 1234.56 -> 1234.5 (five significant figures).
        assertEq(U.floorWirePx(123_456_000_000, 0, false), 123_450_000_000);
        // 0.0012345 -> 0.001234 (six decimal places for a perp with szDecimals 0).
        assertEq(U.floorWirePx(123_450, 0, false), 123_400);
        // 123456.7 -> 123456 (integer prices are allowed beyond five figures).
        assertEq(U.floorWirePx(12_345_670_000_000, 0, false), 12_345_600_000_000);
        // Below the smallest increment the result is zero.
        assertEq(U.floorWirePx(99, 0, false), 0);
        // Already valid prices are unchanged.
        assertEq(U.floorWirePx(123_450_000_000, 0, false), 123_450_000_000);
    }

    // -- EVM <-> Core wei -------------------------------------------------

    function test_wei_documentedExample() public pure {
        // "Core PURR has 5 weiDecimals but EVM PURR has 18, so this would be 13."
        (uint64 coreWei, uint256 dust) = U.evmToCoreWei(1e18, 13);
        assertEq(coreWei, 1e5);
        assertEq(dust, 0);
        (uint256 evmAmount, uint64 coreDust) = U.coreToEvmWei(1e5, 13);
        assertEq(evmAmount, 1e18);
        assertEq(coreDust, 0);
        // A non-round EVM amount: the part below one HyperCore wei is reported as dust.
        (coreWei, dust) = U.evmToCoreWei(1e18 + 12_345, 13);
        assertEq(coreWei, 1e5);
        assertEq(dust, 12_345);
    }

    function test_wei_negativeExtraDecimals() public pure {
        // Token 0 on mainnet reports weiDecimals 8 and evmExtraWeiDecimals -2 (a 6-decimal EVM
        // token): one EVM unit is 100 HyperCore wei.
        (uint64 coreWei, uint256 dust) = U.evmToCoreWei(1e6, -2);
        assertEq(coreWei, 1e8);
        assertEq(dust, 0);
        (uint256 evmAmount, uint64 coreDust) = U.coreToEvmWei(1e8 + 99, -2);
        assertEq(evmAmount, 1e6);
        assertEq(coreDust, 99);
    }

    function test_wei_reverts() public {
        vm.expectRevert(abi.encodeWithSelector(U.EvmExtraWeiDecimalsOutOfRange.selector, int8(19)));
        caller.evmToCoreWei(1, 19);
        vm.expectRevert(abi.encodeWithSelector(U.EvmExtraWeiDecimalsOutOfRange.selector, int8(-3)));
        caller.coreToEvmWei(1, -3);
        vm.expectRevert(abi.encodeWithSelector(U.ResultExceedsUint64.selector, uint256(type(uint64).max) + 1));
        caller.evmToCoreWei(uint256(type(uint64).max) + 1, 0);
        vm.expectRevert(abi.encodeWithSelector(U.ResultExceedsUint64.selector, type(uint256).max));
        caller.evmToCoreWei(type(uint256).max, -1);
    }

    function test_pow10() public {
        for (uint256 n = 0; n <= 31; n++) {
            assertEq(U.pow10(n), 10 ** n);
        }
        vm.expectRevert(abi.encodeWithSelector(U.ExponentTooLarge.selector, 32));
        caller.pow10(32);
    }

    function test_notional_examples() public pure {
        // 0.5 BTC (szDecimals 5 -> 50000 lots) at 47115.0 (raw 471150): 23557.5 quote units.
        assertEq(U.perpNotional(50_000, 471_150), 23_557_500_000); // 10^-6 units
        assertEq(U.wireNotionalDown(4_711_500_000_000, 50_000_000), 2_355_750_000_000); // 10^-8 units
    }

    // -- fuzz -------------------------------------------------------------

    /// @dev The raw-unit notional and the wire-format notional agree. The symbolic version of this
    ///      property is not discharged by the solver (see proofs/PROPERTIES.md), so it is fuzzed.
    function testFuzz_notional_consistentWithWire(uint32 lots, uint32 rawPx, uint8 szDecimals, bool isSpot)
        public
        pure
    {
        szDecimals = uint8(bound(szDecimals, 0, isSpot ? 8 : 6));
        uint64 wireSz = U.lotsToWireSz(lots, szDecimals);
        if (isSpot) {
            uint64 wirePx = U.spotPxToWire(rawPx, szDecimals);
            assertEq(U.wireNotionalDown(wirePx, wireSz), U.spotNotional(lots, rawPx));
        } else {
            uint64 wirePx = U.perpPxToWire(rawPx, szDecimals);
            assertEq(U.wireNotionalDown(wirePx, wireSz), U.perpNotional(lots, rawPx) * 100);
        }
    }

    function testFuzz_lots_roundTrip(uint64 lots, uint8 szDecimals) public pure {
        szDecimals = uint8(bound(szDecimals, 0, 8));
        uint256 exact = uint256(lots) * 10 ** (8 - szDecimals);
        vm.assume(exact <= type(uint64).max);
        uint64 wire = U.lotsToWireSz(lots, szDecimals);
        assertEq(wire, exact);
        assertEq(U.wireSzToLotsExact(wire, szDecimals), lots);
    }

    function testFuzz_perpPx_matchesFormula(uint64 rawPx, uint8 szDecimals) public pure {
        szDecimals = uint8(bound(szDecimals, 0, 6));
        uint256 exact = uint256(rawPx) * 10 ** (2 + szDecimals);
        vm.assume(exact <= type(uint64).max);
        assertEq(U.perpPxToWire(rawPx, szDecimals), exact);
    }

    function testFuzz_spotPx_matchesFormula(uint64 rawPx, uint8 szDecimals) public pure {
        szDecimals = uint8(bound(szDecimals, 0, 8));
        uint256 exact = uint256(rawPx) * 10 ** szDecimals;
        vm.assume(exact <= type(uint64).max);
        assertEq(U.spotPxToWire(rawPx, szDecimals), exact);
    }

    /// @dev Reference implementation of the documented rule using decimal digit counting.
    function _referenceValid(uint64 p, uint8 szDecimals, bool isSpot) internal pure returns (bool) {
        if (p == 0) return false;
        uint256 maxDecimals = (isSpot ? 8 : 6) - szDecimals;
        // Decimal places actually used by p (p has 8 decimals).
        uint256 trailingZeros = 0;
        uint256 q = p;
        while (q % 10 == 0) {
            q /= 10;
            trailingZeros++;
        }
        uint256 decimalsUsed = trailingZeros >= 8 ? 0 : 8 - trailingZeros;
        if (decimalsUsed > maxDecimals) return false;
        if (decimalsUsed == 0) return true; // integer price
        // q is p stripped of trailing zeros: its digit count is the number of significant figures.
        uint256 figures = 0;
        while (q != 0) {
            q /= 10;
            figures++;
        }
        return figures <= 5;
    }

    function testFuzz_isValidWirePx_matchesReference(uint64 p, uint8 szDecimals, bool isSpot) public pure {
        szDecimals = uint8(bound(szDecimals, 0, isSpot ? 8 : 6));
        assertEq(U.isValidWirePx(p, szDecimals, isSpot), _referenceValid(p, szDecimals, isSpot));
    }

    /// @dev Prices built as mantissa * 10^k hit the valid set far more often than uniform values.
    function testFuzz_isValidWirePx_structured(uint32 mantissa, uint8 exponent, uint8 szDecimals, bool isSpot)
        public
        pure
    {
        szDecimals = uint8(bound(szDecimals, 0, isSpot ? 8 : 6));
        exponent = uint8(bound(exponent, 0, 9));
        uint64 p = uint64(uint256(mantissa) * 10 ** exponent);
        assertEq(U.isValidWirePx(p, szDecimals, isSpot), _referenceValid(p, szDecimals, isSpot));
        uint64 r = U.floorWirePx(p, szDecimals, isSpot);
        assertLe(r, p);
        if (r != 0) assertTrue(_referenceValid(r, szDecimals, isSpot));
        if (_referenceValid(p, szDecimals, isSpot)) assertEq(r, p);
    }

    /// @dev floorWirePx returns the largest valid price not above the input: no valid price lies
    ///      strictly between the result and the input. Checked by stepping one increment up.
    function testFuzz_floorWirePx_isGreatestValidBelow(uint64 p, uint8 szDecimals, bool isSpot) public pure {
        szDecimals = uint8(bound(szDecimals, 0, isSpot ? 8 : 6));
        uint64 r = U.floorWirePx(p, szDecimals, isSpot);
        uint256 increment = U.wirePxIncrement(p, szDecimals, isSpot);
        assertLe(r, p);
        assertLt(uint256(p) - r, increment);
        if (r != 0) assertTrue(_referenceValid(r, szDecimals, isSpot));
        // Any candidate c with r < c <= p is not valid.
        if (p > r) {
            uint64 c = uint64(bound(uint256(keccak256(abi.encode(p, szDecimals, isSpot))), uint256(r) + 1, p));
            assertFalse(_referenceValid(c, szDecimals, isSpot));
        }
    }

    function testFuzz_evmToCore_decomposition(uint256 amount, int8 extra) public pure {
        extra = int8(bound(extra, 0, 18));
        uint256 scale = 10 ** uint256(uint8(extra));
        vm.assume(amount / scale <= type(uint64).max);
        (uint64 coreWei, uint256 dust) = U.evmToCoreWei(amount, extra);
        assertEq(coreWei, amount / scale);
        assertEq(dust, amount % scale);
        (uint256 back,) = U.coreToEvmWei(coreWei, extra);
        assertEq(back + dust, amount);
    }
}
