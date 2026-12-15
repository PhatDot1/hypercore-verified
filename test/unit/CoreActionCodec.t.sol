// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";

/// @dev Exposes the library through external functions so that reverts can be asserted.
contract CodecCaller {
    function decodeLimitOrder(bytes memory d)
        external
        pure
        returns (uint32, bool, uint64, uint64, bool, C.Tif, uint128)
    {
        return C.decodeLimitOrder(d);
    }

    function encodeDexUsdcTransfer(address a, uint32 src, uint32 dst, uint64 usd)
        external
        pure
        returns (bytes memory)
    {
        return C.encodeDexUsdcTransfer(a, src, dst, usd);
    }

    function decodeUsdClassTransfer(bytes memory d) external pure returns (uint64, bool) {
        return C.decodeUsdClassTransfer(d);
    }

    function decodeVaultTransfer(bytes memory d) external pure returns (address, bool, uint64) {
        return C.decodeVaultTransfer(d);
    }

    function decodeAddApiWallet(bytes memory d) external pure returns (address, string memory) {
        return C.decodeAddApiWallet(d);
    }

    function decodeBorrowLend(bytes memory d) external pure returns (C.BorrowLendOp, uint64, uint64) {
        return C.decodeBorrowLend(d);
    }

    function decodeSetAbstraction(bytes memory d) external pure returns (address, C.Abstraction) {
        return C.decodeSetAbstraction(d);
    }

    function decodeOutcomeOperation(bytes memory d)
        external
        pure
        returns (C.OutcomeOp, uint32, uint32, uint64)
    {
        return C.decodeOutcomeOperation(d);
    }

    function encodeOutcomeOperation(C.OutcomeOp op, uint32 q, uint32 o, uint64 w)
        external
        pure
        returns (bytes memory)
    {
        return C.encodeOutcomeOperation(op, q, o, w);
    }

    function peekHeader(bytes memory d) external pure returns (uint8, uint24) {
        return C.peekHeader(d);
    }
}

/// @notice Known-answer and rejection tests for the action codec. The expected byte strings are
///         written out by hand from the documented layout.
contract CoreActionCodecTest is Test {
    CodecCaller internal caller = new CodecCaller();

    address internal constant ADDR = 0x1234567890AbcdEF1234567890aBcdef12345678;

    function _word(uint256 v) internal pure returns (bytes memory) {
        return abi.encodePacked(v);
    }

    // -- known answers ----------------------------------------------------

    function test_limitOrder_knownAnswer() public pure {
        // Buy 1.0 of asset 0 at 50000.0, GTC, no cloid. Price and size are 10^8 times the value.
        bytes memory e = C.encodeLimitOrder(0, true, 50_000e8, 1e8, false, C.Tif.Gtc, 0);
        bytes memory expected = bytes.concat(
            hex"01000001",
            hex"0000000000000000000000000000000000000000000000000000000000000000", // asset 0
            hex"0000000000000000000000000000000000000000000000000000000000000001", // isBuy
            hex"0000000000000000000000000000000000000000000000000000048c27395000", // 5e12
            hex"0000000000000000000000000000000000000000000000000000000005f5e100", // 1e8
            hex"0000000000000000000000000000000000000000000000000000000000000000", // reduceOnly
            hex"0000000000000000000000000000000000000000000000000000000000000002", // Gtc
            hex"0000000000000000000000000000000000000000000000000000000000000000" // cloid
        );
        assertEq(e, expected);
    }

    function test_vaultTransfer_knownAnswer() public pure {
        bytes memory e = C.encodeVaultTransfer(ADDR, true, 1_000_000);
        bytes memory expected = bytes.concat(
            hex"01000002",
            hex"0000000000000000000000001234567890abcdef1234567890abcdef12345678",
            hex"0000000000000000000000000000000000000000000000000000000000000001",
            hex"00000000000000000000000000000000000000000000000000000000000f4240"
        );
        assertEq(e, expected);
    }

    function test_tokenDelegate_knownAnswer() public pure {
        bytes memory e = C.encodeTokenDelegate(ADDR, 5, true);
        assertEq(e, bytes.concat(hex"01000003", _word(uint160(ADDR)), _word(5), _word(1)));
    }

    function test_stakingDepositWithdraw_knownAnswer() public pure {
        assertEq(C.encodeStakingDeposit(7), bytes.concat(hex"01000004", _word(7)));
        assertEq(C.encodeStakingWithdraw(7), bytes.concat(hex"01000005", _word(7)));
    }

    function test_spotSend_knownAnswer() public pure {
        assertEq(
            C.encodeSpotSend(ADDR, 150, 9),
            bytes.concat(hex"01000006", _word(uint160(ADDR)), _word(150), _word(9))
        );
    }

    function test_usdClassTransfer_knownAnswer() public pure {
        bytes memory expected = bytes.concat(
            hex"01000007",
            hex"00000000000000000000000000000000000000000000000000000000000f4240",
            hex"0000000000000000000000000000000000000000000000000000000000000001"
        );
        assertEq(C.encodeUsdClassTransfer(1_000_000, true), expected);
    }

    function test_finalizeEvmContract_knownAnswer() public pure {
        assertEq(
            C.encodeFinalizeEvmContract(200, C.FinalizeVariant.Create, 3),
            bytes.concat(hex"01000008", _word(200), _word(1), _word(3))
        );
        assertEq(
            C.encodeFinalizeEvmContract(200, C.FinalizeVariant.CustomStorageSlot, 0),
            bytes.concat(hex"01000008", _word(200), _word(3), _word(0))
        );
    }

    function test_addApiWallet_knownAnswer() public pure {
        bytes memory expected = bytes.concat(
            hex"01000009",
            hex"0000000000000000000000001234567890abcdef1234567890abcdef12345678",
            hex"0000000000000000000000000000000000000000000000000000000000000040",
            hex"0000000000000000000000000000000000000000000000000000000000000003",
            hex"626f740000000000000000000000000000000000000000000000000000000000" // "bot"
        );
        assertEq(C.encodeAddApiWallet(ADDR, "bot"), expected);
        // Empty name: the wallet becomes the main API wallet.
        assertEq(
            C.encodeAddApiWallet(ADDR, ""),
            bytes.concat(hex"01000009", _word(uint160(ADDR)), _word(0x40), _word(0))
        );
    }

    function test_cancel_knownAnswers() public pure {
        assertEq(C.encodeCancelByOid(10_000, 77), bytes.concat(hex"0100000a", _word(10_000), _word(77)));
        assertEq(C.encodeCancelByCloid(10_000, 77), bytes.concat(hex"0100000b", _word(10_000), _word(77)));
    }

    function test_approveBuilderFee_knownAnswer() public pure {
        // 10 tenths of a basis point = 0.01 %.
        assertEq(
            C.encodeApproveBuilderFee(10, ADDR), bytes.concat(hex"0100000c", _word(10), _word(uint160(ADDR)))
        );
    }

    function test_sendAsset_knownAnswer() public pure {
        bytes memory e = C.encodeSendAsset(ADDR, address(0), C.SPOT_DEX, 0, 150, 1e8);
        assertEq(
            e,
            bytes.concat(
                hex"0100000d",
                _word(uint160(ADDR)),
                _word(0),
                _word(0xffffffff),
                _word(0),
                _word(150),
                _word(1e8)
            )
        );
    }

    function test_dexUsdcTransfer_knownAnswerAndReverts() public {
        // 30 USDC from the default perp dex to builder dex 60.
        assertEq(
            C.encodeDexUsdcTransfer(ADDR, 0, 60, 30e6),
            bytes.concat(
                hex"0100000d", _word(uint160(ADDR)), _word(0), _word(0), _word(60), _word(0), _word(30e8)
            )
        );
        assertEq(
            C.encodeDexUsdcTransfer(ADDR, C.SPOT_DEX, 208, 52e6),
            C.encodeSendAsset(ADDR, address(0), C.SPOT_DEX, 208, 0, 52e8)
        );
        vm.expectRevert(abi.encodeWithSelector(C.SameSourceAndDestination.selector, 60));
        caller.encodeDexUsdcTransfer(ADDR, 60, 60, 1e6);
        uint64 tooLarge = type(uint64).max / 100 + 1;
        vm.expectRevert(abi.encodeWithSelector(C.AmountTooLarge.selector, uint256(tooLarge) * 100));
        caller.encodeDexUsdcTransfer(ADDR, 0, 60, tooLarge);
        assertEq(C.encodeDexUsdcTransfer(ADDR, 0, 60, type(uint64).max / 100).length, 4 + 32 * 6);
    }

    function test_borrowLend_knownAnswer() public pure {
        assertEq(
            C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 5),
            bytes.concat(hex"0100000f", _word(0), _word(0), _word(5))
        );
        assertEq(
            C.encodeBorrowLend(C.BorrowLendOp.Withdraw, 0, 0),
            bytes.concat(hex"0100000f", _word(1), _word(0), _word(0))
        );
    }

    function test_setAbstraction_knownAnswer() public pure {
        assertEq(
            C.encodeSetAbstraction(ADDR, C.Abstraction.UnifiedAccount),
            bytes.concat(hex"01000010", _word(uint160(ADDR)), _word(2))
        );
    }

    function test_outcome_knownAnswers() public pure {
        assertEq(
            C.encodeSplitOutcome(4, 100),
            bytes.concat(hex"01000011", _word(0), _word(0), _word(4), _word(100))
        );
        assertEq(
            C.encodeMergeOutcome(4, 0), bytes.concat(hex"01000011", _word(1), _word(0), _word(4), _word(0))
        );
        assertEq(
            C.encodeMergeQuestion(9, 0), bytes.concat(hex"01000011", _word(2), _word(9), _word(0), _word(0))
        );
        assertEq(
            C.encodeNegateOutcome(9, 4, 100),
            bytes.concat(hex"01000011", _word(3), _word(9), _word(4), _word(100))
        );
    }

    // -- rejection --------------------------------------------------------

    function test_decode_rejectsWrongLength() public {
        bytes memory e = C.encodeUsdClassTransfer(1, true);
        bytes memory longer = bytes.concat(e, hex"00");
        vm.expectRevert(abi.encodeWithSelector(C.InvalidActionLength.selector, 69, 68));
        caller.decodeUsdClassTransfer(longer);

        bytes memory shorter = new bytes(67);
        vm.expectRevert(abi.encodeWithSelector(C.InvalidActionLength.selector, 67, 68));
        caller.decodeUsdClassTransfer(shorter);
    }

    function test_decode_rejectsWrongActionId() public {
        bytes memory e = C.encodeVaultTransfer(ADDR, true, 1);
        e[3] = 0x06;
        vm.expectRevert(
            abi.encodeWithSelector(C.UnexpectedActionHeader.selector, bytes4(0x01000006), bytes4(0x01000002))
        );
        caller.decodeVaultTransfer(e);
    }

    function test_decode_rejectsWrongVersion() public {
        bytes memory e = C.encodeVaultTransfer(ADDR, true, 1);
        e[0] = 0x02;
        vm.expectRevert(
            abi.encodeWithSelector(C.UnexpectedActionHeader.selector, bytes4(0x02000002), bytes4(0x01000002))
        );
        caller.decodeVaultTransfer(e);
    }

    function test_decode_rejectsDirtyBool() public {
        bytes memory e = bytes.concat(hex"01000007", _word(1), _word(2));
        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 1));
        caller.decodeUsdClassTransfer(e);
    }

    function test_decode_rejectsOversizedUint64() public {
        bytes memory e = bytes.concat(hex"01000007", _word(uint256(type(uint64).max) + 1), _word(1));
        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 0));
        caller.decodeUsdClassTransfer(e);
    }

    function test_decode_rejectsUnknownTif() public {
        bytes memory e = C.encodeLimitOrder(0, true, 1, 1, false, C.Tif.Alo, 0);
        // Overwrite the tif word (field 5) with 0 and then with 4.
        e[4 + 32 * 5 + 31] = 0x00;
        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 5));
        caller.decodeLimitOrder(e);
        e[4 + 32 * 5 + 31] = 0x04;
        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 5));
        caller.decodeLimitOrder(e);
    }

    function test_decode_rejectsUnknownEnumCodes() public {
        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 0));
        caller.decodeBorrowLend(bytes.concat(hex"0100000f", _word(2), _word(0), _word(0)));

        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 1));
        caller.decodeSetAbstraction(bytes.concat(hex"01000010", _word(1), _word(0)));

        vm.expectRevert(abi.encodeWithSelector(C.FieldOutOfRange.selector, 0));
        caller.decodeOutcomeOperation(bytes.concat(hex"01000011", _word(4), _word(0), _word(0), _word(0)));
    }

    function test_outcome_rejectsNonZeroUnusedFields() public {
        vm.expectRevert(abi.encodeWithSelector(C.NonZeroUnusedField.selector, 1));
        caller.encodeOutcomeOperation(C.OutcomeOp.SplitOutcome, 1, 2, 3);
        vm.expectRevert(abi.encodeWithSelector(C.NonZeroUnusedField.selector, 1));
        caller.encodeOutcomeOperation(C.OutcomeOp.MergeOutcome, 1, 2, 3);
        vm.expectRevert(abi.encodeWithSelector(C.NonZeroUnusedField.selector, 2));
        caller.encodeOutcomeOperation(C.OutcomeOp.MergeQuestion, 1, 2, 3);
        // NegateOutcome uses both fields.
        caller.encodeOutcomeOperation(C.OutcomeOp.NegateOutcome, 1, 2, 3);

        vm.expectRevert(abi.encodeWithSelector(C.NonZeroUnusedField.selector, 1));
        caller.decodeOutcomeOperation(bytes.concat(hex"01000011", _word(0), _word(1), _word(2), _word(3)));
    }

    function test_addApiWallet_rejectsNonCanonical() public {
        // Non-zero padding after a 3-byte name.
        bytes memory dirty = bytes.concat(
            hex"01000009",
            _word(uint160(ADDR)),
            _word(0x40),
            _word(3),
            hex"626f740000000000000000000000000000000000000000000000000000000001"
        );
        vm.expectRevert(C.NonCanonicalString.selector);
        caller.decodeAddApiWallet(dirty);

        // Offset other than 0x40.
        bytes memory badOffset = bytes.concat(hex"01000009", _word(uint160(ADDR)), _word(0x60), _word(0));
        vm.expectRevert(C.NonCanonicalString.selector);
        caller.decodeAddApiWallet(badOffset);

        // Declared length longer than the data.
        bytes memory badLength =
            bytes.concat(hex"01000009", _word(uint160(ADDR)), _word(0x40), _word(33), _word(0));
        vm.expectRevert(abi.encodeWithSelector(C.InvalidActionLength.selector, 132, 164));
        caller.decodeAddApiWallet(badLength);

        // Trailing bytes.
        bytes memory trailing = bytes.concat(C.encodeAddApiWallet(ADDR, "bot"), _word(0));
        vm.expectRevert(abi.encodeWithSelector(C.InvalidActionLength.selector, 164, 132));
        caller.decodeAddApiWallet(trailing);
    }

    function test_peekHeader() public {
        (uint8 version, uint24 id) = caller.peekHeader(C.encodeSendAsset(ADDR, ADDR, 0, 0, 0, 0));
        assertEq(version, 1);
        assertEq(id, 13);
        vm.expectRevert(abi.encodeWithSelector(C.InvalidActionLength.selector, 3, 4));
        caller.peekHeader(hex"010000");
    }

    // -- fuzz -------------------------------------------------------------

    struct Order {
        uint32 asset;
        bool isBuy;
        uint64 px;
        uint64 sz;
        bool reduceOnly;
        uint8 tif;
        uint128 cloid;
    }

    function testFuzz_limitOrder_roundTrip(Order memory o) public pure {
        o.tif = o.tif % 3;
        bytes memory e = C.encodeLimitOrder(o.asset, o.isBuy, o.px, o.sz, o.reduceOnly, C.Tif(o.tif), o.cloid);
        assertEq(
            e,
            abi.encodePacked(
                hex"01000001", abi.encode(o.asset, o.isBuy, o.px, o.sz, o.reduceOnly, o.tif + 1, o.cloid)
            )
        );
        Order memory d;
        C.Tif t;
        (d.asset, d.isBuy, d.px, d.sz, d.reduceOnly, t, d.cloid) = C.decodeLimitOrder(e);
        d.tif = uint8(t);
        assertEq(abi.encode(d), abi.encode(o));
    }

    /// @dev Unlike the symbolic checks, this covers names of arbitrary length.
    function testFuzz_addApiWallet_roundTrip(address wallet, string memory name) public pure {
        bytes memory e = C.encodeAddApiWallet(wallet, name);
        assertEq(e, abi.encodePacked(hex"01000009", abi.encode(wallet, name)));
        (address w, string memory n) = C.decodeAddApiWallet(e);
        assertEq(w, wallet);
        assertEq(n, name);
    }

    /// @dev Arbitrary bytes: if the decoder accepts them, re-encoding reproduces them exactly.
    function testFuzz_addApiWallet_decodeIsCanonical(bytes memory data) public view {
        try caller.decodeAddApiWallet(data) returns (address w, string memory n) {
            assertEq(C.encodeAddApiWallet(w, n), data);
        } catch {}
    }

    /// @dev Mutating one byte of a valid encoding either is rejected or decodes to an action that
    ///      re-encodes to the mutated bytes.
    function testFuzz_limitOrder_mutationIsCanonicalOrRejected(
        uint64 px,
        uint64 sz,
        uint256 index,
        uint8 value
    ) public view {
        bytes memory e = C.encodeLimitOrder(3, true, px, sz, false, C.Tif.Ioc, 42);
        index = bound(index, 0, e.length - 1);
        e[index] = bytes1(value);
        try this.reencodeLimitOrder(e) returns (bytes memory again) {
            assertEq(again, e);
        } catch {}
    }

    function reencodeLimitOrder(bytes memory e) external pure returns (bytes memory) {
        (uint32 a, bool b, uint64 p, uint64 s, bool r, C.Tif t, uint128 c) = C.decodeLimitOrder(e);
        return C.encodeLimitOrder(a, b, p, s, r, t, c);
    }
}
