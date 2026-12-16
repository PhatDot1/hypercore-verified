// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title ShareMath
/// @notice Share and asset conversions for `ReferenceShareVault`.
/// @dev Both conversions round down, and both rounding errors are in favour of the vault:
///
///        shares minted  = floor(assets * (totalShares + VIRTUAL_SHARES) / (totalAssets + 1))
///        assets paid    = floor(shares * totalAssets / (totalShares + VIRTUAL_SHARES))
///
///      `VIRTUAL_SHARES` are shares that nobody owns. They make the price of one share at most
///      `(totalAssets + 1) / VIRTUAL_SHARES`, which bounds what a depositor can lose to rounding
///      when the vault has been inflated before the deposit. The redemption formula has no
///      virtual asset in the numerator, so a redemption never pays more than the exact pro-rata
///      share of `totalAssets`.
///
///      Supported range: every argument must be at most `MAX_AMOUNT` (2^127 - 1). Larger
///      arguments revert with `AmountOutOfRange`. Within the range no intermediate value can
///      exceed 2^256, so there is no overflow and no wrap-around.
library ShareMath {
    /// @notice Number of virtual shares.
    uint256 internal constant VIRTUAL_SHARES = 1e6;

    /// @notice Largest supported value of any argument.
    uint256 internal constant MAX_AMOUNT = type(uint128).max >> 1;

    /// @notice An argument is larger than `MAX_AMOUNT`.
    error AmountOutOfRange();

    /// @notice Shares minted for a deposit of `assets`, given the totals before the deposit.
    function toShares(uint256 assets, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        _checkRange(assets, totalAssets, totalShares);
        // assets < 2^127 and totalShares + VIRTUAL_SHARES < 2^128: the product is below 2^255.
        unchecked {
            return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + 1);
        }
    }

    /// @notice Assets paid for redeeming `shares`, given the totals before the redemption.
    function toAssets(uint256 shares, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        _checkRange(shares, totalAssets, totalShares);
        // shares, totalAssets < 2^127: the product is below 2^254. The divisor is at least 10^6.
        unchecked {
            return mulDivDown(shares, totalAssets, totalShares + VIRTUAL_SHARES);
        }
    }

    /// @notice floor(x * y / d), with the product taken modulo 2^256.
    /// @dev The caller must ensure that `x * y` is below 2^256 and that `d` is not zero. Both hold
    ///      for the two callers above. Division by zero reverts with a panic.
    function mulDivDown(uint256 x, uint256 y, uint256 d) internal pure returns (uint256 q) {
        unchecked {
            uint256 p = x * y;
            q = p / d;
        }
    }

    /// @dev Reverts with `AmountOutOfRange` when an argument exceeds `MAX_AMOUNT`.
    function _checkRange(uint256 a, uint256 b, uint256 c) private pure {
        if (a > MAX_AMOUNT || b > MAX_AMOUNT || c > MAX_AMOUNT) revert AmountOutOfRange();
    }
}
