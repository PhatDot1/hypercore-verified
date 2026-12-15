// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {CoreActionCodec as C} from "../src/CoreActionCodec.sol";
import {CoreActionSender as S} from "../src/CoreActionSender.sol";

/// @notice Sends each of the 16 documented CoreWriter actions once, with dust sizes, from one
///         account on HyperEVM **testnet** (chain id 998).
/// @dev The actions were sent one at a time with `only(uint256)` on 2026-12-15, in two sessions;
///      the transactions, the parameters used and the observed effects are recorded in
///      docs/TESTNET_RUN.md. `run()` (all 16 in one invocation) has not been used.
///
///      Key handling. The key is read from the environment variable HV_TESTNET_PRIVATE_KEY and
///      from nowhere else. It is passed to `vm.startBroadcast` and is never logged or written.
///      Do not put it in a file inside this repository.
///
///      What this can and cannot show. Each call makes CoreWriter emit a `RawAction` log; that
///      only shows the action was submitted. HyperCore processes it after the block and may
///      reject it without any trace on the EVM side. To see the effect, read the HyperCore state
///      of the account before and after with `tools/testnet_readback.py`, which uses the read
///      precompiles and the public info API. A forge script cannot do that read itself: its
///      local simulation has no HyperCore behind the precompile addresses.
///
///      Usage (after reading docs/TESTNET.md):
///
///        python tools/testnet_readback.py <account> > before.json
///        forge script script/TestnetSubmit.s.sol --rpc-url https://rpc.hyperliquid-testnet.xyz/evm \
///            --broadcast --slow --sig "run()"
///        python tools/testnet_readback.py <account> > after.json
///
///      A single action can be sent with --sig "only(uint256)" <action id>.
///
///      Every parameter has an environment override (HV_*), listed next to its default below.
///      Amount defaults are dust. Units: USD amounts are assumed to have 6 decimals and HYPE
///      and USDC wei 8 decimals on HyperCore; check them against the testnet token metadata
///      before running, the sources used for this library do not state the USD unit.
contract TestnetSubmit is Script {
    uint256 internal constant TESTNET_CHAIN_ID = 998;

    error NotTestnet(uint256 chainId);
    error UnknownAction(uint256 id);

    function _begin() internal returns (address sender) {
        if (block.chainid != TESTNET_CHAIN_ID) revert NotTestnet(block.chainid);
        uint256 key = vm.envUint("HV_TESTNET_PRIVATE_KEY");
        sender = vm.addr(key);
        vm.startBroadcast(key);
    }

    /// @notice Sends all 16 actions in an order in which earlier ones fund later ones.
    function run() external {
        address sender = _begin();
        console2.log("sender (the HyperCore account that acts):", sender);
        // Funding moves first, then actions that use the moved funds.
        _send(7, sender);
        _send(13, sender);
        _send(6, sender);
        _send(1, sender);
        _send(11, sender);
        _send(10, sender);
        _send(2, sender);
        _send(4, sender);
        _send(3, sender);
        _send(5, sender);
        _send(9, sender);
        _send(12, sender);
        _send(15, sender);
        _send(16, sender);
        _send(17, sender);
        _send(8, sender);
        vm.stopBroadcast();
    }

    /// @notice Sends one action, by documented action id.
    function only(uint256 id) external {
        address sender = _begin();
        console2.log("sender (the HyperCore account that acts):", sender);
        _send(id, sender);
        vm.stopBroadcast();
    }

    function _send(uint256 id, address sender) internal {
        console2.log("sending action id", id);
        if (id == 1) {
            // Default: a resting buy far below the market, so that it does not trade. The order
            // value must reach the exchange minimum (10 USD at the time of writing). HV_TIF is
            // the enum index (0 Alo, 1 Gtc, 2 Ioc); HV_IS_BUY and HV_REDUCE_ONLY set the flags.
            S.limitOrder({
                asset: uint32(vm.envOr("HV_PERP", uint256(0))),
                isBuy: vm.envOr("HV_IS_BUY", true),
                limitPx: uint64(vm.envOr("HV_LIMIT_PX_WIRE", uint256(1_000 * 1e8))),
                sz: uint64(vm.envOr("HV_SZ_WIRE", uint256(1e8 / 100))),
                reduceOnly: vm.envOr("HV_REDUCE_ONLY", false),
                tif: C.Tif(uint8(vm.envOr("HV_TIF", uint256(1)))),
                cloid: uint128(vm.envOr("HV_CLOID", uint256(1)))
            });
        } else if (id == 2) {
            S.vaultTransfer(
                vm.envAddress("HV_VAULT"),
                vm.envOr("HV_VAULT_IS_DEPOSIT", true),
                uint64(vm.envOr("HV_VAULT_USD", uint256(5e6)))
            );
        } else if (id == 3) {
            S.tokenDelegate(
                vm.envAddress("HV_VALIDATOR"),
                uint64(vm.envOr("HV_DELEGATE_WEI", uint256(1e6))),
                vm.envOr("HV_IS_UNDELEGATE", false)
            );
        } else if (id == 4) {
            S.stakingDeposit(uint64(vm.envOr("HV_STAKE_WEI", uint256(2e6))));
        } else if (id == 5) {
            S.stakingWithdraw(uint64(vm.envOr("HV_UNSTAKE_WEI", uint256(1e6))));
        } else if (id == 6) {
            S.spotSend(
                vm.envAddress("HV_RECIPIENT"),
                uint64(vm.envOr("HV_SPOT_TOKEN", uint256(0))),
                uint64(vm.envOr("HV_SPOT_SEND_WEI", uint256(1e8)))
            );
        } else if (id == 7) {
            // Default direction: perp to spot, so that the spot actions have a balance.
            S.usdClassTransfer(
                uint64(vm.envOr("HV_CLASS_TRANSFER_USD", uint256(5e6))), vm.envOr("HV_CLASS_TO_PERP", false)
            );
        } else if (id == 8) {
            // Only a token deployer can finalize; from any other account HyperCore is expected
            // to reject this. It is sent to exercise the encoding.
            S.finalizeEvmContract(
                uint64(vm.envOr("HV_FINALIZE_TOKEN", uint256(0))),
                C.FinalizeVariant.Create,
                uint64(vm.envOr("HV_FINALIZE_NONCE", uint256(0)))
            );
        } else if (id == 9) {
            S.addApiWallet(vm.envAddress("HV_API_WALLET"), vm.envOr("HV_API_WALLET_NAME", string("example")));
        } else if (id == 10) {
            // The order id is only known after HyperCore has processed the order. Set
            // HV_CANCEL_OID from the readback output; with the default this cancel is expected
            // to be rejected.
            S.cancelByOid(
                uint32(vm.envOr("HV_PERP", uint256(0))), uint64(vm.envOr("HV_CANCEL_OID", uint256(1)))
            );
        } else if (id == 11) {
            S.cancelByCloid(
                uint32(vm.envOr("HV_PERP", uint256(0))), uint128(vm.envOr("HV_CLOID", uint256(1)))
            );
        } else if (id == 12) {
            S.approveBuilderFee(
                uint64(vm.envOr("HV_BUILDER_FEE_RATE", uint256(1))), vm.envAddress("HV_BUILDER")
            );
        } else if (id == 13) {
            // Default: the sender's own USDC from the default perp dex to its spot balance.
            S.sendAsset({
                destination: sender,
                subAccount: address(0),
                sourceDex: uint32(vm.envOr("HV_SEND_ASSET_SOURCE_DEX", uint256(0))),
                destinationDex: uint32(vm.envOr("HV_SEND_ASSET_DEST_DEX", uint256(C.SPOT_DEX))),
                token: uint64(vm.envOr("HV_SEND_ASSET_TOKEN", uint256(0))),
                weiAmount: uint64(vm.envOr("HV_SEND_ASSET_WEI", uint256(1e8)))
            });
        } else if (id == 15) {
            // Default: supply 2.0 USDC. On 2026-12-15 a supply of 1.0 USDC into an empty position
            // had no observable effect on testnet and 2.0 had one (docs/TESTNET_RUN.md).
            S.borrowLend(
                C.BorrowLendOp(uint8(vm.envOr("HV_LEND_OP", uint256(0)))),
                uint64(vm.envOr("HV_LEND_TOKEN", uint256(0))),
                uint64(vm.envOr("HV_LEND_WEI", uint256(2e8)))
            );
        } else if (id == 16) {
            // Changes the account mode of the sender. Default: unified account.
            S.setAbstraction(sender, C.Abstraction(uint8(vm.envOr("HV_ABSTRACTION", uint256(1)))));
        } else if (id == 17) {
            uint32 outcome = uint32(vm.envOr("HV_OUTCOME", uint256(0)));
            // Default: one share. On 2026-12-15, 100000 wei was one share of the outcome tried
            // on testnet (docs/TESTNET_RUN.md); the sources do not state the unit.
            uint64 weiAmount = uint64(vm.envOr("HV_OUTCOME_WEI", uint256(1e5)));
            // HV_OUTCOME_OP: 0 splits the outcome (default), 1 merges it back.
            if (vm.envOr("HV_OUTCOME_OP", uint256(0)) == 1) S.mergeOutcome(outcome, weiAmount);
            else S.splitOutcome(outcome, weiAmount);
        } else {
            revert UnknownAction(id);
        }
    }
}
