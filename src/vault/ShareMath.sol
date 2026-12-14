// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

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
///      Arithmetic is checked: an overflow reverts and never wraps. Neither function overflows
///      when `assets`, `totalAssets` < 2^112 and `shares`, `totalShares` < 2^128.
library ShareMath {
    /// @notice Number of virtual shares.
    uint256 internal constant VIRTUAL_SHARES = 1e6;

    /// @notice Shares minted for a deposit of `assets`, given the totals before the deposit.
    function toShares(uint256 assets, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        return (assets * (totalShares + VIRTUAL_SHARES)) / (totalAssets + 1);
    }

    /// @notice Assets paid for redeeming `shares`, given the totals before the redemption.
    function toAssets(uint256 shares, uint256 totalAssets, uint256 totalShares)
        internal
        pure
        returns (uint256)
    {
        return (shares * totalAssets) / (totalShares + VIRTUAL_SHARES);
    }
}
