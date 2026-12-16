// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ICoreWriter} from "./interfaces/ICoreWriter.sol";
import {CoreActionCodec} from "./CoreActionCodec.sol";
import {CoreUnits} from "./CoreUnits.sol";

/// @title CoreActionSender
/// @notice Typed helpers that encode an action with `CoreActionCodec` and submit it to the
///         CoreWriter system contract.
/// @dev The action is executed on HyperCore for the calling contract (`msg.sender` as seen by
///      CoreWriter). A successful call only means the action was emitted. HyperCore may reject it
///      later, and execution is delayed by a few seconds, so callers must not assume the effect
///      has taken place. The calling account must already exist on HyperCore.
library CoreActionSender {
    /// @notice Address of the CoreWriter system contract (documented; code confirmed on mainnet).
    address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;

    /// @notice The limit price does not satisfy the tick rules of the asset.
    error InvalidLimitPx(uint64 limitPx);
    /// @notice The size is zero or not a multiple of the lot size of the asset.
    error InvalidSz(uint64 sz);

    /// @notice Sends an already encoded action.
    function sendRaw(bytes memory action) internal {
        ICoreWriter(CORE_WRITER).sendRawAction(action);
    }

    /// @notice Sends action 1, limit order. Fields as in `CoreActionCodec.encodeLimitOrder`.
    function limitOrder(
        uint32 asset,
        bool isBuy,
        uint64 limitPx,
        uint64 sz,
        bool reduceOnly,
        CoreActionCodec.Tif tif,
        uint128 cloid
    ) internal {
        sendRaw(CoreActionCodec.encodeLimitOrder(asset, isBuy, limitPx, sz, reduceOnly, tif, cloid));
    }

    /// @notice Sends action 2, vault transfer. Fields as in `CoreActionCodec.encodeVaultTransfer`.
    function vaultTransfer(address vault, bool isDeposit, uint64 usd) internal {
        sendRaw(CoreActionCodec.encodeVaultTransfer(vault, isDeposit, usd));
    }

    /// @notice Sends action 3, token delegate. Fields as in `CoreActionCodec.encodeTokenDelegate`.
    function tokenDelegate(address validator, uint64 weiAmount, bool isUndelegate) internal {
        sendRaw(CoreActionCodec.encodeTokenDelegate(validator, weiAmount, isUndelegate));
    }

    /// @notice Sends action 4, staking deposit. Fields as in `CoreActionCodec.encodeStakingDeposit`.
    function stakingDeposit(uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeStakingDeposit(weiAmount));
    }

    /// @notice Sends action 5, staking withdraw. Fields as in `CoreActionCodec.encodeStakingWithdraw`.
    function stakingWithdraw(uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeStakingWithdraw(weiAmount));
    }

    /// @notice Sends action 6, spot send. Fields as in `CoreActionCodec.encodeSpotSend`.
    function spotSend(address destination, uint64 token, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeSpotSend(destination, token, weiAmount));
    }

    /// @notice Sends action 1 after checking the price and size against the tick and lot rules
    ///         of the asset.
    /// @dev `szDecimals` and `isSpot` describe the asset and are supplied by the caller (from
    ///      `CoreRead.perpAssetInfoOfAsset`, `CoreRead.tokenInfo` or configuration); they are not
    ///      read here. Reverts with `InvalidLimitPx` unless `CoreUnits.isValidWirePx` holds and
    ///      with `InvalidSz` unless `sz` is a non-zero multiple of the lot size. Passing the
    ///      checks does not mean HyperCore accepts the order.
    function limitOrderChecked(
        uint8 szDecimals,
        bool isSpot,
        uint32 asset,
        bool isBuy,
        uint64 limitPx,
        uint64 sz,
        bool reduceOnly,
        CoreActionCodec.Tif tif,
        uint128 cloid
    ) internal {
        if (!CoreUnits.isValidWirePx(limitPx, szDecimals, isSpot)) {
            revert InvalidLimitPx(limitPx);
        }
        if (sz == 0 || !CoreUnits.isValidWireSz(sz, szDecimals)) revert InvalidSz(sz);
        limitOrder(asset, isBuy, limitPx, sz, reduceOnly, tif, cloid);
    }

    /// @notice Sends action 7, USD class transfer. Fields as in `CoreActionCodec.encodeUsdClassTransfer`.
    function usdClassTransfer(uint64 ntl, bool toPerp) internal {
        sendRaw(CoreActionCodec.encodeUsdClassTransfer(ntl, toPerp));
    }

    /// @notice Sends action 8, finalize EVM contract. Fields as in
    ///         `CoreActionCodec.encodeFinalizeEvmContract`.
    function finalizeEvmContract(uint64 token, CoreActionCodec.FinalizeVariant variant, uint64 createNonce)
        internal
    {
        sendRaw(CoreActionCodec.encodeFinalizeEvmContract(token, variant, createNonce));
    }

    /// @notice Sends action 9, add API wallet. Fields as in `CoreActionCodec.encodeAddApiWallet`.
    function addApiWallet(address wallet, string memory name) internal {
        sendRaw(CoreActionCodec.encodeAddApiWallet(wallet, name));
    }

    /// @notice Sends action 10, cancel order by oid. Fields as in `CoreActionCodec.encodeCancelByOid`.
    function cancelByOid(uint32 asset, uint64 oid) internal {
        sendRaw(CoreActionCodec.encodeCancelByOid(asset, oid));
    }

    /// @notice Sends action 11, cancel order by cloid. Fields as in `CoreActionCodec.encodeCancelByCloid`.
    function cancelByCloid(uint32 asset, uint128 cloid) internal {
        sendRaw(CoreActionCodec.encodeCancelByCloid(asset, cloid));
    }

    /// @notice Sends action 12, approve builder fee. Fields as in `CoreActionCodec.encodeApproveBuilderFee`.
    function approveBuilderFee(uint64 maxFeeRate, address builder) internal {
        sendRaw(CoreActionCodec.encodeApproveBuilderFee(maxFeeRate, builder));
    }

    /// @notice Sends action 13, send asset. Fields as in `CoreActionCodec.encodeSendAsset`.
    function sendAsset(
        address destination,
        address subAccount,
        uint32 sourceDex,
        uint32 destinationDex,
        uint64 token,
        uint64 weiAmount
    ) internal {
        sendRaw(
            CoreActionCodec.encodeSendAsset(
                destination, subAccount, sourceDex, destinationDex, token, weiAmount
            )
        );
    }

    /// @notice Moves USDC between two balances of the calling contract: the perp balance of a
    ///         dex or spot (`CoreActionCodec.SPOT_DEX`). `usd` is in perp USD units (6 decimals).
    function dexUsdcTransfer(uint32 sourceDex, uint32 destinationDex, uint64 usd) internal {
        sendRaw(CoreActionCodec.encodeDexUsdcTransfer(address(this), sourceDex, destinationDex, usd));
    }

    /// @notice Sends action 15, borrow lend operation. Fields as in `CoreActionCodec.encodeBorrowLend`.
    function borrowLend(CoreActionCodec.BorrowLendOp op, uint64 token, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeBorrowLend(op, token, weiAmount));
    }

    /// @notice Sends action 16, set abstraction. Fields as in `CoreActionCodec.encodeSetAbstraction`.
    function setAbstraction(address user, CoreActionCodec.Abstraction abstraction) internal {
        sendRaw(CoreActionCodec.encodeSetAbstraction(user, abstraction));
    }

    /// @notice Sends action 17 with the split operation. Fields as in `CoreActionCodec.encodeSplitOutcome`.
    function splitOutcome(uint32 outcome, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeSplitOutcome(outcome, weiAmount));
    }

    /// @notice Sends action 17 with the merge-outcome operation. Fields as in
    ///         `CoreActionCodec.encodeMergeOutcome`.
    function mergeOutcome(uint32 outcome, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeMergeOutcome(outcome, weiAmount));
    }

    /// @notice Sends action 17 with the merge-question operation. Fields as in
    ///         `CoreActionCodec.encodeMergeQuestion`.
    function mergeQuestion(uint32 question, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeMergeQuestion(question, weiAmount));
    }

    /// @notice Sends action 17 with the negate operation. Fields as in `CoreActionCodec.encodeNegateOutcome`.
    function negateOutcome(uint32 question, uint32 outcome, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeNegateOutcome(question, outcome, weiAmount));
    }
}
