// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {CoreAssetIds} from "./CoreAssetIds.sol";

/// @title CoreRead
/// @notice Typed wrappers for the HyperCore read precompiles available on HyperEVM.
/// @dev Addresses, argument encodings and return layouts follow the `L1Read.sol` reference file
///      attached to the Hyperliquid documentation ("Interacting with HyperCore").
///
///      Failure handling. The documentation states that a precompile called with invalid input
///      (for example an unknown asset or vault) returns an error and consumes all gas passed to
///      the call frame. Each read therefore exists in up to three forms:
///
///        - `x(...)`        reverts with `PrecompileReadFailed(precompile)` if the static call
///                          fails or the response is not a well-formed value of the return type;
///        - `tryX(...)`     returns `(false, zero value)` instead of reverting (available for
///                          precompiles with a fixed-size response). It forwards all remaining
///                          gas, so after a failed call the caller keeps about 1/64 of its gas
///                          and may run out of gas later;
///        - `decodeX(...)`  the pure validation and decoding step, for callers that perform the
///                          static call themselves (for example with an explicit gas limit through
///                          `rawRead`).
///
///      Use `rawRead` or `rawReadBounded` with a gas limit, followed by `decodeX`, when the
///      caller must keep working after a failure.
///
///      A fixed-size response is accepted only at its exact length. If HyperCore extends a
///      response, the corresponding read fails until the decoder is updated.
///
///      An address with no code and no precompile behind it (for example on another chain)
///      returns success with empty data; the length checks below treat that as a failure.
///
///      Values reflect HyperCore state at the time the EVM block was constructed. An action
///      sent through CoreWriter is not visible to a read in the same transaction; on testnet a
///      read in a later transaction returned the new state (docs/CONTRACT_SENDER.md).
///
///      Index conventions. The perp reads (0x800, 0x806, 0x807, 0x80a, 0x813) take a perp
///      index: the asset id for the default dex, and the asset id less 100000 for a
///      builder-deployed perp. `bbo` (0x80e) takes the asset id. The `...OfAsset` functions
///      take the asset id used in orders and convert it. Called with the wrong one of the two
///      numbers, a perp read fails or returns the data of a market of another dex.
library CoreRead {
    // ---------------------------------------------------------------------
    // Precompile addresses
    // ---------------------------------------------------------------------

    address internal constant POSITION = 0x0000000000000000000000000000000000000800;
    address internal constant SPOT_BALANCE = 0x0000000000000000000000000000000000000801;
    address internal constant VAULT_EQUITY = 0x0000000000000000000000000000000000000802;
    address internal constant WITHDRAWABLE = 0x0000000000000000000000000000000000000803;
    address internal constant DELEGATIONS = 0x0000000000000000000000000000000000000804;
    address internal constant DELEGATOR_SUMMARY = 0x0000000000000000000000000000000000000805;
    address internal constant MARK_PX = 0x0000000000000000000000000000000000000806;
    address internal constant ORACLE_PX = 0x0000000000000000000000000000000000000807;
    address internal constant SPOT_PX = 0x0000000000000000000000000000000000000808;
    address internal constant L1_BLOCK_NUMBER = 0x0000000000000000000000000000000000000809;
    address internal constant PERP_ASSET_INFO = 0x000000000000000000000000000000000000080a;
    address internal constant SPOT_INFO = 0x000000000000000000000000000000000000080b;
    address internal constant TOKEN_INFO = 0x000000000000000000000000000000000000080C;
    address internal constant TOKEN_SUPPLY = 0x000000000000000000000000000000000000080D;
    address internal constant BBO = 0x000000000000000000000000000000000000080e;
    address internal constant ACCOUNT_MARGIN_SUMMARY = 0x000000000000000000000000000000000000080F;
    address internal constant CORE_USER_EXISTS = 0x0000000000000000000000000000000000000810;
    address internal constant BORROW_LEND_USER_STATE = 0x0000000000000000000000000000000000000811;
    address internal constant BORROW_LEND_RESERVE_STATE = 0x0000000000000000000000000000000000000812;
    address internal constant POSITION2 = 0x0000000000000000000000000000000000000813;
    address internal constant OUTCOME_STATUS = 0x0000000000000000000000000000000000000814;

    /// @notice Outcome status codes returned by `outcomeStatus`.
    uint8 internal constant OUTCOME_NEVER_EXISTED = 0;
    uint8 internal constant OUTCOME_ACTIVE = 1;
    uint8 internal constant OUTCOME_SETTLED = 2;
    uint8 internal constant OUTCOME_SETTLED_PRUNED = 3;

    /// @notice Scale of `OutcomeStatus.settledValue`: this value represents 1.0.
    uint64 internal constant OUTCOME_SETTLED_VALUE_ONE = 100_000_000;

    // ---------------------------------------------------------------------
    // Return types
    // ---------------------------------------------------------------------

    /// @notice Response of precompiles 0x800 and 0x813 (reference file `L1Read.sol`). Values are unscaled.
    struct Position {
        int64 szi;
        uint64 entryNtl;
        int64 isolatedRawUsd;
        uint32 leverage;
        bool isIsolated;
    }

    /// @notice Response of precompile 0x801.
    struct SpotBalance {
        uint64 total;
        uint64 hold;
        uint64 entryNtl;
    }

    /// @notice Response of precompile 0x802.
    struct UserVaultEquity {
        uint64 equity;
        uint64 lockedUntilTimestamp;
    }

    /// @notice Element of the response of precompile 0x804.
    struct Delegation {
        address validator;
        uint64 amount;
        uint64 lockedUntilTimestamp;
    }

    /// @notice Response of precompile 0x805.
    struct DelegatorSummary {
        uint64 delegated;
        uint64 undelegated;
        uint64 totalPendingWithdrawal;
        uint64 nPendingWithdrawals;
    }

    /// @notice Response of precompile 0x80a.
    struct PerpAssetInfo {
        string coin;
        uint32 marginTableId;
        uint8 szDecimals;
        uint8 maxLeverage;
        bool onlyIsolated;
    }

    /// @notice Response of precompile 0x80b.
    struct SpotInfo {
        string name;
        uint64[2] tokens;
    }

    /// @notice Response of precompile 0x80c.
    struct TokenInfo {
        string name;
        uint64[] spots;
        uint64 deployerTradingFeeShare;
        address deployer;
        address evmContract;
        uint8 szDecimals;
        uint8 weiDecimals;
        int8 evmExtraWeiDecimals;
    }

    /// @notice Element of `TokenSupply.nonCirculatingUserBalances`.
    struct UserBalance {
        address user;
        uint64 balance;
    }

    /// @notice Response of precompile 0x80d.
    struct TokenSupply {
        uint64 maxSupply;
        uint64 totalSupply;
        uint64 circulatingSupply;
        uint64 futureEmissions;
        UserBalance[] nonCirculatingUserBalances;
    }

    /// @notice Response of precompile 0x80e.
    struct Bbo {
        uint64 bid;
        uint64 ask;
    }

    /// @notice Response of precompile 0x80f.
    struct AccountMarginSummary {
        int64 accountValue;
        uint64 marginUsed;
        uint64 ntlPos;
        int64 rawUsd;
    }

    /// @notice Pair used in `BorrowLendUserTokenState`.
    struct BasisAndValue {
        uint64 basis;
        uint64 value;
    }

    /// @notice Response of precompile 0x811.
    struct BorrowLendUserTokenState {
        BasisAndValue borrow;
        BasisAndValue supply;
    }

    /// @notice Response of precompile 0x812.
    struct BorrowLendReserveState {
        uint64 borrowYearlyRateBps;
        uint64 supplyYearlyRateBps;
        uint64 balance;
        uint64 utilizationBps;
        uint64 oraclePx;
        uint64 ltvBps;
        uint64 totalSupplied;
        uint64 totalBorrowed;
    }

    /// @dev `status` is one of the `OUTCOME_*` codes. `settledValue` is scaled so that
    ///      `OUTCOME_SETTLED_VALUE_ONE` is 1.0. `question` is `type(uint32).max` when the outcome is
    ///      standalone or the question is unavailable.
    struct OutcomeStatus {
        uint8 status;
        uint64 settledValue;
        uint32 question;
    }

    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    /// @notice The static call to `precompile` failed or returned a malformed response.
    error PrecompileReadFailed(address precompile);

    // ---------------------------------------------------------------------
    // Low-level access
    // ---------------------------------------------------------------------

    /// @notice Static-calls `precompile` with `input`, forwarding at most `gasLimit` gas.
    /// @dev Never reverts. Combine with the `decodeX` functions for gas-bounded reads.
    function rawRead(address precompile, bytes memory input, uint256 gasLimit)
        internal
        view
        returns (bool success, bytes memory response)
    {
        (success, response) = precompile.staticcall{gas: gasLimit}(input);
    }

    /// @notice As `rawRead`, copying the response only when it is at most `maxResponseBytes` long.
    /// @dev A longer response is reported as `(false, "")` without being copied, which bounds the
    ///      memory the caller pays for. Never reverts.
    function rawReadBounded(
        address precompile,
        bytes memory input,
        uint256 gasLimit,
        uint256 maxResponseBytes
    ) internal view returns (bool success, bytes memory response) {
        assembly ("memory-safe") {
            success := staticcall(gasLimit, precompile, add(input, 0x20), mload(input), 0, 0)
            let size := returndatasize()
            response := mload(0x40)
            switch gt(size, maxResponseBytes)
            case 1 {
                success := 0
                mstore(response, 0)
                mstore(0x40, add(response, 0x20))
            }
            default {
                mstore(response, size)
                returndatacopy(add(response, 0x20), 0, size)
                mstore(0x40, and(add(add(response, 0x20), add(size, 0x1f)), not(0x1f)))
            }
        }
    }

    /// @notice Documented gas cost of a read precompile call: `2000 + 65 * (inputLen + outputLen)`.
    function documentedGasCost(uint256 inputLen, uint256 outputLen) internal pure returns (uint256) {
        return 2000 + 65 * (inputLen + outputLen);
    }

    // ---------------------------------------------------------------------
    // 0x800 / 0x813 Position
    // ---------------------------------------------------------------------

    /// @notice Perp position of `user` in perp `perp` (16-bit index form, precompile 0x800).
    function position(address user, uint16 perp) internal view returns (Position memory p) {
        bool ok;
        (ok, p) = tryPosition(user, perp);
        if (!ok) revert PrecompileReadFailed(POSITION);
    }

    /// @notice As `position`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryPosition(address user, uint16 perp) internal view returns (bool ok, Position memory p) {
        (bool success, bytes memory r) = POSITION.staticcall(abi.encode(user, perp));
        return decodePosition(success, r);
    }

    /// @notice Perp position of `user` in perp `perp` (32-bit index form, precompile 0x813).
    function position2(address user, uint32 perp) internal view returns (Position memory p) {
        bool ok;
        (ok, p) = tryPosition2(user, perp);
        if (!ok) revert PrecompileReadFailed(POSITION2);
    }

    /// @notice As `position2`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryPosition2(address user, uint32 perp) internal view returns (bool ok, Position memory p) {
        (bool success, bytes memory r) = POSITION2.staticcall(abi.encode(user, perp));
        return decodePosition(success, r);
    }

    /// @notice Perp position of `user` in the perp with asset id `assetId` (the id used in
    ///         orders), for the default dex and for builder-deployed dexes.
    /// @dev Reads 0x813 with `CoreAssetIds.perpIndexOfAssetId(assetId)`. Reverts with
    ///      `CoreAssetIds.NotAPerpAssetId` if `assetId` is not a perp asset id.
    function positionOfAsset(address user, uint32 assetId) internal view returns (Position memory p) {
        return position2(user, CoreAssetIds.perpIndexOfAssetId(assetId));
    }

    /// @notice Decodes a response of precompile 0x800 or 0x813 (160 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodePosition(bool success, bytes memory r) internal pure returns (bool ok, Position memory p) {
        if (!success || r.length != 160) return (false, p);
        if (!_i64(r, 0) || !_u(r, 1, 64) || !_i64(r, 2) || !_u(r, 3, 32) || !_u(r, 4, 1)) return (false, p);
        return (true, abi.decode(r, (Position)));
    }

    // ---------------------------------------------------------------------
    // 0x801 Spot balance
    // ---------------------------------------------------------------------

    /// @notice Spot balance of `user` in `token`.
    /// @dev `token` is a HyperCore token index. The reference file states that it also accepts the
    ///      encoded outcome asset id `100000000 + outcome * 10 + side`.
    function spotBalance(address user, uint64 token) internal view returns (SpotBalance memory b) {
        bool ok;
        (ok, b) = trySpotBalance(user, token);
        if (!ok) revert PrecompileReadFailed(SPOT_BALANCE);
    }

    /// @notice As `spotBalance`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function trySpotBalance(address user, uint64 token)
        internal
        view
        returns (bool ok, SpotBalance memory b)
    {
        (bool success, bytes memory r) = SPOT_BALANCE.staticcall(abi.encode(user, token));
        return decodeSpotBalance(success, r);
    }

    /// @notice Decodes a response of precompile 0x801 (96 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeSpotBalance(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, SpotBalance memory b)
    {
        if (!success || !_allU64(r, 3)) return (false, b);
        return (true, abi.decode(r, (SpotBalance)));
    }

    // ---------------------------------------------------------------------
    // 0x802 Vault equity
    // ---------------------------------------------------------------------

    /// @notice Equity of `user` in the HyperCore vault `vault`.
    function userVaultEquity(address user, address vault) internal view returns (UserVaultEquity memory e) {
        bool ok;
        (ok, e) = tryUserVaultEquity(user, vault);
        if (!ok) revert PrecompileReadFailed(VAULT_EQUITY);
    }

    /// @notice As `userVaultEquity`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryUserVaultEquity(address user, address vault)
        internal
        view
        returns (bool ok, UserVaultEquity memory e)
    {
        (bool success, bytes memory r) = VAULT_EQUITY.staticcall(abi.encode(user, vault));
        return decodeUserVaultEquity(success, r);
    }

    /// @notice Decodes a response of precompile 0x802 (64 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeUserVaultEquity(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, UserVaultEquity memory e)
    {
        if (!success || !_allU64(r, 2)) return (false, e);
        return (true, abi.decode(r, (UserVaultEquity)));
    }

    // ---------------------------------------------------------------------
    // 0x803 Withdrawable
    // ---------------------------------------------------------------------

    /// @notice Withdrawable perp balance of `user`.
    function withdrawable(address user) internal view returns (uint64 amount) {
        bool ok;
        (ok, amount) = tryWithdrawable(user);
        if (!ok) revert PrecompileReadFailed(WITHDRAWABLE);
    }

    /// @notice As `withdrawable`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryWithdrawable(address user) internal view returns (bool ok, uint64 amount) {
        (bool success, bytes memory r) = WITHDRAWABLE.staticcall(abi.encode(user));
        return decodeUint64(success, r);
    }

    // ---------------------------------------------------------------------
    // 0x804 Delegations (variable-size response)
    // ---------------------------------------------------------------------

    /// @notice Staking delegations of `user`.
    /// @dev Reverts with `PrecompileReadFailed` if the call fails or returns fewer than 64 bytes.
    ///      A longer response that is not a valid ABI encoding makes `abi.decode` revert.
    function delegations(address user) internal view returns (Delegation[] memory) {
        return abi.decode(_readDynamic(DELEGATIONS, abi.encode(user)), (Delegation[]));
    }

    // ---------------------------------------------------------------------
    // 0x805 Delegator summary
    // ---------------------------------------------------------------------

    /// @notice Staking summary of `user`.
    function delegatorSummary(address user) internal view returns (DelegatorSummary memory s) {
        bool ok;
        (ok, s) = tryDelegatorSummary(user);
        if (!ok) revert PrecompileReadFailed(DELEGATOR_SUMMARY);
    }

    /// @notice As `delegatorSummary`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryDelegatorSummary(address user) internal view returns (bool ok, DelegatorSummary memory s) {
        (bool success, bytes memory r) = DELEGATOR_SUMMARY.staticcall(abi.encode(user));
        return decodeDelegatorSummary(success, r);
    }

    /// @notice Decodes a response of precompile 0x805 (128 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeDelegatorSummary(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, DelegatorSummary memory s)
    {
        if (!success || !_allU64(r, 4)) return (false, s);
        return (true, abi.decode(r, (DelegatorSummary)));
    }

    // ---------------------------------------------------------------------
    // 0x806 Mark price / 0x807 Oracle price / 0x808 Spot price
    // ---------------------------------------------------------------------

    /// @notice Mark price of perp `index`, scaled by `10^(6 - szDecimals)`.
    function markPx(uint32 index) internal view returns (uint64 px) {
        bool ok;
        (ok, px) = tryMarkPx(index);
        if (!ok) revert PrecompileReadFailed(MARK_PX);
    }

    /// @notice As `markPx`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryMarkPx(uint32 index) internal view returns (bool ok, uint64 px) {
        (bool success, bytes memory r) = MARK_PX.staticcall(abi.encode(index));
        return decodeUint64(success, r);
    }

    /// @notice Oracle price of perp `index`, scaled by `10^(6 - szDecimals)`.
    function oraclePx(uint32 index) internal view returns (uint64 px) {
        bool ok;
        (ok, px) = tryOraclePx(index);
        if (!ok) revert PrecompileReadFailed(ORACLE_PX);
    }

    /// @notice As `oraclePx`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryOraclePx(uint32 index) internal view returns (bool ok, uint64 px) {
        (bool success, bytes memory r) = ORACLE_PX.staticcall(abi.encode(index));
        return decodeUint64(success, r);
    }

    /// @notice Mark price of the perp with asset id `assetId`, scaled by `10^(6 - szDecimals)`.
    /// @dev Reads 0x806 with `CoreAssetIds.perpIndexOfAssetId(assetId)`.
    function markPxOfAsset(uint32 assetId) internal view returns (uint64 px) {
        return markPx(CoreAssetIds.perpIndexOfAssetId(assetId));
    }

    /// @notice Oracle price of the perp with asset id `assetId`, scaled by `10^(6 - szDecimals)`.
    /// @dev Reads 0x807 with `CoreAssetIds.perpIndexOfAssetId(assetId)`.
    function oraclePxOfAsset(uint32 assetId) internal view returns (uint64 px) {
        return oraclePx(CoreAssetIds.perpIndexOfAssetId(assetId));
    }

    /// @notice Spot price of spot market `index`, scaled by `10^(8 - base token szDecimals)`.
    /// @dev `index` is the spot market index (not the token index and not `10000 + index`). The
    ///      reference file states that it also accepts the encoded outcome asset id.
    function spotPx(uint32 index) internal view returns (uint64 px) {
        bool ok;
        (ok, px) = trySpotPx(index);
        if (!ok) revert PrecompileReadFailed(SPOT_PX);
    }

    /// @notice As `spotPx`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function trySpotPx(uint32 index) internal view returns (bool ok, uint64 px) {
        (bool success, bytes memory r) = SPOT_PX.staticcall(abi.encode(index));
        return decodeUint64(success, r);
    }

    // ---------------------------------------------------------------------
    // 0x809 L1 block number
    // ---------------------------------------------------------------------

    /// @notice HyperCore (L1) block number at the time the EVM block was constructed.
    function l1BlockNumber() internal view returns (uint64 number) {
        bool ok;
        (ok, number) = tryL1BlockNumber();
        if (!ok) revert PrecompileReadFailed(L1_BLOCK_NUMBER);
    }

    /// @notice As `l1BlockNumber`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryL1BlockNumber() internal view returns (bool ok, uint64 number) {
        (bool success, bytes memory r) = L1_BLOCK_NUMBER.staticcall("");
        return decodeUint64(success, r);
    }

    // ---------------------------------------------------------------------
    // 0x80a Perp asset info / 0x80b Spot info / 0x80c Token info / 0x80d Token supply
    // (variable-size responses)
    // ---------------------------------------------------------------------

    /// @notice Static information about perp `perp`.
    /// @dev See `delegations` for the failure behaviour of variable-size responses.
    function perpAssetInfo(uint32 perp) internal view returns (PerpAssetInfo memory) {
        return abi.decode(_readDynamic(PERP_ASSET_INFO, abi.encode(perp)), (PerpAssetInfo));
    }

    /// @notice Static information about the perp with asset id `assetId` (the id used in orders).
    /// @dev Reads 0x80a with `CoreAssetIds.perpIndexOfAssetId(assetId)`.
    function perpAssetInfoOfAsset(uint32 assetId) internal view returns (PerpAssetInfo memory) {
        return perpAssetInfo(CoreAssetIds.perpIndexOfAssetId(assetId));
    }

    /// @notice Static information about spot market `spot`.
    function spotInfo(uint32 spot) internal view returns (SpotInfo memory) {
        return abi.decode(_readDynamic(SPOT_INFO, abi.encode(spot)), (SpotInfo));
    }

    /// @notice Static information about token `token`.
    function tokenInfo(uint32 token) internal view returns (TokenInfo memory) {
        return abi.decode(_readDynamic(TOKEN_INFO, abi.encode(token)), (TokenInfo));
    }

    /// @notice Supply information about token `token`.
    function tokenSupply(uint32 token) internal view returns (TokenSupply memory) {
        return abi.decode(_readDynamic(TOKEN_SUPPLY, abi.encode(token)), (TokenSupply));
    }

    // ---------------------------------------------------------------------
    // 0x80e Best bid and offer
    // ---------------------------------------------------------------------

    /// @notice Best bid and ask of `asset`.
    function bbo(uint32 asset) internal view returns (Bbo memory b) {
        bool ok;
        (ok, b) = tryBbo(asset);
        if (!ok) revert PrecompileReadFailed(BBO);
    }

    /// @notice As `bbo`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryBbo(uint32 asset) internal view returns (bool ok, Bbo memory b) {
        (bool success, bytes memory r) = BBO.staticcall(abi.encode(asset));
        return decodeBbo(success, r);
    }

    /// @notice Decodes a response of precompile 0x80e (64 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeBbo(bool success, bytes memory r) internal pure returns (bool ok, Bbo memory b) {
        if (!success || !_allU64(r, 2)) return (false, b);
        return (true, abi.decode(r, (Bbo)));
    }

    // ---------------------------------------------------------------------
    // 0x80f Account margin summary
    // ---------------------------------------------------------------------

    /// @notice Margin summary of `user` on perp dex `perpDexIndex` (0 is the default dex).
    /// @dev Argument order is (perpDexIndex, user), as in the reference file.
    function accountMarginSummary(uint32 perpDexIndex, address user)
        internal
        view
        returns (AccountMarginSummary memory s)
    {
        bool ok;
        (ok, s) = tryAccountMarginSummary(perpDexIndex, user);
        if (!ok) revert PrecompileReadFailed(ACCOUNT_MARGIN_SUMMARY);
    }

    /// @notice As `accountMarginSummary`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryAccountMarginSummary(uint32 perpDexIndex, address user)
        internal
        view
        returns (bool ok, AccountMarginSummary memory s)
    {
        (bool success, bytes memory r) = ACCOUNT_MARGIN_SUMMARY.staticcall(abi.encode(perpDexIndex, user));
        return decodeAccountMarginSummary(success, r);
    }

    /// @notice Decodes a response of precompile 0x80f (128 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeAccountMarginSummary(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, AccountMarginSummary memory s)
    {
        if (!success || r.length != 128) return (false, s);
        if (!_i64(r, 0) || !_u(r, 1, 64) || !_u(r, 2, 64) || !_i64(r, 3)) return (false, s);
        return (true, abi.decode(r, (AccountMarginSummary)));
    }

    // ---------------------------------------------------------------------
    // 0x810 Core user exists
    // ---------------------------------------------------------------------

    /// @notice Whether `user` exists on HyperCore.
    /// @dev An account must exist on HyperCore before the EVM block is built for its CoreWriter
    ///      actions to be accepted.
    function coreUserExists(address user) internal view returns (bool exists) {
        bool ok;
        (ok, exists) = tryCoreUserExists(user);
        if (!ok) revert PrecompileReadFailed(CORE_USER_EXISTS);
    }

    /// @notice As `coreUserExists`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryCoreUserExists(address user) internal view returns (bool ok, bool exists) {
        (bool success, bytes memory r) = CORE_USER_EXISTS.staticcall(abi.encode(user));
        return decodeBool(success, r);
    }

    // ---------------------------------------------------------------------
    // 0x811 Borrow-lend user state / 0x812 Borrow-lend reserve state
    // ---------------------------------------------------------------------

    /// @notice Borrow-lend state of `user` for `token`.
    function borrowLendUserState(address user, uint64 token)
        internal
        view
        returns (BorrowLendUserTokenState memory s)
    {
        bool ok;
        (ok, s) = tryBorrowLendUserState(user, token);
        if (!ok) revert PrecompileReadFailed(BORROW_LEND_USER_STATE);
    }

    /// @notice As `borrowLendUserState`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryBorrowLendUserState(address user, uint64 token)
        internal
        view
        returns (bool ok, BorrowLendUserTokenState memory s)
    {
        (bool success, bytes memory r) = BORROW_LEND_USER_STATE.staticcall(abi.encode(user, token));
        return decodeBorrowLendUserState(success, r);
    }

    /// @notice Decodes a response of precompile 0x811 (128 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeBorrowLendUserState(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, BorrowLendUserTokenState memory s)
    {
        if (!success || !_allU64(r, 4)) return (false, s);
        return (true, abi.decode(r, (BorrowLendUserTokenState)));
    }

    /// @notice Borrow-lend reserve state of `token`.
    function borrowLendReserveState(uint64 token) internal view returns (BorrowLendReserveState memory s) {
        bool ok;
        (ok, s) = tryBorrowLendReserveState(token);
        if (!ok) revert PrecompileReadFailed(BORROW_LEND_RESERVE_STATE);
    }

    /// @notice As `borrowLendReserveState`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryBorrowLendReserveState(uint64 token)
        internal
        view
        returns (bool ok, BorrowLendReserveState memory s)
    {
        (bool success, bytes memory r) = BORROW_LEND_RESERVE_STATE.staticcall(abi.encode(token));
        return decodeBorrowLendReserveState(success, r);
    }

    /// @notice Decodes a response of precompile 0x812 (256 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeBorrowLendReserveState(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, BorrowLendReserveState memory s)
    {
        if (!success || !_allU64(r, 8)) return (false, s);
        return (true, abi.decode(r, (BorrowLendReserveState)));
    }

    // ---------------------------------------------------------------------
    // 0x814 Outcome status
    // ---------------------------------------------------------------------

    /// @notice Status of outcome `outcome`.
    function outcomeStatus(uint32 outcome) internal view returns (OutcomeStatus memory s) {
        bool ok;
        (ok, s) = tryOutcomeStatus(outcome);
        if (!ok) revert PrecompileReadFailed(OUTCOME_STATUS);
    }

    /// @notice As `outcomeStatus`, without reverting.
    /// @return ok False when the call failed or the response is malformed; the value is then zero.
    function tryOutcomeStatus(uint32 outcome) internal view returns (bool ok, OutcomeStatus memory s) {
        (bool success, bytes memory r) = OUTCOME_STATUS.staticcall(abi.encode(outcome));
        return decodeOutcomeStatus(success, r);
    }

    /// @notice Decodes a response of precompile 0x814 (96 bytes).
    /// @param success Success flag of the call.
    /// @param r Returned bytes.
    /// @return ok True exactly when the call succeeded, `r` has exactly that length and every field fits its type.
    function decodeOutcomeStatus(bool success, bytes memory r)
        internal
        pure
        returns (bool ok, OutcomeStatus memory s)
    {
        if (!success || r.length != 96) return (false, s);
        if (!_u(r, 0, 8) || !_u(r, 1, 64) || !_u(r, 2, 32)) return (false, s);
        return (true, abi.decode(r, (OutcomeStatus)));
    }

    // ---------------------------------------------------------------------
    // Scalar decoders
    // ---------------------------------------------------------------------

    /// @notice Validates and decodes a single `uint64` response.
    function decodeUint64(bool success, bytes memory r) internal pure returns (bool ok, uint64 value) {
        if (!success || !_allU64(r, 1)) return (false, 0);
        return (true, uint64(_word(r, 0)));
    }

    /// @notice Validates and decodes a single `bool` response.
    function decodeBool(bool success, bytes memory r) internal pure returns (bool ok, bool value) {
        if (!success || r.length != 32 || !_u(r, 0, 1)) return (false, false);
        return (true, _word(r, 0) == 1);
    }

    // ---------------------------------------------------------------------
    // Internal helpers
    // ---------------------------------------------------------------------

    /// @dev Calls `precompile` and returns the response; reverts with `PrecompileReadFailed` when the
    ///      call fails or returns fewer than 64 bytes.
    function _readDynamic(address precompile, bytes memory input) private view returns (bytes memory r) {
        bool success;
        (success, r) = precompile.staticcall(input);
        if (!success || r.length < 64) revert PrecompileReadFailed(precompile);
    }

    /// @dev Reads the `index`-th 32-byte word of `r`. Caller guarantees it is in bounds.
    function _word(bytes memory r, uint256 index) private pure returns (uint256 w) {
        assembly ("memory-safe") {
            w := mload(add(add(r, 32), mul(index, 32)))
        }
    }

    /// @dev True if word `index` is an unsigned integer of at most `bits` bits.
    function _u(bytes memory r, uint256 index, uint256 bits) private pure returns (bool) {
        return _word(r, index) >> bits == 0;
    }

    /// @dev True if word `index` is a correctly sign-extended int64.
    function _i64(bytes memory r, uint256 index) private pure returns (bool) {
        int256 v = int256(_word(r, index));
        return v >= type(int64).min && v <= type(int64).max;
    }

    /// @dev True if `r` is exactly `words` words long and each word is a uint64.
    function _allU64(bytes memory r, uint256 words) private pure returns (bool) {
        if (r.length != 32 * words) return false;
        for (uint256 i = 0; i < words; i++) {
            if (!_u(r, i, 64)) return false;
        }
        return true;
    }
}
