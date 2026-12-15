// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ICoreWriter} from "./interfaces/ICoreWriter.sol";
import {CoreActionCodec} from "./CoreActionCodec.sol";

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

    /// @notice Sends an already encoded action.
    function sendRaw(bytes memory action) internal {
        ICoreWriter(CORE_WRITER).sendRawAction(action);
    }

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

    function vaultTransfer(address vault, bool isDeposit, uint64 usd) internal {
        sendRaw(CoreActionCodec.encodeVaultTransfer(vault, isDeposit, usd));
    }

    function tokenDelegate(address validator, uint64 weiAmount, bool isUndelegate) internal {
        sendRaw(CoreActionCodec.encodeTokenDelegate(validator, weiAmount, isUndelegate));
    }

    function stakingDeposit(uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeStakingDeposit(weiAmount));
    }

    function stakingWithdraw(uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeStakingWithdraw(weiAmount));
    }

    function spotSend(address destination, uint64 token, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeSpotSend(destination, token, weiAmount));
    }

    function usdClassTransfer(uint64 ntl, bool toPerp) internal {
        sendRaw(CoreActionCodec.encodeUsdClassTransfer(ntl, toPerp));
    }

    function finalizeEvmContract(uint64 token, CoreActionCodec.FinalizeVariant variant, uint64 createNonce)
        internal
    {
        sendRaw(CoreActionCodec.encodeFinalizeEvmContract(token, variant, createNonce));
    }

    function addApiWallet(address wallet, string memory name) internal {
        sendRaw(CoreActionCodec.encodeAddApiWallet(wallet, name));
    }

    function cancelByOid(uint32 asset, uint64 oid) internal {
        sendRaw(CoreActionCodec.encodeCancelByOid(asset, oid));
    }

    function cancelByCloid(uint32 asset, uint128 cloid) internal {
        sendRaw(CoreActionCodec.encodeCancelByCloid(asset, cloid));
    }

    function approveBuilderFee(uint64 maxFeeRate, address builder) internal {
        sendRaw(CoreActionCodec.encodeApproveBuilderFee(maxFeeRate, builder));
    }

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

    function borrowLend(CoreActionCodec.BorrowLendOp op, uint64 token, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeBorrowLend(op, token, weiAmount));
    }

    function setAbstraction(address user, CoreActionCodec.Abstraction abstraction) internal {
        sendRaw(CoreActionCodec.encodeSetAbstraction(user, abstraction));
    }

    function splitOutcome(uint32 outcome, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeSplitOutcome(outcome, weiAmount));
    }

    function mergeOutcome(uint32 outcome, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeMergeOutcome(outcome, weiAmount));
    }

    function mergeQuestion(uint32 question, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeMergeQuestion(question, weiAmount));
    }

    function negateOutcome(uint32 question, uint32 outcome, uint64 weiAmount) internal {
        sendRaw(CoreActionCodec.encodeNegateOutcome(question, outcome, weiAmount));
    }
}
