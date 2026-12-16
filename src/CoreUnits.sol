// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title CoreUnits
/// @notice Conversions between the integer formats HyperCore uses for sizes, prices and token
///         amounts.
/// @dev Conventions taken from the Hyperliquid documentation:
///
///      - CoreWriter limit orders carry `limitPx` and `sz` as 10^8 times the human-readable value
///        ("wire" format in this library).
///      - Read precompiles return perp prices scaled by `10^(6 - szDecimals)` and spot prices
///        scaled by `10^(8 - szDecimals)` of the base token ("raw" price in this library).
///      - Sizes are multiples of `10^-szDecimals` ("lots" in this library: an integer count of
///        that unit).
///      - Prices have at most 5 significant figures and at most `MAX_DECIMALS - szDecimals`
///        decimal places, where `MAX_DECIMALS` is 6 for perps and 8 for spot. Integer prices are
///        always allowed.
///      - A token linked between HyperCore and HyperEVM has `evmExtraWeiDecimals` in [-2, 18]:
///        the EVM token's decimals minus the HyperCore wei decimals. When an EVM amount is not a
///        whole number of HyperCore wei, the excess (less than one HyperCore wei) is burned.
///
///      A function returns the exact result, the result rounded in the direction stated in its
///      name, or reverts. The checks behind this statement are listed in `proofs/PROPERTIES.md`.
library CoreUnits {
    /// @notice Decimals of the CoreWriter wire format for `limitPx` and `sz`.
    uint8 internal constant WIRE_DECIMALS = 8;
    /// @notice `MAX_DECIMALS` for perp prices.
    uint8 internal constant PERP_MAX_DECIMALS = 6;
    /// @notice `MAX_DECIMALS` for spot prices.
    uint8 internal constant SPOT_MAX_DECIMALS = 8;
    /// @notice Maximum number of significant figures of a non-integer price.
    uint256 internal constant MAX_SIGNIFICANT_FIGURES = 5;
    /// @notice Documented range of `evmExtraWeiDecimals`.
    int8 internal constant MIN_EVM_EXTRA_WEI_DECIMALS = -2;
    int8 internal constant MAX_EVM_EXTRA_WEI_DECIMALS = 18;

    uint256 private constant WIRE_ONE = 1e8;

    /// @notice `szDecimals` exceeds the maximum for the market type.
    error SzDecimalsTooLarge(uint8 szDecimals, uint8 max);
    /// @notice The exact result does not fit in 64 bits.
    error ResultExceedsUint64(uint256 result);
    /// @notice The input is not an exact multiple of the target unit.
    error InexactConversion(uint256 value, uint256 unit);
    /// @notice `evmExtraWeiDecimals` is outside the documented range [-2, 18].
    error EvmExtraWeiDecimalsOutOfRange(int8 evmExtraWeiDecimals);
    /// @notice The exponent passed to `pow10` is greater than 31.
    error ExponentTooLarge(uint256 exponent);
    /// @notice A zero price cannot be rounded up to a valid price.
    error ZeroPrice();

    // ---------------------------------------------------------------------
    // Sizes
    // ---------------------------------------------------------------------

    /// @notice Converts a size in lots (units of `10^-szDecimals`) to wire format. Exact.
    /// @dev Reverts if `szDecimals > 8` or the result does not fit in 64 bits.
    function lotsToWireSz(uint64 lots, uint8 szDecimals) internal pure returns (uint64) {
        return _toUint64(_mul(lots, _lotUnit(szDecimals)));
    }

    /// @notice Converts a wire size to lots, rounding down.
    function wireSzToLotsDown(uint64 wireSz, uint8 szDecimals) internal pure returns (uint64) {
        return uint64(wireSz / _lotUnit(szDecimals));
    }

    /// @notice Converts a wire size to lots. Reverts unless the conversion is exact.
    function wireSzToLotsExact(uint64 wireSz, uint8 szDecimals) internal pure returns (uint64) {
        uint256 unit = _lotUnit(szDecimals);
        if (wireSz % unit != 0) revert InexactConversion(wireSz, unit);
        return uint64(wireSz / unit);
    }

    /// @notice Rounds a wire size down to a multiple of the lot size of the asset.
    function floorWireSz(uint64 wireSz, uint8 szDecimals) internal pure returns (uint64) {
        return uint64(wireSz - (wireSz % _lotUnit(szDecimals)));
    }

    /// @notice True if `wireSz` is a multiple of the lot size of the asset.
    function isValidWireSz(uint64 wireSz, uint8 szDecimals) internal pure returns (bool) {
        return wireSz % _lotUnit(szDecimals) == 0;
    }

    // ---------------------------------------------------------------------
    // Prices: raw precompile format <-> wire format
    // ---------------------------------------------------------------------

    /// @notice Converts a raw perp price (scaled by `10^(6 - szDecimals)`) to wire format. Exact.
    /// @dev Reverts if `szDecimals > 6` or the result does not fit in 64 bits.
    function perpPxToWire(uint64 rawPx, uint8 szDecimals) internal pure returns (uint64) {
        return _toUint64(_mul(rawPx, _pxUnit(szDecimals, PERP_MAX_DECIMALS)));
    }

    /// @notice Converts a wire price to a raw perp price, rounding down.
    function wireToPerpPxDown(uint64 wirePx, uint8 szDecimals) internal pure returns (uint64) {
        return uint64(wirePx / _pxUnit(szDecimals, PERP_MAX_DECIMALS));
    }

    /// @notice Converts a wire price to a raw perp price, rounding up.
    function wireToPerpPxUp(uint64 wirePx, uint8 szDecimals) internal pure returns (uint64) {
        return _divUp(wirePx, _pxUnit(szDecimals, PERP_MAX_DECIMALS));
    }

    /// @notice Converts a raw spot price (scaled by `10^(8 - szDecimals)`) to wire format. Exact.
    /// @dev Reverts if `szDecimals > 8` or the result does not fit in 64 bits.
    function spotPxToWire(uint64 rawPx, uint8 szDecimals) internal pure returns (uint64) {
        return _toUint64(_mul(rawPx, _pxUnit(szDecimals, SPOT_MAX_DECIMALS)));
    }

    /// @notice Converts a wire price to a raw spot price, rounding down.
    function wireToSpotPxDown(uint64 wirePx, uint8 szDecimals) internal pure returns (uint64) {
        return uint64(wirePx / _pxUnit(szDecimals, SPOT_MAX_DECIMALS));
    }

    /// @notice Converts a wire price to a raw spot price, rounding up.
    function wireToSpotPxUp(uint64 wirePx, uint8 szDecimals) internal pure returns (uint64) {
        return _divUp(wirePx, _pxUnit(szDecimals, SPOT_MAX_DECIMALS));
    }

    // ---------------------------------------------------------------------
    // Price tick rules (wire format)
    // ---------------------------------------------------------------------

    /// @notice True if `wirePx` is non-zero and satisfies the documented price rules: at most
    ///         `MAX_DECIMALS - szDecimals` decimal places and, unless it is an integer price, at
    ///         most 5 significant figures.
    function isValidWirePx(uint64 wirePx, uint8 szDecimals, bool isSpot) internal pure returns (bool) {
        uint256 decimalUnit = _pxUnit(szDecimals, isSpot ? SPOT_MAX_DECIMALS : PERP_MAX_DECIMALS);
        if (wirePx == 0 || wirePx % decimalUnit != 0) return false;
        if (wirePx % WIRE_ONE == 0) return true;
        return wirePx % _fiveFigureUnit(wirePx) == 0;
    }

    /// @notice Rounds `wirePx` down to a price that satisfies `isValidWirePx`.
    /// @dev Returns 0 when `wirePx` is smaller than the smallest valid price increment. The result
    ///      differs from `wirePx` by less than one price increment at the magnitude of `wirePx`.
    function floorWirePx(uint64 wirePx, uint8 szDecimals, bool isSpot) internal pure returns (uint64) {
        return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));
    }

    /// @notice Rounds `wirePx` up to a price that satisfies `isValidWirePx`.
    /// @dev A valid price is returned unchanged. Otherwise the result is the next multiple of the
    ///      price increment at the magnitude of `wirePx`, so it exceeds `wirePx` by less than one
    ///      increment. Reverts with `ZeroPrice` for 0, which has no magnitude, and with
    ///      `ResultExceedsUint64` when the rounded price does not fit.
    function ceilWirePx(uint64 wirePx, uint8 szDecimals, bool isSpot) internal pure returns (uint64) {
        if (wirePx == 0) revert ZeroPrice();
        uint256 increment = wirePxIncrement(wirePx, szDecimals, isSpot);
        uint256 remainder = wirePx % increment;
        if (remainder == 0) return wirePx;
        return _toUint64(uint256(wirePx) - remainder + increment);
    }

    /// @notice The price increment, in wire units, that applies at the magnitude of `wirePx`.
    /// @dev The larger of the decimal-place unit and the 5-significant-figure unit, capped at one
    ///      whole unit of price because integer prices are always allowed.
    function wirePxIncrement(uint64 wirePx, uint8 szDecimals, bool isSpot) internal pure returns (uint256) {
        uint256 decimalUnit = _pxUnit(szDecimals, isSpot ? SPOT_MAX_DECIMALS : PERP_MAX_DECIMALS);
        uint256 figureUnit = _fiveFigureUnit(wirePx);
        if (figureUnit >= WIRE_ONE) return WIRE_ONE;
        return figureUnit > decimalUnit ? figureUnit : decimalUnit;
    }

    // ---------------------------------------------------------------------
    // Notional
    // ---------------------------------------------------------------------

    /// @notice Notional of `lots` at raw perp price `rawPx`, in units of 10^-6 of the quote asset.
    /// @dev Exact: lots are units of `10^-szDecimals` and the raw perp price is scaled by
    ///      `10^(6 - szDecimals)`, so the product is scaled by 10^6 for every `szDecimals`.
    function perpNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {
        return _mul(lots, rawPx);
    }

    /// @notice Notional of `lots` at raw spot price `rawPx`, in units of 10^-8 of the quote asset.
    /// @dev Exact, for the same reason as `perpNotional` with 8 in place of 6.
    function spotNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {
        return _mul(lots, rawPx);
    }

    /// @notice Notional of a wire size at a wire price, in units of 10^-8 of the quote asset,
    ///         rounded down.
    function wireNotionalDown(uint64 wirePx, uint64 wireSz) internal pure returns (uint256) {
        return _mul(wirePx, wireSz) / WIRE_ONE;
    }

    // ---------------------------------------------------------------------
    // Token amounts: HyperEVM units <-> HyperCore wei
    // ---------------------------------------------------------------------

    /// @notice Converts an EVM token amount to HyperCore wei.
    /// @param evmAmount Amount in the smallest unit of the EVM token.
    /// @param evmExtraWeiDecimals EVM decimals minus HyperCore wei decimals, in [-2, 18].
    /// @return coreWei The amount credited on HyperCore.
    /// @return evmDust The part of `evmAmount` that is less than one HyperCore wei. The
    ///         documentation states that this amount is burned on an EVM to Core transfer.
    /// @dev Reverts if `coreWei` does not fit in 64 bits.
    /// @custom:unverified For negative `evmExtraWeiDecimals` the result follows from the
    ///         documented definition of the field (multiply by `10^-evmExtraWeiDecimals`); the
    ///         documentation gives no worked example for that case.
    function evmToCoreWei(uint256 evmAmount, int8 evmExtraWeiDecimals)
        internal
        pure
        returns (uint64 coreWei, uint256 evmDust)
    {
        (uint256 scale, bool evmIsFiner) = _weiScale(evmExtraWeiDecimals);
        if (evmIsFiner) {
            evmDust = evmAmount % scale;
            coreWei = _toUint64(evmAmount / scale);
        } else {
            // scale <= 100, so the check on the operand rules out overflow of the product.
            if (evmAmount > type(uint64).max) revert ResultExceedsUint64(evmAmount);
            coreWei = _toUint64(_mul(evmAmount, scale));
        }
    }

    /// @notice Converts HyperCore wei to an EVM token amount.
    /// @param coreWei Amount in HyperCore wei.
    /// @param evmExtraWeiDecimals EVM decimals minus HyperCore wei decimals, in [-2, 18].
    /// @return evmAmount The equivalent EVM amount, rounded down.
    /// @return coreDust The part of `coreWei` smaller than one EVM unit (always 0 when
    ///         `evmExtraWeiDecimals >= 0`, where the conversion is exact).
    /// @custom:unverified For negative `evmExtraWeiDecimals` the documentation does not state
    ///         how HyperCore treats an amount that is not a whole number of EVM units. This
    ///         function rounds down and reports the remainder; do not rely on it matching
    ///         HyperCore for such amounts.
    function coreToEvmWei(uint64 coreWei, int8 evmExtraWeiDecimals)
        internal
        pure
        returns (uint256 evmAmount, uint64 coreDust)
    {
        (uint256 scale, bool evmIsFiner) = _weiScale(evmExtraWeiDecimals);
        if (evmIsFiner) {
            evmAmount = _mul(coreWei, scale);
        } else {
            evmAmount = coreWei / scale;
            coreDust = uint64(coreWei % scale);
        }
    }

    // ---------------------------------------------------------------------
    // Powers of ten
    // ---------------------------------------------------------------------

    /// @notice Returns `10^exponent` for `exponent <= 31`. Reverts above that.
    /// @dev Written as a branch per exponent bit rather than `10 ** exponent`, so every path
    ///      multiplies by constants only.
    function pow10(uint256 exponent) internal pure returns (uint256 r) {
        if (exponent > 31) revert ExponentTooLarge(exponent);
        r = 1;
        // The product of all five factors is 10^31 < 2^256, so no step can overflow.
        unchecked {
            if (exponent & 1 != 0) r *= 1e1;
            if (exponent & 2 != 0) r *= 1e2;
            if (exponent & 4 != 0) r *= 1e4;
            if (exponent & 8 != 0) r *= 1e8;
            if (exponent & 16 != 0) r *= 1e16;
        }
    }

    // ---------------------------------------------------------------------
    // Internal helpers
    // ---------------------------------------------------------------------

    /// @dev Wire units per lot: `10^(8 - szDecimals)`.
    function _lotUnit(uint8 szDecimals) private pure returns (uint256) {
        if (szDecimals > WIRE_DECIMALS) revert SzDecimalsTooLarge(szDecimals, WIRE_DECIMALS);
        return pow10(WIRE_DECIMALS - szDecimals);
    }

    /// @dev Wire units per raw price unit: `10^(8 - (maxDecimals - szDecimals))`.
    function _pxUnit(uint8 szDecimals, uint8 maxDecimals) private pure returns (uint256) {
        if (szDecimals > maxDecimals) revert SzDecimalsTooLarge(szDecimals, maxDecimals);
        return pow10(WIRE_DECIMALS - (maxDecimals - szDecimals));
    }

    /// @dev Smallest power of ten `u` such that `value < 10^5 * u`. A value is a multiple of `u`
    ///      exactly when it has at most 5 significant figures. At most 15 iterations for a uint64.
    function _fiveFigureUnit(uint64 value) private pure returns (uint256 unit) {
        unit = 1;
        uint256 limit = 10 ** MAX_SIGNIFICANT_FIGURES;
        // value < 2^64 < 10^20, so the loop ends with limit <= 10^20: no overflow.
        unchecked {
            while (value >= limit) {
                limit *= 10;
                unit *= 10;
            }
        }
    }

    /// @dev Returns `10^|evmExtraWeiDecimals|` and whether the EVM unit is the finer one; reverts outside
    ///      `[-2, 18]`.
    function _weiScale(int8 evmExtraWeiDecimals) private pure returns (uint256 scale, bool evmIsFiner) {
        if (
            evmExtraWeiDecimals < MIN_EVM_EXTRA_WEI_DECIMALS
                || evmExtraWeiDecimals > MAX_EVM_EXTRA_WEI_DECIMALS
        ) {
            revert EvmExtraWeiDecimalsOutOfRange(evmExtraWeiDecimals);
        }
        evmIsFiner = evmExtraWeiDecimals >= 0;
        scale = pow10(evmIsFiner ? uint256(uint8(evmExtraWeiDecimals)) : uint256(uint8(-evmExtraWeiDecimals)));
    }

    /// @dev Unchecked product. Every call site passes one factor below 2^64 and the other either
    ///      below 2^64 or a power of ten of at most 10^31, so the product is below 2^256 and cannot
    ///      wrap. Avoiding the checked multiplication saves gas; the equality of every result with
    ///      the exact product is part of the symbolic checks.
    function _mul(uint256 a, uint256 b) private pure returns (uint256 c) {
        unchecked {
            c = a * b;
        }
    }

    /// @dev `value / unit` rounded up, as `uint64`; reverts when the result does not fit.
    function _divUp(uint256 value, uint256 unit) private pure returns (uint64) {
        uint256 q = value / unit;
        if (value % unit != 0) q += 1;
        // value <= type(uint64).max and unit >= 1, so q <= type(uint64).max.
        return uint64(q);
    }

    /// @dev Casts to `uint64`; reverts when the value does not fit.
    function _toUint64(uint256 value) private pure returns (uint64) {
        if (value > type(uint64).max) revert ResultExceedsUint64(value);
        return uint64(value);
    }
}
