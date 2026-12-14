// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {CoreUnits as U} from "../../src/CoreUnits.sol";

/// @notice Symbolic specification of the unit conversions, checked with Halmos.
/// @dev The specification side computes powers of ten with `_p10`, a literal table that is
///      independent of `CoreUnits.pow10`. "Exact" results are compared in 256-bit arithmetic,
///      where none of the products below can overflow, so an equality here excludes both
///      truncation and wrap-around in the library.
///
///      Specification products are written with `_mul`, an unchecked multiplication. Solidity's
///      checked multiplication verifies its result with a division, and a division of two
///      unknowns is far more expensive for the solver than the property under test. Every `_mul`
///      below has one factor below 2^65 and the other at most 10^18 (or both below 2^128), so
///      none of them can exceed 2^256 and the unchecked product is the exact product.
abstract contract UnitsSymBase is SymTest {
    uint256 internal constant U64_MAX = type(uint64).max;

    function _mul(uint256 a, uint256 b) internal pure returns (uint256 c) {
        unchecked {
            c = a * b;
        }
    }

    function _p10(uint256 n) internal pure returns (uint256) {
        if (n == 0) return 1;
        if (n == 1) return 10;
        if (n == 2) return 100;
        if (n == 3) return 1_000;
        if (n == 4) return 10_000;
        if (n == 5) return 100_000;
        if (n == 6) return 1_000_000;
        if (n == 7) return 10_000_000;
        if (n == 8) return 100_000_000;
        if (n == 9) return 1_000_000_000;
        if (n == 10) return 10_000_000_000;
        if (n == 11) return 100_000_000_000;
        if (n == 12) return 1_000_000_000_000;
        if (n == 13) return 10_000_000_000_000;
        if (n == 14) return 100_000_000_000_000;
        if (n == 15) return 1_000_000_000_000_000;
        if (n == 16) return 10_000_000_000_000_000;
        if (n == 17) return 100_000_000_000_000_000;
        if (n == 18) return 1_000_000_000_000_000_000;
        if (n == 19) return 10_000_000_000_000_000_000;
        if (n == 20) return 100_000_000_000_000_000_000;
        revert("spec: exponent out of table");
    }

    // External entry points, so that a revert can be observed with try/catch.
    function ext_pow10(uint256 n) external pure returns (uint256) {
        return U.pow10(n);
    }

    function ext_lotsToWireSz(uint64 lots, uint8 d) external pure returns (uint64) {
        return U.lotsToWireSz(lots, d);
    }

    function ext_perpPxToWire(uint64 px, uint8 d) external pure returns (uint64) {
        return U.perpPxToWire(px, d);
    }

    function ext_spotPxToWire(uint64 px, uint8 d) external pure returns (uint64) {
        return U.spotPxToWire(px, d);
    }

    function ext_evmToCoreWei(uint256 amount, int8 extra) external pure returns (uint64, uint256) {
        return U.evmToCoreWei(amount, extra);
    }

    function ext_coreToEvmWei(uint64 amount, int8 extra) external pure returns (uint256, uint64) {
        return U.coreToEvmWei(amount, extra);
    }

    function ext_floorWirePx(uint64 px, uint8 d, bool isSpot) external pure returns (uint64) {
        return U.floorWirePx(px, d, isSpot);
    }

    function _validDecimals(uint8 szDecimals, bool isSpot) internal pure returns (bool) {
        return szDecimals <= (isSpot ? 8 : 6);
    }
}

/// @notice The unit-conversion checks that the solver decides. All are expected to pass.
contract UnitsSymTest is UnitsSymBase {
    // -- pow10 ------------------------------------------------------------

    function check_pow10_matchesTable(uint256 n) public pure {
        if (n > 18) return;
        assert(U.pow10(n) == _p10(n));
    }

    function check_pow10_revertsAbove31(uint256 n) public view {
        if (n <= 31) return;
        try this.ext_pow10(n) {
            assert(false);
        } catch {}
    }

    // -- sizes ------------------------------------------------------------

    /// @dev lots -> wire is exact: wire = lots * 10^(8 - szDecimals), computed without wrap.
    function check_lotsToWireSz_exact(uint64 lots, uint8 szDecimals) public pure {
        uint64 wire = U.lotsToWireSz(lots, szDecimals);
        assert(szDecimals <= 8);
        assert(uint256(wire) == _mul(lots, _p10(8 - szDecimals)));
    }

    /// @dev lots -> wire reverts exactly when szDecimals > 8 or the exact result exceeds uint64.
    function check_lotsToWireSz_revertsOnlyWhenUnrepresentable(uint64 lots, uint8 szDecimals) public view {
        bool representable =
            szDecimals <= 8 && _mul(lots, _p10(8 - (szDecimals <= 8 ? szDecimals : 8))) <= U64_MAX;
        try this.ext_lotsToWireSz(lots, szDecimals) {
            assert(representable);
        } catch {
            assert(!representable);
        }
    }

    function check_lotsToWireSz_roundTrip(uint64 lots, uint8 szDecimals) public pure {
        uint64 wire = U.lotsToWireSz(lots, szDecimals);
        assert(U.isValidWireSz(wire, szDecimals));
        assert(U.wireSzToLotsExact(wire, szDecimals) == lots);
        assert(U.wireSzToLotsDown(wire, szDecimals) == lots);
        assert(U.floorWireSz(wire, szDecimals) == wire);
    }

    /// @dev wire -> lots rounds down and loses less than one lot.
    function check_wireSzToLotsDown_isFloor(uint64 wireSz, uint8 szDecimals) public pure {
        uint64 lots = U.wireSzToLotsDown(wireSz, szDecimals);
        uint256 unit = _p10(8 - szDecimals);
        assert(_mul(lots, unit) <= wireSz);
        assert(uint256(wireSz) < _mul(uint256(lots) + 1, unit));
    }

    function check_wireSzToLotsExact_onlyAcceptsMultiples(uint64 wireSz, uint8 szDecimals) public pure {
        uint64 lots = U.wireSzToLotsExact(wireSz, szDecimals);
        assert(_mul(lots, _p10(8 - szDecimals)) == wireSz);
    }

    function check_floorWireSz_properties(uint64 wireSz, uint8 szDecimals) public pure {
        uint64 r = U.floorWireSz(wireSz, szDecimals);
        uint256 unit = _p10(8 - szDecimals);
        assert(r <= wireSz);
        assert(uint256(wireSz) - r < unit);
        assert(r % unit == 0);
        assert(U.isValidWireSz(r, szDecimals));
        assert(U.floorWireSz(r, szDecimals) == r);
    }

    // -- prices: raw <-> wire ---------------------------------------------

    /// @dev Documented relation. human = raw / 10^(6 - szDecimals) and wire = human * 10^8, so
    ///      wire * 10^(6 - szDecimals) = raw * 10^8.
    function check_perpPxToWire_exact(uint64 rawPx, uint8 szDecimals) public pure {
        uint64 wire = U.perpPxToWire(rawPx, szDecimals);
        assert(szDecimals <= 6);
        assert(_mul(wire, _p10(6 - szDecimals)) == _mul(rawPx, 1e8));
    }

    function check_perpPxToWire_revertsOnlyWhenUnrepresentable(uint64 rawPx, uint8 szDecimals) public view {
        bool representable =
            szDecimals <= 6 && _mul(rawPx, _p10(2 + (szDecimals <= 6 ? szDecimals : 0))) <= U64_MAX;
        try this.ext_perpPxToWire(rawPx, szDecimals) {
            assert(representable);
        } catch {
            assert(!representable);
        }
    }

    function check_perpPx_roundTrip(uint64 rawPx, uint8 szDecimals) public pure {
        uint64 wire = U.perpPxToWire(rawPx, szDecimals);
        assert(U.wireToPerpPxDown(wire, szDecimals) == rawPx);
        assert(U.wireToPerpPxUp(wire, szDecimals) == rawPx);
    }

    function check_wireToPerpPx_rounding(uint64 wirePx, uint8 szDecimals) public pure {
        uint256 down = U.wireToPerpPxDown(wirePx, szDecimals);
        uint256 up = U.wireToPerpPxUp(wirePx, szDecimals);
        uint256 unit = _p10(2 + szDecimals);
        assert(_mul(down, unit) <= wirePx);
        assert(wirePx < _mul(down + 1, unit));
        assert(_mul(up, unit) >= wirePx);
        assert(up == down || (up == down + 1 && _mul(down, unit) != wirePx));
    }

    /// @dev Documented relation for spot: human = raw / 10^(8 - szDecimals), wire = human * 10^8.
    function check_spotPxToWire_exact(uint64 rawPx, uint8 szDecimals) public pure {
        uint64 wire = U.spotPxToWire(rawPx, szDecimals);
        assert(szDecimals <= 8);
        assert(_mul(wire, _p10(8 - szDecimals)) == _mul(rawPx, 1e8));
    }

    function check_spotPxToWire_revertsOnlyWhenUnrepresentable(uint64 rawPx, uint8 szDecimals) public view {
        bool representable = szDecimals <= 8 && _mul(rawPx, _p10(szDecimals <= 8 ? szDecimals : 0)) <= U64_MAX;
        try this.ext_spotPxToWire(rawPx, szDecimals) {
            assert(representable);
        } catch {
            assert(!representable);
        }
    }

    function check_spotPx_roundTrip(uint64 rawPx, uint8 szDecimals) public pure {
        uint64 wire = U.spotPxToWire(rawPx, szDecimals);
        assert(U.wireToSpotPxDown(wire, szDecimals) == rawPx);
        assert(U.wireToSpotPxUp(wire, szDecimals) == rawPx);
    }

    function check_wireToSpotPx_rounding(uint64 wirePx, uint8 szDecimals) public pure {
        uint256 down = U.wireToSpotPxDown(wirePx, szDecimals);
        uint256 up = U.wireToSpotPxUp(wirePx, szDecimals);
        uint256 unit = _p10(szDecimals);
        assert(_mul(down, unit) <= wirePx);
        assert(wirePx < _mul(down + 1, unit));
        assert(_mul(up, unit) >= wirePx);
        assert(up == down || (up == down + 1 && _mul(down, unit) != wirePx));
    }

    // -- price tick rules -------------------------------------------------

    /// @dev floorWirePx rounds down, by less than one increment, and returns zero only when the
    ///      input is below the increment.
    function check_floorWirePx_roundsDownWithinIncrement(uint64 wirePx, uint8 szDecimals, bool isSpot)
        public
        pure
    {
        if (!_validDecimals(szDecimals, isSpot)) return;
        uint64 r = U.floorWirePx(wirePx, szDecimals, isSpot);
        uint256 increment = U.wirePxIncrement(wirePx, szDecimals, isSpot);
        assert(r <= wirePx);
        assert(uint256(wirePx) - r < increment);
        assert(r != 0 || wirePx < increment);
    }

    /// @dev The documented rule, stated per magnitude. A price with 5 + k digits, that is
    ///      10^(4 + k) <= p < 10^(5 + k), has at most 5 significant figures exactly when it is a
    ///      multiple of 10^k (for k = 0 the range is 0 < p < 10^5 and every price qualifies).
    ///      Every non-zero uint64 falls in exactly one of the ranges k = 0 .. 15. For each k the
    ///      library's validity test equals: p is a multiple of the decimal-place unit, and p is an
    ///      integer price or a multiple of 10^k.
    function check_isValidWirePx_matchesRulePerMagnitude(
        uint64 wirePx,
        uint8 szDecimals,
        bool isSpot,
        uint8 k
    ) public pure {
        if (!_validDecimals(szDecimals, isSpot)) return;
        if (k > 15) return;
        uint256 lo = k == 0 ? 1 : _p10(4 + uint256(k));
        uint256 hi = _p10(5 + uint256(k));
        if (wirePx < lo || wirePx >= hi) return;
        uint256 decimalUnit = _p10(8 - ((isSpot ? 8 : 6) - uint256(szDecimals)));
        bool expected = wirePx % decimalUnit == 0 && (wirePx % 1e8 == 0 || wirePx % _p10(k) == 0);
        assert(U.isValidWirePx(wirePx, szDecimals, isSpot) == expected);
    }

    /// @dev Zero is never a valid price.
    function check_isValidWirePx_rejectsZero(uint8 szDecimals, bool isSpot) public pure {
        if (!_validDecimals(szDecimals, isSpot)) return;
        assert(!U.isValidWirePx(0, szDecimals, isSpot));
    }

    /// @dev A price that passes the library's validity test is left unchanged by floorWirePx.
    ///      That the result of floorWirePx is itself valid is not decided by the
    ///      solver (see `UnitsOpenSymTest`), so idempotence is fuzzed, not proven.
    function check_floorWirePx_fixesPricesThatPassIsValid(uint64 wirePx, uint8 szDecimals, bool isSpot)
        public
        pure
    {
        if (!_validDecimals(szDecimals, isSpot)) return;
        if (!U.isValidWirePx(wirePx, szDecimals, isSpot)) return;
        assert(U.floorWirePx(wirePx, szDecimals, isSpot) == wirePx);
    }

    function check_floorWirePx_neverRevertsForValidDecimals(uint64 wirePx, uint8 szDecimals, bool isSpot)
        public
        view
    {
        if (!_validDecimals(szDecimals, isSpot)) return;
        try this.ext_floorWirePx(wirePx, szDecimals, isSpot) {}
        catch {
            assert(false);
        }
    }

    // -- EVM <-> Core wei -------------------------------------------------

    /// @dev EVM -> Core with a finer EVM token: floor division, and amount = core * scale + dust
    ///      with dust < scale, i.e. the burned dust is less than one HyperCore wei.
    function check_evmToCoreWei_decomposition(uint256 evmAmount, int8 extra) public pure {
        if (extra < 0 || extra > 18) return;
        (uint64 coreWei, uint256 dust) = U.evmToCoreWei(evmAmount, extra);
        uint256 scale = _p10(uint256(uint8(extra)));
        assert(dust < scale);
        assert(_mul(coreWei, scale) + dust == evmAmount);
    }

    /// @dev EVM -> Core with a coarser EVM token (negative extra decimals): exact multiplication.
    function check_evmToCoreWei_negativeExtra_exact(uint256 evmAmount, int8 extra) public pure {
        if (extra != -1 && extra != -2) return;
        (uint64 coreWei, uint256 dust) = U.evmToCoreWei(evmAmount, extra);
        assert(dust == 0);
        assert(evmAmount <= U64_MAX);
        assert(uint256(coreWei) == _mul(evmAmount, extra == -1 ? 10 : 100));
    }

    /// @dev Reverts exactly when extra is out of range or the HyperCore amount exceeds uint64.
    function check_evmToCoreWei_revertsOnlyWhenUnrepresentable(uint256 evmAmount, int8 extra) public view {
        bool representable;
        if (extra >= 0 && extra <= 18) {
            representable = evmAmount / _p10(uint256(uint8(extra))) <= U64_MAX;
        } else if (extra == -1 || extra == -2) {
            representable = evmAmount <= U64_MAX / (extra == -1 ? 10 : 100);
        }
        try this.ext_evmToCoreWei(evmAmount, extra) {
            assert(representable);
        } catch {
            assert(!representable);
        }
    }

    /// @dev Core -> EVM is exact for non-negative extra decimals and can never overflow.
    function check_coreToEvmWei_exact(uint64 coreWei, int8 extra) public view {
        if (extra < 0 || extra > 18) return;
        try this.ext_coreToEvmWei(coreWei, extra) returns (uint256 evmAmount, uint64 dust) {
            assert(dust == 0);
            assert(evmAmount == _mul(coreWei, _p10(uint256(uint8(extra)))));
        } catch {
            assert(false);
        }
    }

    function check_coreToEvmWei_negativeExtra_decomposition(uint64 coreWei, int8 extra) public pure {
        if (extra != -1 && extra != -2) return;
        (uint256 evmAmount, uint64 dust) = U.coreToEvmWei(coreWei, extra);
        uint256 scale = extra == -1 ? 10 : 100;
        assert(dust < scale);
        assert(_mul(evmAmount, scale) + dust == coreWei);
    }

    /// @dev Core -> EVM -> Core returns the original amount with no dust (extra >= 0).
    function check_coreEvmCore_roundTrip(uint64 coreWei, int8 extra) public pure {
        if (extra < 0 || extra > 18) return;
        (uint256 evmAmount,) = U.coreToEvmWei(coreWei, extra);
        (uint64 back, uint256 dust) = U.evmToCoreWei(evmAmount, extra);
        assert(back == coreWei);
        assert(dust == 0);
    }

    /// @dev EVM -> Core -> EVM never creates value: the result is the input minus the dust.
    function check_evmCoreEvm_neverIncreases(uint256 evmAmount, int8 extra) public pure {
        if (extra < 0 || extra > 18) return;
        (uint64 coreWei, uint256 dust) = U.evmToCoreWei(evmAmount, extra);
        (uint256 back,) = U.coreToEvmWei(coreWei, extra);
        assert(back <= evmAmount);
        assert(evmAmount - back == dust);
    }

    function check_weiConversions_rejectOutOfRangeExtra(uint64 amount, int8 extra) public view {
        if (extra >= -2 && extra <= 18) return;
        try this.ext_evmToCoreWei(amount, extra) {
            assert(false);
        } catch {}
        try this.ext_coreToEvmWei(amount, extra) {
            assert(false);
        } catch {}
    }
}

/// @notice Checks that were run and that the solver does not decide within the timeout.
/// @dev They are kept so that the attempt can be reproduced. They are not proven. The same
///      properties are fuzzed in `test/unit/CoreUnits.t.sol`.
///
///      Three tick-rule checks compare the library with the documented rule written with an
///      existential search ("p = m * 10^k for some k with m < 10^5"). `UnitsSymTest` proves that
///      `isValidWirePx` equals the same rule stated per magnitude, which needs no search. Two
///      further checks state that the result of `floorWirePx` is a valid price.
///
///      The two notional checks involve a product of two unknowns.
contract UnitsOpenSymTest is UnitsSymBase {
    /// @dev Independent statement of the documented rule. A price p (wire units, 8 decimals):
    ///        - has at most `maxDecimals - szDecimals` decimal places
    ///          iff p is a multiple of 10^(8 - (maxDecimals - szDecimals));
    ///        - is an integer iff p is a multiple of 10^8;
    ///        - has at most 5 significant figures iff p = m * 10^k for some k and m < 10^5
    ///          (k ranges over 0..15, which covers every uint64).
    ///      The search over k is written without branches so that it adds no execution paths.
    function _specValid(uint64 p, uint8 szDecimals, bool isSpot) internal pure returns (bool valid) {
        uint256 maxDecimals = isSpot ? 8 : 6;
        uint256 decimalUnit = _p10(8 - (maxDecimals - szDecimals));
        // Only additions, comparisons and division by constants are used (no bitwise operations
        // and no products of unknowns), which keeps the solver queries in linear arithmetic.
        //   mod(p, unit) * 2^20 + div(p, unit) < 10^5  iff  mod(p, unit) == 0 and div(p, unit) < 10^5
        assembly {
            let fiveFigures := 0
            let unit := 1
            for { let k := 0 } lt(k, 16) { k := add(k, 1) } {
                fiveFigures := add(fiveFigures, lt(add(mul(mod(p, unit), 0x100000), div(p, unit)), 100000))
                unit := mul(unit, 10)
            }
            let figuresOk := gt(add(fiveFigures, iszero(mod(p, 100000000))), 0)
            valid := eq(add(add(gt(p, 0), iszero(mod(p, decimalUnit))), figuresOk), 3)
        }
    }

    /// @dev The library's validity test is exactly the documented rule.
    function check_isValidWirePx_matchesDocumentedRule(uint64 wirePx, uint8 szDecimals, bool isSpot)
        public
        pure
    {
        if (!_validDecimals(szDecimals, isSpot)) return;
        assert(U.isValidWirePx(wirePx, szDecimals, isSpot) == _specValid(wirePx, szDecimals, isSpot));
    }

    /// @dev The result of floorWirePx is zero or satisfies the documented rule.
    function check_floorWirePx_resultIsValid(uint64 wirePx, uint8 szDecimals, bool isSpot) public pure {
        if (!_validDecimals(szDecimals, isSpot)) return;
        uint64 r = U.floorWirePx(wirePx, szDecimals, isSpot);
        assert(r == 0 || _specValid(r, szDecimals, isSpot));
    }

    /// @dev A price that satisfies the documented rule is left unchanged. With the two checks
    ///      above this also gives idempotence: floor(floor(p)) == floor(p).
    function check_floorWirePx_fixesValidPrices(uint64 wirePx, uint8 szDecimals, bool isSpot) public pure {
        if (!_validDecimals(szDecimals, isSpot)) return;
        if (!_specValid(wirePx, szDecimals, isSpot)) return;
        assert(U.floorWirePx(wirePx, szDecimals, isSpot) == wirePx);
    }

    /// @dev lots * rawPx is in 10^-6 quote units for perps: converting both factors to wire
    ///      format and using the wire notional (10^-8 quote units) gives exactly 100 times it.
    function check_perpNotional_consistentWithWire(uint64 lots, uint64 rawPx, uint8 szDecimals) public pure {
        uint64 wireSz = U.lotsToWireSz(lots, szDecimals);
        uint64 wirePx = U.perpPxToWire(rawPx, szDecimals);
        assert(U.wireNotionalDown(wirePx, wireSz) == _mul(U.perpNotional(lots, rawPx), 100));
    }

    /// @dev lots * rawPx is in 10^-8 quote units for spot, the same unit as the wire notional.
    function check_spotNotional_consistentWithWire(uint64 lots, uint64 rawPx, uint8 szDecimals) public pure {
        uint64 wireSz = U.lotsToWireSz(lots, szDecimals);
        uint64 wirePx = U.spotPxToWire(rawPx, szDecimals);
        assert(U.wireNotionalDown(wirePx, wireSz) == U.spotNotional(lots, rawPx));
    }

    /// @dev The result of floorWirePx is zero or passes the library's own validity test.
    function check_floorWirePx_resultPassesIsValid(uint64 wirePx, uint8 szDecimals, bool isSpot) public pure {
        if (!_validDecimals(szDecimals, isSpot)) return;
        uint64 r = U.floorWirePx(wirePx, szDecimals, isSpot);
        assert(r == 0 || U.isValidWirePx(r, szDecimals, isSpot));
    }

    /// @dev The result of floorWirePx satisfies the documented rule. For an input with 5 + k
    ///      digits the result r is zero, or it is a multiple of the decimal-place unit and either
    ///      an integer price or a multiple of 10^k. Since r <= p < 10^(5 + k), a multiple of 10^k
    ///      has at most 5 significant figures.
    function check_floorWirePx_resultSatisfiesRulePerMagnitude(
        uint64 wirePx,
        uint8 szDecimals,
        bool isSpot,
        uint8 k
    ) public pure {
        if (!_validDecimals(szDecimals, isSpot)) return;
        if (k > 15) return;
        uint256 lo = k == 0 ? 1 : _p10(4 + uint256(k));
        uint256 hi = _p10(5 + uint256(k));
        if (wirePx < lo || wirePx >= hi) return;
        uint256 decimalUnit = _p10(8 - ((isSpot ? 8 : 6) - uint256(szDecimals)));
        uint64 r = U.floorWirePx(wirePx, szDecimals, isSpot);
        assert(r <= wirePx);
        assert(r == 0 || (r % decimalUnit == 0 && (r % 1e8 == 0 || r % _p10(k) == 0)));
    }
}
