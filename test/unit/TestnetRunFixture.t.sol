// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";

/// @notice Offline check of the testnet runs of 2026-12-15 (docs/TESTNET_RUN.md).
/// @dev The fixture holds, for every transaction of the run, the payload of the `RawAction` log
///      read from the receipt. Each test below encodes the same action with the library encoder
///      from the parameters recorded for that step and requires equal bytes. This shows that
///      what CoreWriter emitted on chain is what the encoders produce; it says nothing about
///      what HyperCore did with it (that is in docs/TESTNET_RUN.md).
///
///      Redaction. The account that sent the transactions is withheld. In the fixture and
///      here, the sender, the spot-send recipient, the API wallet and the builder are replaced
///      by the placeholder addresses below, the client order ids by 1 to 5, the order id of the
///      cancel-by-oid step by 1 and the API wallet name by a neutral name of the same length,
///      wherever they occur, also inside the payload bytes. The
///      other bytes are as emitted. The encoders are deterministic functions of their
///      arguments, so the equality holds for the substituted values exactly when it held for
///      the real ones.
contract TestnetRunFixtureTest is Test {
    address internal constant ACCOUNT = 0x1000000000000000000000000000000000000001;
    address internal constant RECIPIENT = 0x1000000000000000000000000000000000000002;
    address internal constant API_WALLET = 0x1000000000000000000000000000000000000003;
    address internal constant VAULT = 0xa15099a30BBf2e68942d6F4c43d70D04FAEab0A0;
    address internal constant VALIDATOR = 0x946bF3135c7D15E4462b510f74B6e304AABb5B21;
    address internal constant BUILDER = 0x1000000000000000000000000000000000000004;

    string internal json;
    uint256 internal checked;

    function setUp() public {
        json = vm.readFile("test/fixtures/testnet-run-2026-12-15.json");
    }

    function _expect(string memory label, uint256 actionId, bytes memory encoded) internal {
        string memory at = string.concat(".steps[", vm.toString(checked), "]");
        assertEq(vm.parseJsonString(json, string.concat(at, ".label")), label, "step order");
        assertEq(vm.parseJsonUint(json, string.concat(at, ".actionId")), actionId, "action id");
        assertEq(vm.parseJsonAddress(json, string.concat(at, ".sender")), ACCOUNT, "RawAction sender");
        assertEq(vm.parseJsonBytes(json, string.concat(at, ".rawAction")), encoded, label);
        (uint8 version, uint24 id) = C.peekHeader(encoded);
        assertEq(version, 1);
        assertEq(id, actionId);
        checked++;
    }

    function test_emittedBytesEqualEncoderOutput() public {
        _expect(
            "01-a16-set-abstraction-disabled", 16, C.encodeSetAbstraction(ACCOUNT, C.Abstraction.Disabled)
        );
        _expect("02-a07-class-transfer-to-perp", 7, C.encodeUsdClassTransfer(50_000_000, true));
        _expect(
            "03-a13-send-asset-perp-to-spot",
            13,
            C.encodeSendAsset(ACCOUNT, address(0), 0, C.SPOT_DEX, 0, 100_000_000)
        );
        _expect("04-a06-spot-send", 6, C.encodeSpotSend(RECIPIENT, 0, 200_000_000));
        _expect(
            "05-a01-limit-order-A",
            1,
            C.encodeLimitOrder(0, true, 3_000_000_000, 40_000_000, false, C.Tif.Gtc, 1)
        );
        _expect(
            "06-a01-limit-order-B",
            1,
            C.encodeLimitOrder(0, true, 3_100_000_000, 40_000_000, false, C.Tif.Gtc, 2)
        );
        _expect("07-a11-cancel-by-cloid", 11, C.encodeCancelByCloid(0, 1));
        _expect("08-a10-cancel-by-oid", 10, C.encodeCancelByOid(0, 1));
        _expect("09-a02-vault-deposit", 2, C.encodeVaultTransfer(VAULT, true, 5_000_000));
        _expect("10-a04-staking-deposit", 4, C.encodeStakingDeposit(2_000_000));
        _expect("11-a03-token-delegate", 3, C.encodeTokenDelegate(VALIDATOR, 1_000_000, false));
        _expect("12-a05-staking-withdraw", 5, C.encodeStakingWithdraw(500_000));
        _expect("13-a09-add-api-wallet", 9, C.encodeAddApiWallet(RECIPIENT, "example"));
        _expect("14-a12-approve-builder-fee", 12, C.encodeApproveBuilderFee(1, BUILDER));
        _expect("15-a15-borrow-lend-supply", 15, C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 100_000_000));
        _expect(
            "16-a08-finalize-evm-contract", 8, C.encodeFinalizeEvmContract(0, C.FinalizeVariant.Create, 0)
        );
        _expect("17-a09-add-api-wallet-unused-address", 9, C.encodeAddApiWallet(API_WALLET, "example"));
        _tail();
        _secondSession();
        // Every step of the fixture was compared.
        assertEq(checked, vm.parseJsonUint(json, ".count"), "steps compared");
        assertEq(checked, 34);
    }

    /// @dev The outcome action (one step, 18, never reached the chain and is not in the fixture)
    ///      and the tidy-up.
    function _tail() internal {
        _expect("19-a17-outcome-split-retry", 17, C.encodeSplitOutcome(29_114, 100_000_000));
        _expect("20-a03-token-undelegate", 3, C.encodeTokenDelegate(VALIDATOR, 1_000_000, true));
        _expect("21-a05-staking-withdraw-rest", 5, C.encodeStakingWithdraw(1_500_000));
        _expect("22-a07-class-transfer-to-spot", 7, C.encodeUsdClassTransfer(44_000_000, false));
        _expect(
            "23-a16-restore-unified-account",
            16,
            C.encodeSetAbstraction(ACCOUNT, C.Abstraction.UnifiedAccount)
        );
    }

    /// @dev Second session of the same day: borrow-lend and outcome amounts, order variants.
    function _secondSession() internal {
        _expect("24-a15-supply-2usdc-unified", 15, C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 200_000_000));
        _expect("25-a17-split-10218-1e8-unified", 17, C.encodeSplitOutcome(10_218, 100_000_000));
        _expect("26-a17-split-10218-1e5", 17, C.encodeSplitOutcome(10_218, 100_000));
        _expect("27-a17-split-10218-1e2", 17, C.encodeSplitOutcome(10_218, 100));
        _expect("28-a15-supply-1usdc-unified", 15, C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 100_000_000));
        _expect("29-a15-withdraw-max", 15, C.encodeBorrowLend(C.BorrowLendOp.Withdraw, 0, 0));
        _expect(
            "30-a15-supply-1usdc-unified-empty", 15, C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 100_000_000)
        );
        _expect("31-a17-merge-10218-max", 17, C.encodeMergeOutcome(10_218, 0));
        _expect(
            "32-a01-alo-order", 1, C.encodeLimitOrder(0, true, 3_000_000_000, 40_000_000, false, C.Tif.Alo, 3)
        );
        _expect("33-a11-cancel-alo-by-cloid", 11, C.encodeCancelByCloid(0, 3));
        _expect(
            "34-a01-ioc-buy", 1, C.encodeLimitOrder(0, true, 5_800_000_000, 20_000_000, false, C.Tif.Ioc, 4)
        );
        _expect(
            "35-a01-ioc-sell-reduce-only",
            1,
            C.encodeLimitOrder(0, false, 5_200_000_000, 20_000_000, true, C.Tif.Ioc, 5)
        );
    }
}
