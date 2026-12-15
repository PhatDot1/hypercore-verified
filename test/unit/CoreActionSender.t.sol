// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ICoreWriter} from "../../src/interfaces/ICoreWriter.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {CoreActionSender as S} from "../../src/CoreActionSender.sol";

/// @dev Stand-in for the CoreWriter system contract: emits the documented event.
contract MockCoreWriter is ICoreWriter {
    function sendRawAction(bytes calldata data) external {
        emit RawAction(msg.sender, data);
    }
}

/// @dev A contract that uses the sender library, as an integrating contract would.
contract SenderUser {
    function limitOrder(uint32 asset, bool isBuy, uint64 px, uint64 sz, bool ro, C.Tif tif, uint128 cloid)
        external
    {
        S.limitOrder(asset, isBuy, px, sz, ro, tif, cloid);
    }

    function vaultTransfer(address vault, bool isDeposit, uint64 usd) external {
        S.vaultTransfer(vault, isDeposit, usd);
    }

    function tokenDelegate(address validator, uint64 w, bool undelegate) external {
        S.tokenDelegate(validator, w, undelegate);
    }

    function stakingDeposit(uint64 w) external {
        S.stakingDeposit(w);
    }

    function stakingWithdraw(uint64 w) external {
        S.stakingWithdraw(w);
    }

    function spotSend(address to, uint64 token, uint64 w) external {
        S.spotSend(to, token, w);
    }

    function usdClassTransfer(uint64 ntl, bool toPerp) external {
        S.usdClassTransfer(ntl, toPerp);
    }

    function finalizeEvmContract(uint64 token, C.FinalizeVariant v, uint64 nonce) external {
        S.finalizeEvmContract(token, v, nonce);
    }

    function addApiWallet(address wallet, string memory name) external {
        S.addApiWallet(wallet, name);
    }

    function cancelByOid(uint32 asset, uint64 oid) external {
        S.cancelByOid(asset, oid);
    }

    function cancelByCloid(uint32 asset, uint128 cloid) external {
        S.cancelByCloid(asset, cloid);
    }

    function approveBuilderFee(uint64 rate, address builder) external {
        S.approveBuilderFee(rate, builder);
    }

    function dexUsdcTransfer(uint32 src, uint32 dst, uint64 usd) external {
        S.dexUsdcTransfer(src, dst, usd);
    }

    function sendAsset(address to, address sub, uint32 src, uint32 dst, uint64 token, uint64 w) external {
        S.sendAsset(to, sub, src, dst, token, w);
    }

    function borrowLend(C.BorrowLendOp op, uint64 token, uint64 w) external {
        S.borrowLend(op, token, w);
    }

    function setAbstraction(address user, C.Abstraction a) external {
        S.setAbstraction(user, a);
    }

    function splitOutcome(uint32 outcome, uint64 w) external {
        S.splitOutcome(outcome, w);
    }

    function mergeOutcome(uint32 outcome, uint64 w) external {
        S.mergeOutcome(outcome, w);
    }

    function mergeQuestion(uint32 question, uint64 w) external {
        S.mergeQuestion(question, w);
    }

    function negateOutcome(uint32 question, uint32 outcome, uint64 w) external {
        S.negateOutcome(question, outcome, w);
    }
}

/// @notice Every typed sender emits, through the CoreWriter address, exactly the bytes produced
///         by the codec, attributed to the calling contract.
contract CoreActionSenderTest is Test {
    address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;
    address internal constant ADDR = 0x1234567890AbcdEF1234567890aBcdef12345678;

    SenderUser internal user;

    function setUp() public {
        vm.etch(CORE_WRITER, address(new MockCoreWriter()).code);
        user = new SenderUser();
    }

    function _expect(bytes memory action) internal {
        vm.expectEmit(true, false, false, true, CORE_WRITER);
        emit ICoreWriter.RawAction(address(user), action);
    }

    function test_coreWriterAddress() public pure {
        assertEq(S.CORE_WRITER, CORE_WRITER);
    }

    function test_selectorAndEventMatchDeployedContract() public pure {
        // Values observed in the bytecode deployed at the CoreWriter address on mainnet
        // (see docs/SOURCES.md).
        assertEq(ICoreWriter.sendRawAction.selector, bytes4(0x17938e13));
        assertEq(
            ICoreWriter.RawAction.selector, 0x8c7f585fb295f7eb1e6aeb8fba61b23a4fe60beda405f0045073b185c74412e3
        );
    }

    function test_allSenders_emitCodecBytes() public {
        _expect(C.encodeLimitOrder(1, true, 2, 3, false, C.Tif.Alo, 4));
        user.limitOrder(1, true, 2, 3, false, C.Tif.Alo, 4);

        _expect(C.encodeVaultTransfer(ADDR, true, 5));
        user.vaultTransfer(ADDR, true, 5);

        _expect(C.encodeTokenDelegate(ADDR, 6, false));
        user.tokenDelegate(ADDR, 6, false);

        _expect(C.encodeStakingDeposit(7));
        user.stakingDeposit(7);

        _expect(C.encodeStakingWithdraw(8));
        user.stakingWithdraw(8);

        _expect(C.encodeSpotSend(ADDR, 9, 10));
        user.spotSend(ADDR, 9, 10);

        _expect(C.encodeUsdClassTransfer(11, true));
        user.usdClassTransfer(11, true);

        _expect(C.encodeFinalizeEvmContract(12, C.FinalizeVariant.FirstStorageSlot, 0));
        user.finalizeEvmContract(12, C.FinalizeVariant.FirstStorageSlot, 0);

        _expect(C.encodeAddApiWallet(ADDR, "agent"));
        user.addApiWallet(ADDR, "agent");

        _expect(C.encodeCancelByOid(13, 14));
        user.cancelByOid(13, 14);

        _expect(C.encodeCancelByCloid(15, 16));
        user.cancelByCloid(15, 16);

        _expect(C.encodeApproveBuilderFee(17, ADDR));
        user.approveBuilderFee(17, ADDR);

        _expect(C.encodeSendAsset(ADDR, address(0), C.SPOT_DEX, 0, 18, 19));
        user.sendAsset(ADDR, address(0), C.SPOT_DEX, 0, 18, 19);

        // The USDC transfer between dexes names the calling contract as source and destination.
        _expect(C.encodeSendAsset(address(user), address(0), 0, 60, 0, 30e8));
        user.dexUsdcTransfer(0, 60, 30e6);
        _expect(C.encodeSendAsset(address(user), address(0), 208, C.SPOT_DEX, 0, 5_116_000_000));
        user.dexUsdcTransfer(208, C.SPOT_DEX, 51_160_000);

        _expect(C.encodeBorrowLend(C.BorrowLendOp.Withdraw, 20, 0));
        user.borrowLend(C.BorrowLendOp.Withdraw, 20, 0);

        _expect(C.encodeSetAbstraction(ADDR, C.Abstraction.PortfolioMargin));
        user.setAbstraction(ADDR, C.Abstraction.PortfolioMargin);

        _expect(C.encodeSplitOutcome(21, 22));
        user.splitOutcome(21, 22);

        _expect(C.encodeMergeOutcome(23, 0));
        user.mergeOutcome(23, 0);

        _expect(C.encodeMergeQuestion(24, 0));
        user.mergeQuestion(24, 0);

        _expect(C.encodeNegateOutcome(25, 26, 27));
        user.negateOutcome(25, 26, 27);
    }

    function testFuzz_usdClassTransfer_emits(uint64 ntl, bool toPerp) public {
        _expect(abi.encodePacked(hex"01000007", abi.encode(ntl, toPerp)));
        user.usdClassTransfer(ntl, toPerp);
    }
}
