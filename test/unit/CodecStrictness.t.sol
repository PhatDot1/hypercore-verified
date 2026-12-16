// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";

/// @notice External wrappers, so that a revert of a decoder can be observed by the caller.
contract CodecDecoders {
    function limitOrder(bytes memory d)
        external
        pure
        returns (uint32, bool, uint64, uint64, bool, C.Tif, uint128)
    {
        return C.decodeLimitOrder(d);
    }

    function vaultTransfer(bytes memory d) external pure returns (address, bool, uint64) {
        return C.decodeVaultTransfer(d);
    }

    function tokenDelegate(bytes memory d) external pure returns (address, uint64, bool) {
        return C.decodeTokenDelegate(d);
    }

    function stakingDeposit(bytes memory d) external pure returns (uint64) {
        return C.decodeStakingDeposit(d);
    }

    function stakingWithdraw(bytes memory d) external pure returns (uint64) {
        return C.decodeStakingWithdraw(d);
    }

    function spotSend(bytes memory d) external pure returns (address, uint64, uint64) {
        return C.decodeSpotSend(d);
    }

    function usdClassTransfer(bytes memory d) external pure returns (uint64, bool) {
        return C.decodeUsdClassTransfer(d);
    }

    function finalizeEvm(bytes memory d) external pure returns (uint64, C.FinalizeVariant, uint64) {
        return C.decodeFinalizeEvmContract(d);
    }

    function addApiWallet(bytes memory d) external pure returns (address, string memory) {
        return C.decodeAddApiWallet(d);
    }

    function cancelByOid(bytes memory d) external pure returns (uint32, uint64) {
        return C.decodeCancelByOid(d);
    }

    function cancelByCloid(bytes memory d) external pure returns (uint32, uint128) {
        return C.decodeCancelByCloid(d);
    }

    function approveBuilderFee(bytes memory d) external pure returns (uint64, address) {
        return C.decodeApproveBuilderFee(d);
    }

    function sendAsset(bytes memory d)
        external
        pure
        returns (address, address, uint32, uint32, uint64, uint64)
    {
        return C.decodeSendAsset(d);
    }

    function borrowLend(bytes memory d) external pure returns (C.BorrowLendOp, uint64, uint64) {
        return C.decodeBorrowLend(d);
    }

    function setAbstraction(bytes memory d) external pure returns (address, C.Abstraction) {
        return C.decodeSetAbstraction(d);
    }

    function outcome(bytes memory d) external pure returns (C.OutcomeOp, uint32, uint32, uint64) {
        return C.decodeOutcomeOperation(d);
    }

    /// decode then allocate and hash: used to detect memory corruption by the full-word mstore.
    function addApiWalletThenAlloc(bytes memory d, uint256 fill)
        external
        pure
        returns (address w, string memory n, bytes32 guard)
    {
        (w, n) = C.decodeAddApiWallet(d);
        bytes memory after_ = new bytes(96);
        for (uint256 i = 0; i < 96; i++) {
            after_[i] = bytes1(uint8(fill));
        }
        guard = keccak256(after_);
    }
}

/// @notice Strictness of the decoders and agreement of the encoders with the documented layout
///         (version byte, 24-bit action id, ABI encoding of the documented tuple). Unit and fuzz
///         tests.
contract CodecStrictnessTest is Test {
    CodecDecoders internal ext = new CodecDecoders();

    function _all(uint256 i, bytes memory d) internal view returns (bool ok) {
        bytes memory cd;
        if (i == 0) cd = abi.encodeCall(ext.limitOrder, (d));
        if (i == 1) cd = abi.encodeCall(ext.vaultTransfer, (d));
        if (i == 2) cd = abi.encodeCall(ext.tokenDelegate, (d));
        if (i == 3) cd = abi.encodeCall(ext.stakingDeposit, (d));
        if (i == 4) cd = abi.encodeCall(ext.stakingWithdraw, (d));
        if (i == 5) cd = abi.encodeCall(ext.spotSend, (d));
        if (i == 6) cd = abi.encodeCall(ext.usdClassTransfer, (d));
        if (i == 7) cd = abi.encodeCall(ext.finalizeEvm, (d));
        if (i == 8) cd = abi.encodeCall(ext.addApiWallet, (d));
        if (i == 9) cd = abi.encodeCall(ext.cancelByOid, (d));
        if (i == 10) cd = abi.encodeCall(ext.cancelByCloid, (d));
        if (i == 11) cd = abi.encodeCall(ext.approveBuilderFee, (d));
        if (i == 12) cd = abi.encodeCall(ext.sendAsset, (d));
        if (i == 13) cd = abi.encodeCall(ext.borrowLend, (d));
        if (i == 14) cd = abi.encodeCall(ext.setAbstraction, (d));
        if (i == 15) cd = abi.encodeCall(ext.outcome, (d));
        (ok,) = address(ext).staticcall(cd);
    }

    function _samples() internal pure returns (bytes[] memory s) {
        s = new bytes[](16);
        s[0] = C.encodeLimitOrder(3, true, 5e8, 1e8, false, C.Tif.Ioc, 7);
        s[1] = C.encodeVaultTransfer(address(0xBEEF), true, 5e6);
        s[2] = C.encodeTokenDelegate(address(0xBEEF), 1e6, false);
        s[3] = C.encodeStakingDeposit(1e6);
        s[4] = C.encodeStakingWithdraw(1e6);
        s[5] = C.encodeSpotSend(address(0xBEEF), 0, 1e8);
        s[6] = C.encodeUsdClassTransfer(1e6, true);
        s[7] = C.encodeFinalizeEvmContract(5, C.FinalizeVariant.Create, 1);
        s[8] = C.encodeAddApiWallet(address(0xBEEF), "name");
        s[9] = C.encodeCancelByOid(3, 99);
        s[10] = C.encodeCancelByCloid(3, 99);
        s[11] = C.encodeApproveBuilderFee(10, address(0xBEEF));
        s[12] = C.encodeSendAsset(address(1), address(0), 0, C.SPOT_DEX, 0, 100);
        s[13] = C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 1e8);
        s[14] = C.encodeSetAbstraction(address(1), C.Abstraction.UnifiedAccount);
        s[15] = C.encodeNegateOutcome(1, 2, 3);
    }

    /// Every decoder accepts only its own action: full 16x16 cross matrix.
    function test_crossActionMatrix() public view {
        bytes[] memory s = _samples();
        for (uint256 i = 0; i < 16; i++) {
            for (uint256 j = 0; j < 16; j++) {
                assertEq(_all(i, s[j]), i == j, "cross-decoding");
            }
        }
    }

    /// Trailing bytes and truncation are rejected by every decoder.
    function testFuzz_trailingAndTruncation(uint8 which, uint16 extra, uint16 cut) public view {
        bytes[] memory s = _samples();
        uint256 i = which % 16;
        bytes memory d = s[i];
        uint256 e = bound(extra, 1, 600);
        assertFalse(_all(i, abi.encodePacked(d, new bytes(e))), "trailing accepted");
        uint256 c = bound(cut, 1, d.length);
        bytes memory t = new bytes(d.length - c);
        for (uint256 k = 0; k < t.length; k++) {
            t[k] = d[k];
        }
        assertFalse(_all(i, t), "truncated accepted");
    }

    /// Any single bit flip of a valid encoding is either rejected or decodes to something that
    ///    re-encodes to the flipped bytes (no two byte strings decode to the same fields).
    function testFuzz_bitFlip_limitOrder(
        uint256 bit,
        uint32 a,
        bool b,
        uint64 p,
        uint64 s,
        bool r,
        uint8 t,
        uint128 c
    ) public view {
        bytes memory d = C.encodeLimitOrder(a, b, p, s, r, C.Tif(t % 3), c);
        bit = bound(bit, 0, d.length * 8 - 1);
        d[bit / 8] = bytes1(uint8(d[bit / 8]) ^ uint8(1 << (bit % 8)));
        try ext.limitOrder(d) returns (
            uint32 a2, bool b2, uint64 p2, uint64 s2, bool r2, C.Tif t2, uint128 c2
        ) {
            assertEq(keccak256(C.encodeLimitOrder(a2, b2, p2, s2, r2, t2, c2)), keccak256(d));
        } catch {}
    }

    function testFuzz_bitFlip_sendAsset(
        uint256 bit,
        address a,
        address sub,
        uint32 sd,
        uint32 dd,
        uint64 t,
        uint64 w
    ) public view {
        bytes memory d = C.encodeSendAsset(a, sub, sd, dd, t, w);
        bit = bound(bit, 0, d.length * 8 - 1);
        d[bit / 8] = bytes1(uint8(d[bit / 8]) ^ uint8(1 << (bit % 8)));
        try ext.sendAsset(d) returns (
            address a2, address sub2, uint32 sd2, uint32 dd2, uint64 t2, uint64 w2
        ) {
            assertEq(keccak256(C.encodeSendAsset(a2, sub2, sd2, dd2, t2, w2)), keccak256(d));
        } catch {}
    }

    /// Differential: encoder vs an independent construction straight from the doc table
    ///    (version byte, uint24 id, abi.encode of the documented tuple).
    function testFuzz_differential(
        uint32 a,
        bool b,
        uint64 p,
        uint64 s,
        bool r,
        uint8 t,
        uint128 c,
        address x
    ) public pure {
        uint8 tif = t % 3 + 1;
        assertEq(
            C.encodeLimitOrder(a, b, p, s, r, C.Tif(tif - 1), c),
            abi.encodePacked(uint8(1), uint24(1), abi.encode(a, b, p, s, r, tif, c))
        );
        assertEq(C.encodeVaultTransfer(x, b, p), abi.encodePacked(uint8(1), uint24(2), abi.encode(x, b, p)));
        assertEq(C.encodeTokenDelegate(x, p, b), abi.encodePacked(uint8(1), uint24(3), abi.encode(x, p, b)));
        assertEq(C.encodeStakingDeposit(p), abi.encodePacked(uint8(1), uint24(4), abi.encode(p)));
        assertEq(C.encodeStakingWithdraw(p), abi.encodePacked(uint8(1), uint24(5), abi.encode(p)));
        assertEq(C.encodeSpotSend(x, p, s), abi.encodePacked(uint8(1), uint24(6), abi.encode(x, p, s)));
        assertEq(C.encodeUsdClassTransfer(p, b), abi.encodePacked(uint8(1), uint24(7), abi.encode(p, b)));
        assertEq(
            C.encodeFinalizeEvmContract(p, C.FinalizeVariant(tif - 1), s),
            abi.encodePacked(uint8(1), uint24(8), abi.encode(p, tif, s))
        );
        assertEq(C.encodeCancelByOid(a, p), abi.encodePacked(uint8(1), uint24(10), abi.encode(a, p)));
        if (c != 0) {
            assertEq(C.encodeCancelByCloid(a, c), abi.encodePacked(uint8(1), uint24(11), abi.encode(a, c)));
        }
        assertEq(C.encodeApproveBuilderFee(p, x), abi.encodePacked(uint8(1), uint24(12), abi.encode(p, x)));
        assertEq(
            C.encodeSendAsset(x, x, a, a, p, s),
            abi.encodePacked(uint8(1), uint24(13), abi.encode(x, x, a, a, p, s))
        );
        assertEq(
            C.encodeBorrowLend(C.BorrowLendOp(t % 2), p, s),
            abi.encodePacked(uint8(1), uint24(15), abi.encode(uint8(t % 2), p, s))
        );
        assertEq(
            C.encodeSetAbstraction(x, C.Abstraction(tif - 1)),
            abi.encodePacked(uint8(1), uint24(16), abi.encode(x, tif))
        );
        assertEq(
            C.encodeNegateOutcome(a, a, p),
            abi.encodePacked(uint8(1), uint24(17), abi.encode(uint8(3), a, a, p))
        );
    }

    /// Add API wallet: long names, beyond the 128 bytes of the symbolic checks; and memory safety of
    ///    the full-word mstore in the decoder.
    function testFuzz_addApiWallet_long(address w, bytes memory name, uint8 fill) public view {
        bytes memory d = C.encodeAddApiWallet(w, string(name));
        assertEq(d, abi.encodePacked(uint8(1), uint24(9), abi.encode(w, string(name))));
        (address w2, string memory n2, bytes32 guard) = ext.addApiWalletThenAlloc(d, fill);
        assertEq(w2, w);
        assertEq(bytes(n2), name);
        bytes memory expect = new bytes(96);
        for (uint256 i = 0; i < 96; i++) {
            expect[i] = bytes1(fill);
        }
        assertEq(guard, keccak256(expect));
    }

    function test_addApiWallet_sizes() public view {
        for (uint256 len = 120; len <= 1100; len += 7) {
            bytes memory name = new bytes(len);
            for (uint256 i = 0; i < len; i++) {
                name[i] = bytes1(uint8(i * 31 + 1));
            }
            (, string memory n) = ext.addApiWallet(C.encodeAddApiWallet(address(1), string(name)));
            assertEq(bytes(n), name);
        }
    }

    /// Non-canonical ABI forms of action 9.
    function test_addApiWallet_nonCanonical() public {
        bytes memory good = C.encodeAddApiWallet(address(0xBEEF), "abc");
        ext.addApiWallet(good);

        // offset word != 0x40 (valid ABI but non-canonical: offset 0x60 with a gap word)
        bytes memory alt = abi.encodePacked(
            C.header(9),
            uint256(uint160(address(0xBEEF))),
            uint256(0x60),
            uint256(0),
            uint256(3),
            bytes32("abc")
        );
        vm.expectRevert();
        ext.addApiWallet(alt);

        // dirty padding
        bytes memory dirty = bytes.concat(good);
        dirty[dirty.length - 1] = 0x01;
        vm.expectRevert(C.NonCanonicalString.selector);
        ext.addApiWallet(dirty);

        // dirty upper bits in the address word
        bytes memory da = bytes.concat(good);
        da[4] = 0x01;
        vm.expectRevert();
        ext.addApiWallet(da);

        // length words that try to overflow the padding computation
        uint256[4] memory lens = [type(uint256).max, type(uint256).max - 30, uint256(1) << 255, uint256(33)];
        for (uint256 i = 0; i < lens.length; i++) {
            bytes memory h = abi.encodePacked(
                C.header(9), uint256(uint160(address(0xBEEF))), uint256(0x40), lens[i], bytes32("abc")
            );
            vm.expectRevert();
            ext.addApiWallet(h);
        }
        // length 0 but a data word present
        bytes memory z = abi.encodePacked(
            C.header(9), uint256(uint160(address(0xBEEF))), uint256(0x40), uint256(0), bytes32(0)
        );
        vm.expectRevert();
        ext.addApiWallet(z);
    }

    /// Dirty high bits in every word of every fixed-size action are rejected.
    function test_dirtyHighBits() public view {
        bytes[] memory s = _samples();
        for (uint256 i = 0; i < 16; i++) {
            if (i == 8) continue;
            uint256 words = (s[i].length - 4) / 32;
            for (uint256 w = 0; w < words; w++) {
                bytes memory d = bytes.concat(s[i]);
                d[4 + 32 * w] = 0x80; // top bit of the word
                assertFalse(_all(i, d), "dirty high bit accepted");
            }
        }
    }

    /// Header variants: wrong version, id in the wrong byte order.
    function test_headerVariants() public view {
        bytes memory d = C.encodeUsdClassTransfer(1, true);
        bytes memory v0 = bytes.concat(d);
        v0[0] = 0x00;
        assertFalse(_all(6, v0));
        bytes memory v2 = bytes.concat(d);
        v2[0] = 0x02;
        assertFalse(_all(6, v2));
        bytes memory le = bytes.concat(d);
        le[1] = 0x07;
        le[3] = 0x00; // little-endian id
        assertFalse(_all(6, le));
    }

    /// encodeDexUsdcTransfer boundaries.
    function test_dexUsdcBoundaries() public {
        uint64 maxUsd = type(uint64).max / 100;
        bytes memory e = this.dexUsdc(address(this), 0, 1, maxUsd);
        (,,,,, uint64 w) = C.decodeSendAsset(e);
        assertEq(w, uint256(maxUsd) * 100);
        vm.expectRevert();
        this.dexUsdc(address(this), 0, 1, maxUsd + 1);
        vm.expectRevert();
        this.dexUsdc(address(this), C.SPOT_DEX, C.SPOT_DEX, 1);
        vm.expectRevert(C.ZeroAmount.selector);
        this.dexUsdc(address(this), 0, 1, 0);
    }

    function dexUsdc(address a, uint32 s, uint32 d, uint64 usd) external pure returns (bytes memory) {
        return C.encodeDexUsdcTransfer(a, s, d, usd);
    }
}

/// @notice Cancel by cloid rejects the value that means "no cloid".
contract CodecZeroCloidTest is Test {
    function test_cancelByCloid_zeroReverts() public {
        vm.expectRevert(C.ZeroCloid.selector);
        this.enc(3, 0);
        bytes memory raw = abi.encodePacked(C.header(11), abi.encode(uint32(3), uint128(0)));
        vm.expectRevert(C.ZeroCloid.selector);
        this.dec(raw);
    }

    function enc(uint32 asset, uint128 cloid) external pure returns (bytes memory) {
        return C.encodeCancelByCloid(asset, cloid);
    }

    function dec(bytes memory d) external pure returns (uint32, uint128) {
        return C.decodeCancelByCloid(d);
    }
}
