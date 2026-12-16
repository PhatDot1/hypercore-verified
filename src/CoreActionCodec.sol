// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title CoreActionCodec
/// @notice Encoders and strict decoders for every CoreWriter action listed in the Hyperliquid
///         documentation ("Interacting with HyperCore", action table).
/// @dev Wire format, as documented:
///        byte 0       encoding version (only version 1 is supported)
///        bytes 1..3   action id, big-endian unsigned integer
///        bytes 4..    raw ABI encoding of the action fields
///
///      Decoders are strict: `decodeX(data)` succeeds only if `data` is exactly the output of the
///      matching encoder for the returned fields (correct header, exact length, every field within
///      the range of its Solidity type, enum codes within their documented set). Any other input
///      reverts with a typed error. The round-trip and exact-layout properties are checked
///      symbolically; see `proofs/PROPERTIES.md`.
library CoreActionCodec {
    // ---------------------------------------------------------------------
    // Constants
    // ---------------------------------------------------------------------

    /// @notice The only encoding version currently supported by CoreWriter.
    uint8 internal constant ENCODING_VERSION = 1;

    uint24 internal constant ACTION_LIMIT_ORDER = 1;
    uint24 internal constant ACTION_VAULT_TRANSFER = 2;
    uint24 internal constant ACTION_TOKEN_DELEGATE = 3;
    uint24 internal constant ACTION_STAKING_DEPOSIT = 4;
    uint24 internal constant ACTION_STAKING_WITHDRAW = 5;
    uint24 internal constant ACTION_SPOT_SEND = 6;
    uint24 internal constant ACTION_USD_CLASS_TRANSFER = 7;
    uint24 internal constant ACTION_FINALIZE_EVM_CONTRACT = 8;
    uint24 internal constant ACTION_ADD_API_WALLET = 9;
    uint24 internal constant ACTION_CANCEL_BY_OID = 10;
    uint24 internal constant ACTION_CANCEL_BY_CLOID = 11;
    uint24 internal constant ACTION_APPROVE_BUILDER_FEE = 12;
    uint24 internal constant ACTION_SEND_ASSET = 13;
    // Action id 14 does not appear in the documented action table and is intentionally not provided.
    uint24 internal constant ACTION_BORROW_LEND = 15;
    uint24 internal constant ACTION_SET_ABSTRACTION = 16;
    uint24 internal constant ACTION_OUTCOME = 17;

    /// @notice Cloid value meaning "no client order id" in a limit order.
    uint128 internal constant NO_CLOID = 0;

    /// @notice Value of `sourceDex` / `destinationDex` in a send-asset action that denotes spot.
    uint32 internal constant SPOT_DEX = type(uint32).max;
    /// @notice HyperCore token index of USDC, on mainnet and on testnet.
    uint64 internal constant USDC_TOKEN = 0;
    /// @notice HyperCore wei of USDC (8 decimals) per unit of perp USD (6 decimals).
    uint64 internal constant USDC_WEI_PER_PERP_USD_UNIT = 100;

    // ---------------------------------------------------------------------
    // Enumerations (the wire code of each member is given in its comment)
    // ---------------------------------------------------------------------

    /// @notice Time in force of a limit order. Wire codes: Alo = 1, Gtc = 2, Ioc = 3.
    enum Tif {
        Alo,
        Gtc,
        Ioc
    }

    /// @notice Finalize-EVM-contract variant. Wire codes: Create = 1, FirstStorageSlot = 2,
    ///         CustomStorageSlot = 3.
    enum FinalizeVariant {
        Create,
        FirstStorageSlot,
        CustomStorageSlot
    }

    /// @notice Borrow-lend operation. Wire codes: Supply = 0, Withdraw = 1.
    enum BorrowLendOp {
        Supply,
        Withdraw
    }

    /// @notice Account abstraction mode. Wire codes: Disabled = 1, UnifiedAccount = 2,
    ///         PortfolioMargin = 3.
    enum Abstraction {
        Disabled,
        UnifiedAccount,
        PortfolioMargin
    }

    /// @notice Outcome-market operation. Wire codes: SplitOutcome = 0, MergeOutcome = 1,
    ///         MergeQuestion = 2, NegateOutcome = 3.
    enum OutcomeOp {
        SplitOutcome,
        MergeOutcome,
        MergeQuestion,
        NegateOutcome
    }

    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    /// @notice The encoded action does not have the length required for its action id.
    error InvalidActionLength(uint256 actual, uint256 expected);
    /// @notice The first four bytes are not version 1 followed by the expected action id.
    error UnexpectedActionHeader(bytes4 actual, bytes4 expected);
    /// @notice The ABI word at `fieldIndex` does not fit the Solidity type or documented code set.
    error FieldOutOfRange(uint256 fieldIndex);
    /// @notice An outcome operation carries a non-zero value in a field that the operation ignores.
    error NonZeroUnusedField(uint256 fieldIndex);
    /// @notice The string of an add-API-wallet action is not in canonical ABI form.
    error NonCanonicalString();
    /// @notice Source and destination of a transfer between balances of one account are equal.
    error SameSourceAndDestination(uint32 dex);
    /// @notice The amount does not fit the 64-bit wei field after conversion.
    error AmountTooLarge(uint256 amount);
    /// @notice A cancel by cloid with cloid 0, the value that means "no cloid" in an order.
    error ZeroCloid();
    /// @notice A transfer of zero.
    error ZeroAmount();

    // ---------------------------------------------------------------------
    // Header
    // ---------------------------------------------------------------------

    /// @notice Returns the 4-byte header for `actionId`: version byte then big-endian action id.
    function header(uint24 actionId) internal pure returns (bytes4) {
        return bytes4((uint32(ENCODING_VERSION) << 24) | uint32(actionId));
    }

    /// @notice Splits the header of an encoded action into version and action id.
    /// @dev Reverts if `data` is shorter than four bytes. Does not validate the payload.
    function peekHeader(bytes memory data) internal pure returns (uint8 version, uint24 actionId) {
        if (data.length < 4) revert InvalidActionLength(data.length, 4);
        uint32 h = uint32(_header(data));
        version = uint8(h >> 24);
        actionId = uint24(h);
    }

    // ---------------------------------------------------------------------
    // 1. Limit order
    // ---------------------------------------------------------------------

    /// @notice Encodes action 1, limit order.
    /// @param asset Asset id (perp index, 10000 + spot index, or builder-deployed perp id).
    /// @param isBuy True for a buy order.
    /// @param limitPx Limit price as 10^8 times the human-readable value.
    /// @param sz Size as 10^8 times the human-readable value.
    /// @param reduceOnly True for a reduce-only order.
    /// @param tif Time in force.
    /// @param cloid Client order id; 0 means none.
    function encodeLimitOrder(
        uint32 asset,
        bool isBuy,
        uint64 limitPx,
        uint64 sz,
        bool reduceOnly,
        Tif tif,
        uint128 cloid
    ) internal pure returns (bytes memory) {
        return abi.encodePacked(
            header(ACTION_LIMIT_ORDER),
            abi.encode(asset, isBuy, limitPx, sz, reduceOnly, uint8(tif) + 1, cloid)
        );
    }

    /// @notice Decodes action 1, limit order. Strict inverse of `encodeLimitOrder`.
    function decodeLimitOrder(bytes memory data)
        internal
        pure
        returns (uint32 asset, bool isBuy, uint64 limitPx, uint64 sz, bool reduceOnly, Tif tif, uint128 cloid)
    {
        _check(data, ACTION_LIMIT_ORDER, 7);
        asset = uint32(_uint(data, 0, 32));
        isBuy = _bool(data, 1);
        limitPx = uint64(_uint(data, 2, 64));
        sz = uint64(_uint(data, 3, 64));
        reduceOnly = _bool(data, 4);
        tif = Tif(_code(data, 5, 1, 3) - 1);
        cloid = uint128(_uint(data, 6, 128));
    }

    // ---------------------------------------------------------------------
    // 2. Vault transfer
    // ---------------------------------------------------------------------

    /// @notice Encodes action 2, vault transfer.
    /// @param vault HyperCore vault address.
    /// @param isDeposit True to deposit into the vault, false to withdraw.
    /// @param usd Amount in the raw USD unit used by HyperCore.
    function encodeVaultTransfer(address vault, bool isDeposit, uint64 usd)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(header(ACTION_VAULT_TRANSFER), abi.encode(vault, isDeposit, usd));
    }

    /// @notice Decodes action 2, vault transfer. Strict inverse of `encodeVaultTransfer`.
    function decodeVaultTransfer(bytes memory data)
        internal
        pure
        returns (address vault, bool isDeposit, uint64 usd)
    {
        _check(data, ACTION_VAULT_TRANSFER, 3);
        vault = _address(data, 0);
        isDeposit = _bool(data, 1);
        usd = uint64(_uint(data, 2, 64));
    }

    // ---------------------------------------------------------------------
    // 3. Token delegate
    // ---------------------------------------------------------------------

    /// @notice Encodes action 3, token delegate.
    /// @param validator Validator address.
    /// @param weiAmount Amount in HyperCore wei of the staking token.
    /// @param isUndelegate True to undelegate, false to delegate.
    function encodeTokenDelegate(address validator, uint64 weiAmount, bool isUndelegate)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(header(ACTION_TOKEN_DELEGATE), abi.encode(validator, weiAmount, isUndelegate));
    }

    /// @notice Decodes action 3, token delegate. Strict inverse of `encodeTokenDelegate`.
    function decodeTokenDelegate(bytes memory data)
        internal
        pure
        returns (address validator, uint64 weiAmount, bool isUndelegate)
    {
        _check(data, ACTION_TOKEN_DELEGATE, 3);
        validator = _address(data, 0);
        weiAmount = uint64(_uint(data, 1, 64));
        isUndelegate = _bool(data, 2);
    }

    // ---------------------------------------------------------------------
    // 4. Staking deposit / 5. Staking withdraw
    // ---------------------------------------------------------------------

    /// @notice Encodes action 4, staking deposit.
    function encodeStakingDeposit(uint64 weiAmount) internal pure returns (bytes memory) {
        return abi.encodePacked(header(ACTION_STAKING_DEPOSIT), abi.encode(weiAmount));
    }

    /// @notice Decodes action 4, staking deposit. Strict inverse of `encodeStakingDeposit`.
    function decodeStakingDeposit(bytes memory data) internal pure returns (uint64 weiAmount) {
        _check(data, ACTION_STAKING_DEPOSIT, 1);
        weiAmount = uint64(_uint(data, 0, 64));
    }

    /// @notice Encodes action 5, staking withdraw.
    function encodeStakingWithdraw(uint64 weiAmount) internal pure returns (bytes memory) {
        return abi.encodePacked(header(ACTION_STAKING_WITHDRAW), abi.encode(weiAmount));
    }

    /// @notice Decodes action 5, staking withdraw. Strict inverse of `encodeStakingWithdraw`.
    function decodeStakingWithdraw(bytes memory data) internal pure returns (uint64 weiAmount) {
        _check(data, ACTION_STAKING_WITHDRAW, 1);
        weiAmount = uint64(_uint(data, 0, 64));
    }

    // ---------------------------------------------------------------------
    // 6. Spot send
    // ---------------------------------------------------------------------

    /// @notice Encodes action 6, spot send.
    /// @param destination Recipient on HyperCore.
    /// @param token HyperCore token index.
    /// @param weiAmount Amount in HyperCore wei of `token`.
    function encodeSpotSend(address destination, uint64 token, uint64 weiAmount)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(header(ACTION_SPOT_SEND), abi.encode(destination, token, weiAmount));
    }

    /// @notice Decodes action 6, spot send. Strict inverse of `encodeSpotSend`.
    function decodeSpotSend(bytes memory data)
        internal
        pure
        returns (address destination, uint64 token, uint64 weiAmount)
    {
        _check(data, ACTION_SPOT_SEND, 3);
        destination = _address(data, 0);
        token = uint64(_uint(data, 1, 64));
        weiAmount = uint64(_uint(data, 2, 64));
    }

    // ---------------------------------------------------------------------
    // 7. USD class transfer
    // ---------------------------------------------------------------------

    /// @notice Encodes action 7, USD class transfer between the spot and perp balances.
    /// @param ntl Notional amount in the raw USD unit used by HyperCore.
    /// @param toPerp True to move from spot to perp, false for perp to spot.
    function encodeUsdClassTransfer(uint64 ntl, bool toPerp) internal pure returns (bytes memory) {
        return abi.encodePacked(header(ACTION_USD_CLASS_TRANSFER), abi.encode(ntl, toPerp));
    }

    /// @notice Decodes action 7, USD class transfer. Strict inverse of `encodeUsdClassTransfer`.
    function decodeUsdClassTransfer(bytes memory data) internal pure returns (uint64 ntl, bool toPerp) {
        _check(data, ACTION_USD_CLASS_TRANSFER, 2);
        ntl = uint64(_uint(data, 0, 64));
        toPerp = _bool(data, 1);
    }

    // ---------------------------------------------------------------------
    // 8. Finalize EVM contract
    // ---------------------------------------------------------------------

    /// @notice Encodes action 8, finalize EVM contract.
    /// @param token HyperCore token index being linked.
    /// @param variant How the deployer is proven.
    /// @param createNonce Deployment nonce; only used by the `Create` variant.
    function encodeFinalizeEvmContract(uint64 token, FinalizeVariant variant, uint64 createNonce)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(
            header(ACTION_FINALIZE_EVM_CONTRACT), abi.encode(token, uint8(variant) + 1, createNonce)
        );
    }

    /// @notice Decodes action 8, finalize EVM contract. Strict inverse of `encodeFinalizeEvmContract`.
    function decodeFinalizeEvmContract(bytes memory data)
        internal
        pure
        returns (uint64 token, FinalizeVariant variant, uint64 createNonce)
    {
        _check(data, ACTION_FINALIZE_EVM_CONTRACT, 3);
        token = uint64(_uint(data, 0, 64));
        variant = FinalizeVariant(_code(data, 1, 1, 3) - 1);
        createNonce = uint64(_uint(data, 2, 64));
    }

    // ---------------------------------------------------------------------
    // 9. Add API wallet
    // ---------------------------------------------------------------------

    /// @notice Encodes action 9, add API wallet.
    /// @param wallet API wallet (agent) address.
    /// @param name API wallet name; an empty name makes `wallet` the main API wallet.
    function encodeAddApiWallet(address wallet, string memory name) internal pure returns (bytes memory) {
        return abi.encodePacked(header(ACTION_ADD_API_WALLET), abi.encode(wallet, name));
    }

    /// @notice Decodes action 9, add API wallet. Strict inverse of `encodeAddApiWallet`.
    /// @dev Only the canonical ABI encoding is accepted: string offset 0x40, zero padding, no
    ///      trailing bytes.
    function decodeAddApiWallet(bytes memory data)
        internal
        pure
        returns (address wallet, string memory name)
    {
        if (data.length < 4 + 96) {
            revert InvalidActionLength(data.length, 4 + 96);
        }
        _checkHeader(data, ACTION_ADD_API_WALLET);
        wallet = _address(data, 0);
        if (_word(data, 1) != 0x40) revert NonCanonicalString();
        uint256 len = _word(data, 2);
        // The length bound also rules out overflow in the padded-length computation below.
        if (len > data.length) revert NonCanonicalString();
        uint256 padded = (len + 31) & ~uint256(31);
        if (data.length != 4 + 96 + padded) revert InvalidActionLength(data.length, 4 + 96 + padded);

        bytes memory out = new bytes(len);
        for (uint256 i = 0; i < padded; i += 32) {
            uint256 w = _word(data, 3 + i / 32);
            if (i + 32 > len) {
                // Final word: bytes beyond the string length must be zero.
                uint256 used = len - i; // 1..31
                uint256 padMask = (uint256(1) << (8 * (32 - used))) - 1;
                if (w & padMask != 0) revert NonCanonicalString();
            }
            assembly ("memory-safe") {
                // `new bytes(len)` reserves whole words, so a full-word store stays inside the allocation.
                mstore(add(add(out, 32), i), w)
            }
        }
        name = string(out);
    }

    // ---------------------------------------------------------------------
    // 10. Cancel order by oid / 11. Cancel order by cloid
    // ---------------------------------------------------------------------

    /// @notice Encodes action 10, cancel order by order id.
    function encodeCancelByOid(uint32 asset, uint64 oid) internal pure returns (bytes memory) {
        return abi.encodePacked(header(ACTION_CANCEL_BY_OID), abi.encode(asset, oid));
    }

    /// @notice Decodes action 10, cancel order by order id. Strict inverse of `encodeCancelByOid`.
    function decodeCancelByOid(bytes memory data) internal pure returns (uint32 asset, uint64 oid) {
        _check(data, ACTION_CANCEL_BY_OID, 2);
        asset = uint32(_uint(data, 0, 32));
        oid = uint64(_uint(data, 1, 64));
    }

    /// @notice Encodes action 11, cancel order by client order id.
    function encodeCancelByCloid(uint32 asset, uint128 cloid) internal pure returns (bytes memory) {
        if (cloid == NO_CLOID) revert ZeroCloid();
        return abi.encodePacked(header(ACTION_CANCEL_BY_CLOID), abi.encode(asset, cloid));
    }

    /// @notice Decodes action 11, cancel order by client order id. Strict inverse of
    ///         `encodeCancelByCloid`.
    function decodeCancelByCloid(bytes memory data) internal pure returns (uint32 asset, uint128 cloid) {
        _check(data, ACTION_CANCEL_BY_CLOID, 2);
        asset = uint32(_uint(data, 0, 32));
        cloid = uint128(_uint(data, 1, 128));
        if (cloid == NO_CLOID) revert ZeroCloid();
    }

    // ---------------------------------------------------------------------
    // 12. Approve builder fee
    // ---------------------------------------------------------------------

    /// @notice Encodes action 12, approve builder fee.
    /// @param maxFeeRate Maximum fee rate in tenths of a basis point (10 approves 0.01%).
    /// @param builder Builder address.
    function encodeApproveBuilderFee(uint64 maxFeeRate, address builder)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(header(ACTION_APPROVE_BUILDER_FEE), abi.encode(maxFeeRate, builder));
    }

    /// @notice Decodes action 12, approve builder fee. Strict inverse of `encodeApproveBuilderFee`.
    function decodeApproveBuilderFee(bytes memory data)
        internal
        pure
        returns (uint64 maxFeeRate, address builder)
    {
        _check(data, ACTION_APPROVE_BUILDER_FEE, 2);
        maxFeeRate = uint64(_uint(data, 0, 64));
        builder = _address(data, 1);
    }

    // ---------------------------------------------------------------------
    // 13. Send asset
    // ---------------------------------------------------------------------

    /// @notice Encodes action 13, send asset.
    /// @param destination Recipient address.
    /// @param subAccount If not the zero address, the transfer is made from this sub-account.
    /// @param sourceDex Source perp dex index, or `SPOT_DEX` for spot.
    /// @param destinationDex Destination perp dex index, or `SPOT_DEX` for spot.
    /// @param token HyperCore token index.
    /// @param weiAmount Amount in HyperCore wei of `token`.
    function encodeSendAsset(
        address destination,
        address subAccount,
        uint32 sourceDex,
        uint32 destinationDex,
        uint64 token,
        uint64 weiAmount
    ) internal pure returns (bytes memory) {
        return abi.encodePacked(
            header(ACTION_SEND_ASSET),
            abi.encode(destination, subAccount, sourceDex, destinationDex, token, weiAmount)
        );
    }

    /// @notice Encodes action 13 as a transfer of USDC between two balances of one account: the
    ///         perp balance of a dex (default dex 0 or a builder-deployed dex), or spot
    ///         (`SPOT_DEX`). This is how margin reaches a builder-deployed dex whose collateral
    ///         is USDC when the account mode is not unified.
    /// @dev `usd` is in perp USD units (6 decimals); the wei amount is `usd * 100`, a multiple
    ///      of 100. A send-asset action whose USDC wei amount is not a multiple of 100 had no
    ///      effect on testnet (docs/BUILDER_DEX.md). Reverts if the two dexes are equal, if
    ///      `usd` is 0 or if the wei amount exceeds 64 bits.
    ///
    ///      The token is USDC. A dex whose collateral token is not USDC takes its margin from a
    ///      balance of that token: use `encodeSendAsset` with the collateral token instead
    ///      (observed on testnet, docs/CONTRACT_SENDER.md).
    /// @param account The destination field of the action. It must be the address of the
    ///        contract that will send the action: the source is always the sender, so any other
    ///        value turns the action into a transfer to another account.
    /// @param sourceDex Perp dex index the USDC leaves, or `SPOT_DEX`.
    /// @param destinationDex Perp dex index the USDC enters, or `SPOT_DEX`.
    /// @param usd Amount in perp USD units (1e6 = 1 USDC).
    function encodeDexUsdcTransfer(address account, uint32 sourceDex, uint32 destinationDex, uint64 usd)
        internal
        pure
        returns (bytes memory)
    {
        if (sourceDex == destinationDex) revert SameSourceAndDestination(sourceDex);
        if (usd == 0) revert ZeroAmount();
        uint256 weiAmount = uint256(usd) * USDC_WEI_PER_PERP_USD_UNIT;
        if (weiAmount > type(uint64).max) revert AmountTooLarge(weiAmount);
        return encodeSendAsset(account, address(0), sourceDex, destinationDex, USDC_TOKEN, uint64(weiAmount));
    }

    /// @notice Decodes action 13, send asset. Strict inverse of `encodeSendAsset`.
    function decodeSendAsset(bytes memory data)
        internal
        pure
        returns (
            address destination,
            address subAccount,
            uint32 sourceDex,
            uint32 destinationDex,
            uint64 token,
            uint64 weiAmount
        )
    {
        _check(data, ACTION_SEND_ASSET, 6);
        destination = _address(data, 0);
        subAccount = _address(data, 1);
        sourceDex = uint32(_uint(data, 2, 32));
        destinationDex = uint32(_uint(data, 3, 32));
        token = uint64(_uint(data, 4, 64));
        weiAmount = uint64(_uint(data, 5, 64));
    }

    // ---------------------------------------------------------------------
    // 15. Borrow lend operation
    // ---------------------------------------------------------------------

    /// @notice Encodes action 15, borrow-lend operation.
    /// @param op Supply or withdraw.
    /// @param token HyperCore token index.
    /// @param weiAmount Amount in HyperCore wei; 0 applies the operation maximally.
    function encodeBorrowLend(BorrowLendOp op, uint64 token, uint64 weiAmount)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(header(ACTION_BORROW_LEND), abi.encode(uint8(op), token, weiAmount));
    }

    /// @notice Decodes action 15, borrow-lend operation. Strict inverse of `encodeBorrowLend`.
    function decodeBorrowLend(bytes memory data)
        internal
        pure
        returns (BorrowLendOp op, uint64 token, uint64 weiAmount)
    {
        _check(data, ACTION_BORROW_LEND, 3);
        op = BorrowLendOp(_code(data, 0, 0, 1));
        token = uint64(_uint(data, 1, 64));
        weiAmount = uint64(_uint(data, 2, 64));
    }

    // ---------------------------------------------------------------------
    // 16. Set abstraction
    // ---------------------------------------------------------------------

    /// @notice Encodes action 16, set abstraction.
    /// @param user The master user or one of its sub-accounts.
    /// @param abstraction The abstraction mode to set.
    function encodeSetAbstraction(address user, Abstraction abstraction)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(header(ACTION_SET_ABSTRACTION), abi.encode(user, uint8(abstraction) + 1));
    }

    /// @notice Decodes action 16, set abstraction. Strict inverse of `encodeSetAbstraction`.
    function decodeSetAbstraction(bytes memory data)
        internal
        pure
        returns (address user, Abstraction abstraction)
    {
        _check(data, ACTION_SET_ABSTRACTION, 2);
        user = _address(data, 0);
        abstraction = Abstraction(_code(data, 1, 1, 3) - 1);
    }

    // ---------------------------------------------------------------------
    // 17. Outcome operation
    // ---------------------------------------------------------------------

    /// @notice Encodes action 17, outcome operation, from its four raw fields.
    /// @dev The documentation states that payloads with a non-zero unused field are dropped by
    ///      HyperCore. This function therefore reverts when `question` is non-zero for
    ///      `SplitOutcome` or `MergeOutcome`, or when `outcome` is non-zero for `MergeQuestion`.
    ///      The documentation also requires `weiAmount` to be a multiple of the outcome size;
    ///      that cannot be checked here and is the caller's responsibility.
    function encodeOutcomeOperation(OutcomeOp op, uint32 question, uint32 outcome, uint64 weiAmount)
        internal
        pure
        returns (bytes memory)
    {
        _checkOutcomeUnused(op, question, outcome);
        return abi.encodePacked(header(ACTION_OUTCOME), abi.encode(uint8(op), question, outcome, weiAmount));
    }

    /// @notice Encodes a split-outcome operation (`question` is unused and set to zero).
    function encodeSplitOutcome(uint32 outcome, uint64 weiAmount) internal pure returns (bytes memory) {
        return encodeOutcomeOperation(OutcomeOp.SplitOutcome, 0, outcome, weiAmount);
    }

    /// @notice Encodes a merge-outcome operation (`question` is unused and set to zero).
    /// @param weiAmount Amount to merge; 0 merges the maximal amount.
    function encodeMergeOutcome(uint32 outcome, uint64 weiAmount) internal pure returns (bytes memory) {
        return encodeOutcomeOperation(OutcomeOp.MergeOutcome, 0, outcome, weiAmount);
    }

    /// @notice Encodes a merge-question operation (`outcome` is unused and set to zero).
    /// @param weiAmount Amount to merge; 0 merges the maximal amount.
    function encodeMergeQuestion(uint32 question, uint64 weiAmount) internal pure returns (bytes memory) {
        return encodeOutcomeOperation(OutcomeOp.MergeQuestion, question, 0, weiAmount);
    }

    /// @notice Encodes a negate-outcome operation (uses both `question` and `outcome`).
    function encodeNegateOutcome(uint32 question, uint32 outcome, uint64 weiAmount)
        internal
        pure
        returns (bytes memory)
    {
        return encodeOutcomeOperation(OutcomeOp.NegateOutcome, question, outcome, weiAmount);
    }

    /// @notice Decodes action 17, outcome operation. Strict inverse of `encodeOutcomeOperation`,
    ///         including the rule that unused fields are zero.
    function decodeOutcomeOperation(bytes memory data)
        internal
        pure
        returns (OutcomeOp op, uint32 question, uint32 outcome, uint64 weiAmount)
    {
        _check(data, ACTION_OUTCOME, 4);
        op = OutcomeOp(_code(data, 0, 0, 3));
        question = uint32(_uint(data, 1, 32));
        outcome = uint32(_uint(data, 2, 32));
        weiAmount = uint64(_uint(data, 3, 64));
        _checkOutcomeUnused(op, question, outcome);
    }

    // ---------------------------------------------------------------------
    // Internal helpers
    // ---------------------------------------------------------------------

    /// @dev Reverts when a field that the outcome operation `op` does not use is non-zero.
    function _checkOutcomeUnused(OutcomeOp op, uint32 question, uint32 outcome) private pure {
        if (op == OutcomeOp.SplitOutcome || op == OutcomeOp.MergeOutcome) {
            if (question != 0) revert NonZeroUnusedField(1);
        } else if (op == OutcomeOp.MergeQuestion) {
            if (outcome != 0) revert NonZeroUnusedField(2);
        }
    }

    /// @dev Requires an exact length of `4 + 32 * words` and the header of `actionId`.
    function _check(bytes memory data, uint24 actionId, uint256 words) private pure {
        uint256 expected = 4 + 32 * words;
        if (data.length != expected) revert InvalidActionLength(data.length, expected);
        _checkHeader(data, actionId);
    }

    /// @dev Reverts unless `data` starts with the encoding version and the 3-byte `actionId`.
    function _checkHeader(bytes memory data, uint24 actionId) private pure {
        bytes4 actual = _header(data);
        bytes4 expected = header(actionId);
        if (actual != expected) revert UnexpectedActionHeader(actual, expected);
    }

    /// @dev Caller guarantees `data.length >= 4`.
    function _header(bytes memory data) private pure returns (bytes4 h) {
        assembly ("memory-safe") {
            h := and(mload(add(data, 32)), 0xffffffff00000000000000000000000000000000000000000000000000000000)
        }
    }

    /// @dev Reads the `index`-th 32-byte word of the payload. Caller guarantees it is in bounds.
    function _word(bytes memory data, uint256 index) private pure returns (uint256 w) {
        assembly ("memory-safe") {
            w := mload(add(add(data, 36), mul(index, 32)))
        }
    }

    /// @dev Returns argument word `index` of `data`; reverts when it does not fit in `bits` bits.
    function _uint(bytes memory data, uint256 index, uint256 bits) private pure returns (uint256 w) {
        w = _word(data, index);
        if (w >> bits != 0) revert FieldOutOfRange(index);
    }

    /// @dev Returns argument word `index` of `data` as a bool; reverts unless it is 0 or 1.
    function _bool(bytes memory data, uint256 index) private pure returns (bool) {
        return _uint(data, index, 1) == 1;
    }

    /// @dev Returns argument word `index` of `data` as an address; reverts when it exceeds 160 bits.
    function _address(bytes memory data, uint256 index) private pure returns (address) {
        return address(uint160(_uint(data, index, 160)));
    }

    /// @dev Reads a uint8 code that must lie in `[min, max]`.
    function _code(bytes memory data, uint256 index, uint256 min, uint256 max) private pure returns (uint8) {
        uint256 w = _word(data, index);
        if (w < min || w > max) revert FieldOutOfRange(index);
        return uint8(w);
    }
}
