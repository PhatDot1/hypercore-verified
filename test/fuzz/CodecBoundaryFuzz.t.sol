// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";

/// @notice Round trips of every fixed-size action with each field drawn from the boundary values
///         of its type (0, 1, the top bit, max - 1, max) or from the fuzzer.
/// @dev Fuzz tests with inputs concentrated at the type boundaries. The same round trips are
///      checked symbolically in `test/symbolic/CodecSym.t.sol`.
contract CodecBoundaryFuzzTest is Test {
    function _edge(uint256 seed, uint256 bits) internal pure returns (uint256) {
        uint256 max = bits == 256 ? type(uint256).max : (uint256(1) << bits) - 1;
        uint256 pick = seed % 8;
        if (pick == 0) return 0;
        if (pick == 1) return 1;
        if (pick == 2) return uint256(1) << (bits - 1);
        if (pick == 3) return (uint256(1) << (bits - 1)) - 1;
        if (pick == 4) return max - 1;
        if (pick == 5) return max;
        return (seed >> 3) & max;
    }

    function _u64(uint256 seed) internal pure returns (uint64) {
        return uint64(_edge(seed, 64));
    }

    function _u32(uint256 seed) internal pure returns (uint32) {
        return uint32(_edge(seed, 32));
    }

    function _addr(uint256 seed) internal pure returns (address) {
        return address(uint160(_edge(seed, 160)));
    }

    function testFuzz_limitOrder_boundaries(uint256[4] memory s, uint8 flags) public pure {
        bytes memory e = C.encodeLimitOrder(
            _u32(s[0]),
            flags & 4 != 0,
            _u64(s[1]),
            _u64(s[2]),
            flags & 8 != 0,
            C.Tif(flags % 3),
            uint128(_edge(s[3], 128))
        );
        assertEq(e.length, 4 + 7 * 32);
        (uint32 asset, bool isBuy, uint64 px, uint64 sz, bool ro, C.Tif t, uint128 cloid) =
            C.decodeLimitOrder(e);
        assertEq(asset, _u32(s[0]));
        assertEq(isBuy, flags & 4 != 0);
        assertEq(px, _u64(s[1]));
        assertEq(sz, _u64(s[2]));
        assertEq(ro, flags & 8 != 0);
        assertEq(uint8(t), flags % 3);
        assertEq(cloid, uint128(_edge(s[3], 128)));
    }

    function testFuzz_vaultAndStaking_boundaries(uint256 a, uint256 b, bool flag) public pure {
        (address v, bool dep, uint64 usd) =
            C.decodeVaultTransfer(C.encodeVaultTransfer(_addr(a), flag, _u64(b)));
        assertTrue(v == _addr(a) && dep == flag && usd == _u64(b));
        (v, usd, dep) = C.decodeTokenDelegate(C.encodeTokenDelegate(_addr(a), _u64(b), flag));
        assertTrue(v == _addr(a) && usd == _u64(b) && dep == flag);
        assertEq(C.decodeStakingDeposit(C.encodeStakingDeposit(_u64(b))), _u64(b));
        assertEq(C.decodeStakingWithdraw(C.encodeStakingWithdraw(_u64(b))), _u64(b));
    }

    function testFuzz_spotAndClassTransfer_boundaries(uint256 a, uint256 b, uint256 c, bool flag)
        public
        pure
    {
        (address dst, uint64 token, uint64 amount) =
            C.decodeSpotSend(C.encodeSpotSend(_addr(a), _u64(b), _u64(c)));
        assertTrue(dst == _addr(a) && token == _u64(b) && amount == _u64(c));
        (uint64 ntl, bool toPerp) = C.decodeUsdClassTransfer(C.encodeUsdClassTransfer(_u64(b), flag));
        assertTrue(ntl == _u64(b) && toPerp == flag);
        (ntl, dst) = C.decodeApproveBuilderFee(C.encodeApproveBuilderFee(_u64(b), _addr(a)));
        assertTrue(ntl == _u64(b) && dst == _addr(a));
    }

    function testFuzz_cancels_boundaries(uint256 a, uint256 b, uint256 c) public pure {
        (uint32 asset, uint64 oid) = C.decodeCancelByOid(C.encodeCancelByOid(_u32(a), _u64(b)));
        assertTrue(asset == _u32(a) && oid == _u64(b));
        uint128 id = uint128(_edge(c, 128));
        if (id == 0) id = 1;
        (uint32 asset2, uint128 cloid) = C.decodeCancelByCloid(C.encodeCancelByCloid(_u32(a), id));
        assertTrue(asset2 == _u32(a) && cloid == id);
    }

    function testFuzz_sendAsset_boundaries(uint256[6] memory s) public pure {
        bytes memory enc =
            C.encodeSendAsset(_addr(s[0]), _addr(s[1]), _u32(s[2]), _u32(s[3]), _u64(s[4]), _u64(s[5]));
        assertEq(enc.length, 4 + 6 * 32);
        (address dst, address sub, uint32 src, uint32 dstDex, uint64 token, uint64 amount) =
            C.decodeSendAsset(enc);
        assertTrue(dst == _addr(s[0]) && sub == _addr(s[1]) && src == _u32(s[2]));
        assertTrue(dstDex == _u32(s[3]) && token == _u64(s[4]) && amount == _u64(s[5]));
    }

    function testFuzz_enumActions_boundaries(uint256 a, uint256 b, uint8 code) public pure {
        (uint64 token, C.FinalizeVariant v, uint64 nonce) = C.decodeFinalizeEvmContract(
            C.encodeFinalizeEvmContract(_u64(a), C.FinalizeVariant(code % 3), _u64(b))
        );
        assertTrue(token == _u64(a) && uint8(v) == code % 3 && nonce == _u64(b));
        C.BorrowLendOp o;
        (o, token, nonce) = C.decodeBorrowLend(C.encodeBorrowLend(C.BorrowLendOp(code % 2), _u64(a), _u64(b)));
        assertTrue(uint8(o) == code % 2 && token == _u64(a) && nonce == _u64(b));
        (address user, C.Abstraction m) =
            C.decodeSetAbstraction(C.encodeSetAbstraction(_addr(a), C.Abstraction(code % 3)));
        assertTrue(user == _addr(a) && uint8(m) == code % 3);
    }

    function testFuzz_outcome_boundaries(uint256 a, uint256 b, uint256 c) public pure {
        (C.OutcomeOp op, uint32 q, uint32 o, uint64 w) =
            C.decodeOutcomeOperation(C.encodeSplitOutcome(_u32(a), _u64(c)));
        assertTrue(op == C.OutcomeOp.SplitOutcome && q == 0 && o == _u32(a) && w == _u64(c));
        (op, q, o, w) = C.decodeOutcomeOperation(C.encodeMergeOutcome(_u32(a), _u64(c)));
        assertTrue(op == C.OutcomeOp.MergeOutcome && q == 0 && o == _u32(a) && w == _u64(c));
        (op, q, o, w) = C.decodeOutcomeOperation(C.encodeMergeQuestion(_u32(b), _u64(c)));
        assertTrue(op == C.OutcomeOp.MergeQuestion && q == _u32(b) && o == 0 && w == _u64(c));
        (op, q, o, w) = C.decodeOutcomeOperation(C.encodeNegateOutcome(_u32(b), _u32(a), _u64(c)));
        assertTrue(uint8(op) == 3 && q == _u32(b) && o == _u32(a) && w == _u64(c));
    }

    /// @dev `usd * 100` leaves `uint64` above this value; the encoder reverts there and not below.
    function testFuzz_dexUsdcTransfer_boundaries(uint256 a, uint256 b) public {
        uint64 usd = _u64(a);
        uint32 src = _u32(b);
        uint32 dst = src == 7 ? 8 : 7;
        if (usd == 0 || uint256(usd) * 100 > type(uint64).max) {
            vm.expectRevert();
            this.ext_dexTransfer(address(this), src, dst, usd);
        } else {
            (address to,, uint32 s, uint32 d, uint64 token, uint64 amount) =
                C.decodeSendAsset(C.encodeDexUsdcTransfer(address(this), src, dst, usd));
            assertTrue(to == address(this) && s == src && d == dst && token == 0);
            assertEq(amount, uint256(usd) * 100);
        }
    }

    function ext_dexTransfer(address account, uint32 src, uint32 dst, uint64 usd)
        external
        pure
        returns (bytes memory)
    {
        return C.encodeDexUsdcTransfer(account, src, dst, usd);
    }
}
