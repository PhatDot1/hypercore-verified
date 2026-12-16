// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title CoreAssetIds
/// @notice Asset id and system address arithmetic documented for HyperCore.
/// @dev Sources: "Asset IDs" and "HyperCore <> HyperEVM transfers" in the Hyperliquid
///      documentation.
library CoreAssetIds {
    /// @notice Offset of spot asset ids: `10000 + spot index`.
    uint32 internal constant SPOT_ASSET_OFFSET = 10_000;
    /// @notice Offset of builder-deployed perp asset ids.
    uint32 internal constant BUILDER_PERP_OFFSET = 100_000;
    /// @notice Number of asset ids reserved per builder-deployed perp dex.
    uint32 internal constant BUILDER_PERP_DEX_SPAN = 10_000;
    /// @notice Offset of outcome asset ids.
    uint32 internal constant OUTCOME_ASSET_OFFSET = 100_000_000;

    /// @notice System address of HYPE, the exception to the token system address rule. Sending
    ///         native HYPE to this address on HyperEVM transfers it to HyperCore.
    address internal constant HYPE_SYSTEM_ADDRESS = 0x2222222222222222222222222222222222222222;
    /// @notice Token index of HYPE on mainnet (spot metadata, read 2026-12-16).
    uint64 internal constant HYPE_TOKEN_MAINNET = 150;
    /// @notice Token index of HYPE on testnet (spot metadata, read 2026-12-16).
    uint64 internal constant HYPE_TOKEN_TESTNET = 1105;

    uint160 private constant SYSTEM_ADDRESS_PREFIX = uint160(0x20) << 152;

    /// @notice The index is outside the range for which the documented formula is unambiguous.
    error IndexOutOfRange(uint256 index);
    /// @notice An outcome side other than 0 or 1.
    error InvalidOutcomeSide(uint8 side);
    /// @notice The address does not have the form of a token system address.
    error NotATokenSystemAddress(address account);
    /// @notice The asset id is not a perp asset id (it is a spot or outcome id, or lies in the
    ///         unused range 100000 to 109999).
    error NotAPerpAssetId(uint32 assetId);
    /// @notice The perp index is outside the range that corresponds to an asset id.
    error NotAPerpIndex(uint32 perpIndex);

    /// @notice Asset id of a spot market: `10000 + spotIndex`.
    /// @dev Reverts for `spotIndex >= 90000`, where the result would enter the builder-perp range.
    function spotAssetId(uint32 spotIndex) internal pure returns (uint32) {
        if (spotIndex >= BUILDER_PERP_OFFSET - SPOT_ASSET_OFFSET) revert IndexOutOfRange(spotIndex);
        return SPOT_ASSET_OFFSET + spotIndex;
    }

    /// @notice Asset id of a builder-deployed perp:
    ///         `100000 + perpDexIndex * 10000 + indexInMeta`.
    /// @dev Reverts if `perpDexIndex == 0` (the default dex has no builder perps; its asset id
    ///      is the index itself), if `indexInMeta >= 10000` (it would collide with the next
    ///      dex) or if the result would reach the outcome asset id range.
    function builderPerpAssetId(uint32 perpDexIndex, uint32 indexInMeta) internal pure returns (uint32) {
        if (perpDexIndex == 0) revert IndexOutOfRange(perpDexIndex);
        if (indexInMeta >= BUILDER_PERP_DEX_SPAN) revert IndexOutOfRange(indexInMeta);
        uint256 id =
            uint256(BUILDER_PERP_OFFSET) + uint256(perpDexIndex) * BUILDER_PERP_DEX_SPAN + indexInMeta;
        if (id >= OUTCOME_ASSET_OFFSET) revert IndexOutOfRange(perpDexIndex);
        return uint32(id);
    }

    /// @notice Perp index of a builder-deployed perp as the read precompiles take it:
    ///         `perpDexIndex * 10000 + indexInMeta`, the asset id less 100000.
    /// @dev Observed on mainnet and testnet on 2026-12-15 for the precompiles 0x800, 0x806,
    ///      0x807, 0x80a and 0x813 (docs/BUILDER_DEX.md). Orders, cancels and the BBO precompile
    ///      0x80e take the asset id instead. Reverts exactly when `builderPerpAssetId` does.
    function builderPerpIndex(uint32 perpDexIndex, uint32 indexInMeta) internal pure returns (uint32) {
        return builderPerpAssetId(perpDexIndex, indexInMeta) - BUILDER_PERP_OFFSET;
    }

    /// @notice Perp index, as the read precompiles take it, of a perp given by its asset id.
    /// @dev A default-dex perp (asset id below 10000) keeps its id. A builder-deployed perp
    ///      (asset id from 110000 up to, not including, 100000000) loses the 100000 offset.
    ///      Reverts with `NotAPerpAssetId` for every other id.
    function perpIndexOfAssetId(uint32 assetId) internal pure returns (uint32) {
        if (assetId < SPOT_ASSET_OFFSET) return assetId;
        if (assetId < BUILDER_PERP_OFFSET + BUILDER_PERP_DEX_SPAN || assetId >= OUTCOME_ASSET_OFFSET) {
            revert NotAPerpAssetId(assetId);
        }
        return assetId - BUILDER_PERP_OFFSET;
    }

    /// @notice Inverse of `perpIndexOfAssetId`: the asset id used in orders for a perp index.
    /// @dev Reverts with `NotAPerpIndex` if `perpIndex + 100000` would reach the outcome range.
    function assetIdOfPerpIndex(uint32 perpIndex) internal pure returns (uint32) {
        if (perpIndex < BUILDER_PERP_DEX_SPAN) return perpIndex;
        if (perpIndex >= OUTCOME_ASSET_OFFSET - BUILDER_PERP_OFFSET) revert NotAPerpIndex(perpIndex);
        return perpIndex + BUILDER_PERP_OFFSET;
    }

    /// @notice Perp dex index and index within that dex of a perp asset id. The default dex is 0.
    /// @dev Reverts with `NotAPerpAssetId` exactly when `perpIndexOfAssetId` does.
    function perpDexOfAssetId(uint32 assetId)
        internal
        pure
        returns (uint32 perpDexIndex, uint32 indexInMeta)
    {
        uint32 perpIndex = perpIndexOfAssetId(assetId);
        return (perpIndex / BUILDER_PERP_DEX_SPAN, perpIndex % BUILDER_PERP_DEX_SPAN);
    }

    /// @notice Encoding of an outcome side: `10 * outcome + side`, with `side` 0 or 1.
    function outcomeEncoding(uint32 outcome, uint8 side) internal pure returns (uint32) {
        if (side > 1) revert InvalidOutcomeSide(side);
        uint256 encoding = uint256(outcome) * 10 + side;
        if (encoding > type(uint32).max - OUTCOME_ASSET_OFFSET) revert IndexOutOfRange(outcome);
        return uint32(encoding);
    }

    /// @notice Asset id of an outcome side: `100000000 + 10 * outcome + side`.
    function outcomeAssetId(uint32 outcome, uint8 side) internal pure returns (uint32) {
        return OUTCOME_ASSET_OFFSET + outcomeEncoding(outcome, side);
    }

    /// @notice System address of a token: first byte 0x20, token index in the low bytes
    ///         (big-endian), all other bytes zero.
    /// @dev HYPE is the exception and uses `HYPE_SYSTEM_ADDRESS`. The token index of HYPE
    ///      differs between mainnet and testnet, so this form does not apply the exception: for
    ///      the HYPE token index it returns an address that is not the HYPE system address. Use
    ///      the two-argument form when the token may be HYPE.
    function tokenSystemAddress(uint64 tokenIndex) internal pure returns (address) {
        return address(SYSTEM_ADDRESS_PREFIX | uint160(tokenIndex));
    }

    /// @notice System address of a token on a network whose HYPE token index is
    ///         `hypeTokenIndex` (`HYPE_TOKEN_MAINNET` or `HYPE_TOKEN_TESTNET`): `HYPE_SYSTEM_ADDRESS`
    ///         for HYPE, the general form otherwise.
    function tokenSystemAddress(uint64 tokenIndex, uint64 hypeTokenIndex) internal pure returns (address) {
        if (tokenIndex == hypeTokenIndex) return HYPE_SYSTEM_ADDRESS;
        return tokenSystemAddress(tokenIndex);
    }

    /// @notice Inverse of the one-argument `tokenSystemAddress`. Reverts if `account` does not
    ///         have that form; `HYPE_SYSTEM_ADDRESS` does not.
    function tokenIndexOfSystemAddress(address account) internal pure returns (uint64) {
        uint160 raw = uint160(account);
        if (raw >> 64 != SYSTEM_ADDRESS_PREFIX >> 64) revert NotATokenSystemAddress(account);
        return uint64(raw);
    }

    /// @notice Inverse of the two-argument `tokenSystemAddress`: `hypeTokenIndex` for
    ///         `HYPE_SYSTEM_ADDRESS`. Reverts for the general-form address of `hypeTokenIndex`,
    ///         which is not the system address of any token on that network, and for any
    ///         address of neither form.
    function tokenIndexOfSystemAddress(address account, uint64 hypeTokenIndex)
        internal
        pure
        returns (uint64)
    {
        if (account == HYPE_SYSTEM_ADDRESS) return hypeTokenIndex;
        uint64 tokenIndex = tokenIndexOfSystemAddress(account);
        if (tokenIndex == hypeTokenIndex) revert NotATokenSystemAddress(account);
        return tokenIndex;
    }
}
