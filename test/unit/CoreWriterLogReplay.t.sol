// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";

/// @dev Decodes a payload with the library decoder for its action id and encodes the decoded
///      fields again with the library encoder.
contract Reencoder {
    error UnknownAction(uint8 version, uint24 actionId);

    function actionIdOf(bytes memory data) external pure returns (uint8 version, uint24 actionId) {
        return C.peekHeader(data);
    }

    function reencode(bytes memory data) external pure returns (bytes memory) {
        (uint8 version, uint24 id) = C.peekHeader(data);
        if (version != 1) revert UnknownAction(version, id);
        if (id == C.ACTION_LIMIT_ORDER) return _limitOrder(data);
        if (id == C.ACTION_VAULT_TRANSFER) {
            (address vault, bool isDeposit, uint64 usd) = C.decodeVaultTransfer(data);
            return C.encodeVaultTransfer(vault, isDeposit, usd);
        }
        if (id == C.ACTION_TOKEN_DELEGATE) {
            (address validator, uint64 weiAmount, bool isUndelegate) = C.decodeTokenDelegate(data);
            return C.encodeTokenDelegate(validator, weiAmount, isUndelegate);
        }
        if (id == C.ACTION_STAKING_DEPOSIT) return C.encodeStakingDeposit(C.decodeStakingDeposit(data));
        if (id == C.ACTION_STAKING_WITHDRAW) return C.encodeStakingWithdraw(C.decodeStakingWithdraw(data));
        if (id == C.ACTION_SPOT_SEND) {
            (address destination, uint64 token, uint64 weiAmount) = C.decodeSpotSend(data);
            return C.encodeSpotSend(destination, token, weiAmount);
        }
        if (id == C.ACTION_USD_CLASS_TRANSFER) {
            (uint64 ntl, bool toPerp) = C.decodeUsdClassTransfer(data);
            return C.encodeUsdClassTransfer(ntl, toPerp);
        }
        if (id == C.ACTION_FINALIZE_EVM_CONTRACT) {
            (uint64 token, C.FinalizeVariant variant, uint64 createNonce) = C.decodeFinalizeEvmContract(data);
            return C.encodeFinalizeEvmContract(token, variant, createNonce);
        }
        if (id == C.ACTION_ADD_API_WALLET) {
            (address wallet, string memory name) = C.decodeAddApiWallet(data);
            return C.encodeAddApiWallet(wallet, name);
        }
        if (id == C.ACTION_CANCEL_BY_OID) {
            (uint32 asset, uint64 oid) = C.decodeCancelByOid(data);
            return C.encodeCancelByOid(asset, oid);
        }
        if (id == C.ACTION_CANCEL_BY_CLOID) {
            (uint32 asset, uint128 cloid) = C.decodeCancelByCloid(data);
            return C.encodeCancelByCloid(asset, cloid);
        }
        if (id == C.ACTION_APPROVE_BUILDER_FEE) {
            (uint64 maxFeeRate, address builder) = C.decodeApproveBuilderFee(data);
            return C.encodeApproveBuilderFee(maxFeeRate, builder);
        }
        if (id == C.ACTION_SEND_ASSET) return _sendAsset(data);
        if (id == C.ACTION_BORROW_LEND) {
            (C.BorrowLendOp op, uint64 token, uint64 weiAmount) = C.decodeBorrowLend(data);
            return C.encodeBorrowLend(op, token, weiAmount);
        }
        if (id == C.ACTION_SET_ABSTRACTION) {
            (address user, C.Abstraction abstraction) = C.decodeSetAbstraction(data);
            return C.encodeSetAbstraction(user, abstraction);
        }
        if (id == C.ACTION_OUTCOME) {
            (C.OutcomeOp op, uint32 question, uint32 outcome, uint64 weiAmount) =
                C.decodeOutcomeOperation(data);
            return C.encodeOutcomeOperation(op, question, outcome, weiAmount);
        }
        revert UnknownAction(version, id);
    }

    function _limitOrder(bytes memory data) private pure returns (bytes memory) {
        (uint32 asset, bool isBuy, uint64 limitPx, uint64 sz, bool reduceOnly, C.Tif tif, uint128 cloid) =
            C.decodeLimitOrder(data);
        return C.encodeLimitOrder(asset, isBuy, limitPx, sz, reduceOnly, tif, cloid);
    }

    function _sendAsset(bytes memory data) private pure returns (bytes memory) {
        (
            address destination,
            address subAccount,
            uint32 sourceDex,
            uint32 destinationDex,
            uint64 token,
            uint64 weiAmount
        ) = C.decodeSendAsset(data);
        return C.encodeSendAsset(destination, subAccount, sourceDex, destinationDex, token, weiAmount);
    }
}

/// @notice Differential test against real chain data: payloads of `RawAction` logs emitted by the
///         CoreWriter contract on HyperEVM mainnet and testnet, sampled read-only by
///         `tools/fetch_corewriter_logs.py` and stored in `test/fixtures/`. Each payload is decoded
///         with the library decoder and encoded again; the result must equal the payload. The
///         fixtures hold 114 mainnet and 87 testnet payloads of documented actions (201) and 9
///         mainnet payloads with action id 14, which is not in the documented table and is not
///         decoded.
/// @dev A log shows that some account sent these bytes to CoreWriter. It does not show that
///      HyperCore accepted the action.
contract CoreWriterLogReplayTest is Test {
    Reencoder internal r;

    function setUp() public {
        r = new Reencoder();
    }

    /// @return total Payloads with a version-1 header of a documented action.
    /// @return ok Payloads among them that decode and re-encode to the same bytes.
    /// @return id14 Payloads with action id 14, which the documented table does not contain.
    /// @return unknown Every other payload.
    function _replay(string memory network)
        internal
        returns (uint256 total, uint256 ok, uint256 id14, uint256 unknown)
    {
        string memory json = vm.readFile(string.concat("test/fixtures/corewriter-logs-", network, ".json"));
        bytes[] memory payloads = abi.decode(vm.parseJson(json, ".samples[*].data"), (bytes[]));
        uint256[18] memory seen;
        uint256[18] memory roundTripped;
        uint256 other;
        uint256 undocumented14;
        for (uint256 i = 0; i < payloads.length; i++) {
            bytes memory p = payloads[i];
            uint256 id = 0;
            try r.actionIdOf(p) returns (uint8 version, uint24 actionId) {
                if (version == 1 && actionId >= 1 && actionId <= 17 && actionId != 14) id = actionId;
                if (version == 1 && actionId == 14) undocumented14++;
            } catch {}
            if (id == 0) {
                other++;
                continue;
            }
            seen[id]++;
            try r.reencode(p) returns (bytes memory again) {
                if (keccak256(again) == keccak256(p)) {
                    roundTripped[id]++;
                } else {
                    console2.log("re-encoding differs, sample index", i);
                }
            } catch {
                console2.log("decoder rejected, sample index", i);
            }
        }
        console2.log(network, "payloads in fixture:", payloads.length);
        for (uint256 id = 1; id <= 17; id++) {
            if (id == 14) continue;
            console2.log("  action id / sampled / round-tripped:", id, seen[id], roundTripped[id]);
            total += seen[id];
            ok += roundTripped[id];
        }
        console2.log(
            "  payloads with action id 14 (not in the documented table, not decoded):", undocumented14
        );
        console2.log(
            "  other payloads without a version-1 header of a documented action:", other - undocumented14
        );
        id14 = undocumented14;
        unknown = other - undocumented14;
    }

    function test_replay_mainnetLogs() public {
        (uint256 total, uint256 ok, uint256 id14, uint256 unknown) = _replay("mainnet");
        assertEq(total, 114, "fixture size");
        assertEq(ok, total, "a sampled payload did not round trip");
        assertEq(id14, 9, "payloads with action id 14");
        assertEq(unknown, 0, "payloads outside the documented table");
    }

    function test_replay_testnetLogs() public {
        (uint256 total, uint256 ok, uint256 id14, uint256 unknown) = _replay("testnet");
        assertEq(total, 87, "fixture size");
        assertEq(ok, total, "a sampled payload did not round trip");
        assertEq(id14, 0, "payloads with action id 14");
        assertEq(unknown, 0, "payloads outside the documented table");
    }
}
