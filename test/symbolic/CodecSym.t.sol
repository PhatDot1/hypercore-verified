// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";

/// @notice Symbolic specification of the CoreWriter action codec, checked with Halmos.
/// @dev For each action there are two checks.
///
///      `check_<action>_layout_roundTrip`: for all field values, the encoding has the documented
///      length, the documented header bytes (version 0x01, then the 3-byte big-endian action id,
///      written here as literals taken from the documentation table), each field in its own
///      32-byte ABI word in the documented order, and decoding returns the original fields.
///
///      `check_<action>_decode_isCanonical`: for all byte strings of the length of that action, if
///      the decoder accepts the input then re-encoding the decoded fields reproduces the input
///      byte for byte. Together with the round trip this shows that the decoder accepts exactly
///      the image of the encoder at that length.
contract CodecSymTest is SymTest {
    // -- helpers ----------------------------------------------------------

    /// @dev The i-th 32-byte word after the 4-byte header.
    function _w(bytes memory e, uint256 i) internal pure returns (uint256 w) {
        assembly {
            w := mload(add(add(e, 36), mul(i, 32)))
        }
    }

    function _assertHeader(bytes memory e, uint8 id, uint256 words) internal pure {
        assert(e.length == 4 + 32 * words);
        assert(e[0] == 0x01);
        assert(e[1] == 0x00);
        assert(e[2] == 0x00);
        assert(uint8(e[3]) == id);
    }

    /// @dev Byte-for-byte equality of two byte strings whose length is 4 modulo 32.
    function _assertSame(bytes memory a, bytes memory b) internal pure {
        assert(a.length == b.length);
        assert(bytes4(a) == bytes4(b));
        uint256 words = (a.length - 4) / 32;
        for (uint256 i = 0; i < words; i++) {
            assert(_w(a, i) == _w(b, i));
        }
    }

    function _u(bool b) internal pure returns (uint256) {
        return b ? 1 : 0;
    }

    function _a(address a) internal pure returns (uint256) {
        return uint256(uint160(a));
    }

    // -- 1. limit order ---------------------------------------------------

    function check_limitOrder_layout_roundTrip(
        uint32 asset,
        bool isBuy,
        uint64 limitPx,
        uint64 sz,
        bool reduceOnly,
        uint8 tif,
        uint128 cloid
    ) public pure {
        if (tif > 2) return;
        bytes memory e = C.encodeLimitOrder(asset, isBuy, limitPx, sz, reduceOnly, C.Tif(tif), cloid);
        _assertHeader(e, 1, 7);
        assert(_w(e, 0) == asset);
        assert(_w(e, 1) == _u(isBuy));
        assert(_w(e, 2) == limitPx);
        assert(_w(e, 3) == sz);
        assert(_w(e, 4) == _u(reduceOnly));
        // Documented codes: Alo = 1, Gtc = 2, Ioc = 3.
        assert(_w(e, 5) == uint256(tif) + 1);
        assert(_w(e, 6) == cloid);
        _checkLimitOrderDecode(e, asset, isBuy, limitPx, sz, reduceOnly, tif, cloid);
    }

    function _checkLimitOrderDecode(
        bytes memory e,
        uint32 asset,
        bool isBuy,
        uint64 limitPx,
        uint64 sz,
        bool reduceOnly,
        uint8 tif,
        uint128 cloid
    ) internal pure {
        (uint32 a, bool b, uint64 p, uint64 s, bool r, C.Tif t, uint128 c) = C.decodeLimitOrder(e);
        assert(a == asset && b == isBuy && p == limitPx && s == sz);
        assert(r == reduceOnly && uint8(t) == tif && c == cloid);
    }

    function check_limitOrder_tifCodes() public pure {
        assert(_w(C.encodeLimitOrder(0, true, 1, 1, false, C.Tif.Alo, 0), 5) == 1);
        assert(_w(C.encodeLimitOrder(0, true, 1, 1, false, C.Tif.Gtc, 0), 5) == 2);
        assert(_w(C.encodeLimitOrder(0, true, 1, 1, false, C.Tif.Ioc, 0), 5) == 3);
    }

    function check_limitOrder_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 7, "d");
        _assertSame(d, _reencodeLimitOrder(d));
    }

    function _reencodeLimitOrder(bytes memory d) internal pure returns (bytes memory) {
        (uint32 a, bool b, uint64 p, uint64 s, bool r, C.Tif t, uint128 c) = C.decodeLimitOrder(d);
        return C.encodeLimitOrder(a, b, p, s, r, t, c);
    }

    // -- 2. vault transfer ------------------------------------------------

    function check_vaultTransfer_layout_roundTrip(address vault, bool isDeposit, uint64 usd) public pure {
        bytes memory e = C.encodeVaultTransfer(vault, isDeposit, usd);
        _assertHeader(e, 2, 3);
        assert(_w(e, 0) == _a(vault));
        assert(_w(e, 1) == _u(isDeposit));
        assert(_w(e, 2) == usd);
        (address v, bool d, uint64 u) = C.decodeVaultTransfer(e);
        assert(v == vault && d == isDeposit && u == usd);
    }

    function check_vaultTransfer_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 3, "d");
        (address v, bool dep, uint64 u) = C.decodeVaultTransfer(d);
        _assertSame(d, C.encodeVaultTransfer(v, dep, u));
    }

    // -- 3. token delegate ------------------------------------------------

    function check_tokenDelegate_layout_roundTrip(address validator, uint64 weiAmount, bool isUndelegate)
        public
        pure
    {
        bytes memory e = C.encodeTokenDelegate(validator, weiAmount, isUndelegate);
        _assertHeader(e, 3, 3);
        assert(_w(e, 0) == _a(validator));
        assert(_w(e, 1) == weiAmount);
        assert(_w(e, 2) == _u(isUndelegate));
        (address v, uint64 w, bool u) = C.decodeTokenDelegate(e);
        assert(v == validator && w == weiAmount && u == isUndelegate);
    }

    function check_tokenDelegate_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 3, "d");
        (address v, uint64 w, bool u) = C.decodeTokenDelegate(d);
        _assertSame(d, C.encodeTokenDelegate(v, w, u));
    }

    // -- 4. staking deposit / 5. staking withdraw -------------------------

    function check_stakingDeposit_layout_roundTrip(uint64 weiAmount) public pure {
        bytes memory e = C.encodeStakingDeposit(weiAmount);
        _assertHeader(e, 4, 1);
        assert(_w(e, 0) == weiAmount);
        assert(C.decodeStakingDeposit(e) == weiAmount);
    }

    function check_stakingDeposit_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32, "d");
        _assertSame(d, C.encodeStakingDeposit(C.decodeStakingDeposit(d)));
    }

    function check_stakingWithdraw_layout_roundTrip(uint64 weiAmount) public pure {
        bytes memory e = C.encodeStakingWithdraw(weiAmount);
        _assertHeader(e, 5, 1);
        assert(_w(e, 0) == weiAmount);
        assert(C.decodeStakingWithdraw(e) == weiAmount);
    }

    function check_stakingWithdraw_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32, "d");
        _assertSame(d, C.encodeStakingWithdraw(C.decodeStakingWithdraw(d)));
    }

    // -- 6. spot send -----------------------------------------------------

    function check_spotSend_layout_roundTrip(address destination, uint64 token, uint64 weiAmount)
        public
        pure
    {
        bytes memory e = C.encodeSpotSend(destination, token, weiAmount);
        _assertHeader(e, 6, 3);
        assert(_w(e, 0) == _a(destination));
        assert(_w(e, 1) == token);
        assert(_w(e, 2) == weiAmount);
        (address d, uint64 t, uint64 w) = C.decodeSpotSend(e);
        assert(d == destination && t == token && w == weiAmount);
    }

    function check_spotSend_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 3, "d");
        (address dst, uint64 t, uint64 w) = C.decodeSpotSend(d);
        _assertSame(d, C.encodeSpotSend(dst, t, w));
    }

    // -- 7. USD class transfer --------------------------------------------

    function check_usdClassTransfer_layout_roundTrip(uint64 ntl, bool toPerp) public pure {
        bytes memory e = C.encodeUsdClassTransfer(ntl, toPerp);
        _assertHeader(e, 7, 2);
        assert(_w(e, 0) == ntl);
        assert(_w(e, 1) == _u(toPerp));
        (uint64 n, bool t) = C.decodeUsdClassTransfer(e);
        assert(n == ntl && t == toPerp);
    }

    function check_usdClassTransfer_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 2, "d");
        (uint64 n, bool t) = C.decodeUsdClassTransfer(d);
        _assertSame(d, C.encodeUsdClassTransfer(n, t));
    }

    /// @dev The construction below is the example contract from the documentation
    ///      ("Interacting with HyperCore"), reproduced as the reference for the byte layout.
    function check_usdClassTransfer_matchesDocumentationExample(uint64 ntl, bool toPerp) public pure {
        bytes memory encodedAction = abi.encode(ntl, toPerp);
        bytes memory data = new bytes(4 + encodedAction.length);
        data[0] = 0x01;
        data[1] = 0x00;
        data[2] = 0x00;
        data[3] = 0x07;
        for (uint256 i = 0; i < encodedAction.length; i++) {
            data[4 + i] = encodedAction[i];
        }
        _assertSame(data, C.encodeUsdClassTransfer(ntl, toPerp));
    }

    // -- 8. finalize EVM contract -----------------------------------------

    function check_finalizeEvmContract_layout_roundTrip(uint64 token, uint8 variant, uint64 createNonce)
        public
        pure
    {
        if (variant > 2) return;
        bytes memory e = C.encodeFinalizeEvmContract(token, C.FinalizeVariant(variant), createNonce);
        _assertHeader(e, 8, 3);
        assert(_w(e, 0) == token);
        // Documented codes: Create = 1, FirstStorageSlot = 2, CustomStorageSlot = 3.
        assert(_w(e, 1) == uint256(variant) + 1);
        assert(_w(e, 2) == createNonce);
        (uint64 t, C.FinalizeVariant v, uint64 n) = C.decodeFinalizeEvmContract(e);
        assert(t == token && uint8(v) == variant && n == createNonce);
    }

    function check_finalizeEvmContract_variantCodes() public pure {
        assert(_w(C.encodeFinalizeEvmContract(0, C.FinalizeVariant.Create, 0), 1) == 1);
        assert(_w(C.encodeFinalizeEvmContract(0, C.FinalizeVariant.FirstStorageSlot, 0), 1) == 2);
        assert(_w(C.encodeFinalizeEvmContract(0, C.FinalizeVariant.CustomStorageSlot, 0), 1) == 3);
    }

    function check_finalizeEvmContract_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 3, "d");
        (uint64 t, C.FinalizeVariant v, uint64 n) = C.decodeFinalizeEvmContract(d);
        _assertSame(d, C.encodeFinalizeEvmContract(t, v, n));
    }

    // -- 9. add API wallet (bounded string lengths) -----------------------

    /// @dev The name is a symbolic byte string of the given concrete length. Lengths checked:
    ///      0, 1, 31, 32, 33, 64 and 65 bytes (see `proofs/PROPERTIES.md`).
    function _addApiWallet_layout_roundTrip(uint256 len) internal view {
        address wallet = svm.createAddress("wallet");
        bytes memory name = svm.createBytes(len, "name");
        bytes memory e = C.encodeAddApiWallet(wallet, string(name));
        uint256 padded = ((len + 31) / 32) * 32;
        assert(e.length == 4 + 96 + padded);
        assert(e[0] == 0x01 && e[1] == 0x00 && e[2] == 0x00 && uint8(e[3]) == 9);
        assert(_w(e, 0) == _a(wallet));
        assert(_w(e, 1) == 0x40);
        assert(_w(e, 2) == len);
        for (uint256 i = 0; i < len; i++) {
            assert(e[4 + 96 + i] == name[i]);
        }
        for (uint256 i = len; i < padded; i++) {
            assert(e[4 + 96 + i] == 0);
        }
        (address w, string memory n) = C.decodeAddApiWallet(e);
        assert(w == wallet);
        assert(bytes(n).length == len);
        for (uint256 i = 0; i < len; i++) {
            assert(bytes(n)[i] == name[i]);
        }
    }

    function check_addApiWallet_layout_roundTrip_len0() public view {
        _addApiWallet_layout_roundTrip(0);
    }

    function check_addApiWallet_layout_roundTrip_len1() public view {
        _addApiWallet_layout_roundTrip(1);
    }

    function check_addApiWallet_layout_roundTrip_len31() public view {
        _addApiWallet_layout_roundTrip(31);
    }

    function check_addApiWallet_layout_roundTrip_len32() public view {
        _addApiWallet_layout_roundTrip(32);
    }

    function check_addApiWallet_layout_roundTrip_len33() public view {
        _addApiWallet_layout_roundTrip(33);
    }

    function check_addApiWallet_layout_roundTrip_len64() public view {
        _addApiWallet_layout_roundTrip(64);
    }

    function check_addApiWallet_layout_roundTrip_len65() public view {
        _addApiWallet_layout_roundTrip(65);
    }

    /// @dev Every name length from 0 to 128 bytes. The length is a symbolic argument; the check
    ///      branches on its value and runs the specification at that concrete length.
    function check_addApiWallet_layout_roundTrip_everyLengthUpTo128(uint8 len) public view {
        for (uint256 l = 0; l <= 128; l++) {
            if (len == l) {
                _addApiWallet_layout_roundTrip(l);
                return;
            }
        }
    }

    /// @dev Canonical decoding for every length word from 1 to 128 (0 is the 100-byte check).
    function check_addApiWallet_decode_isCanonical_everyLengthUpTo128(uint8 len) public view {
        for (uint256 l = 1; l <= 128; l++) {
            if (len == l) {
                _addApiWallet_decode_isCanonical(l);
                return;
            }
        }
    }

    /// @dev Fully symbolic 100-byte input (the only length at which the name can be empty): if
    ///      accepted, re-encoding reproduces it.
    function check_addApiWallet_decode_isCanonical_100bytes() public view {
        bytes memory d = svm.createBytes(4 + 96, "d");
        (address w, string memory n) = C.decodeAddApiWallet(d);
        _assertSame(d, C.encodeAddApiWallet(w, n));
    }

    /// @dev Input whose string-length word is the concrete value `len` and whose every other byte
    ///      (header, wallet word, offset word, string data and padding) is symbolic: if accepted,
    ///      re-encoding reproduces it. The length word is concrete because Halmos does not
    ///      support allocating a byte array of symbolic length.
    function _addApiWallet_decode_isCanonical(uint256 len) internal view {
        uint256 padded = ((len + 31) / 32) * 32;
        bytes memory d =
            abi.encodePacked(svm.createBytes(4 + 64, "head"), len, svm.createBytes(padded, "tail"));
        (address w, string memory n) = C.decodeAddApiWallet(d);
        _assertSame(d, C.encodeAddApiWallet(w, n));
    }

    function check_addApiWallet_decode_isCanonical_len1() public view {
        _addApiWallet_decode_isCanonical(1);
    }

    function check_addApiWallet_decode_isCanonical_len31() public view {
        _addApiWallet_decode_isCanonical(31);
    }

    function check_addApiWallet_decode_isCanonical_len32() public view {
        _addApiWallet_decode_isCanonical(32);
    }

    function check_addApiWallet_decode_isCanonical_len33() public view {
        _addApiWallet_decode_isCanonical(33);
    }

    function check_addApiWallet_decode_isCanonical_len64() public view {
        _addApiWallet_decode_isCanonical(64);
    }

    function check_addApiWallet_decode_isCanonical_len65() public view {
        _addApiWallet_decode_isCanonical(65);
    }

    // -- 10. cancel by oid / 11. cancel by cloid --------------------------

    function check_cancelByOid_layout_roundTrip(uint32 asset, uint64 oid) public pure {
        bytes memory e = C.encodeCancelByOid(asset, oid);
        _assertHeader(e, 10, 2);
        assert(_w(e, 0) == asset);
        assert(_w(e, 1) == oid);
        (uint32 a, uint64 o) = C.decodeCancelByOid(e);
        assert(a == asset && o == oid);
    }

    function check_cancelByOid_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 2, "d");
        (uint32 a, uint64 o) = C.decodeCancelByOid(d);
        _assertSame(d, C.encodeCancelByOid(a, o));
    }

    function check_cancelByCloid_layout_roundTrip(uint32 asset, uint128 cloid) public pure {
        bytes memory e = C.encodeCancelByCloid(asset, cloid);
        assert(cloid != 0);
        _assertHeader(e, 11, 2);
        assert(_w(e, 0) == asset);
        assert(_w(e, 1) == cloid);
        (uint32 a, uint128 c) = C.decodeCancelByCloid(e);
        assert(a == asset && c == cloid);
    }

    function check_cancelByCloid_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 2, "d");
        (uint32 a, uint128 c) = C.decodeCancelByCloid(d);
        _assertSame(d, C.encodeCancelByCloid(a, c));
    }

    // -- 12. approve builder fee ------------------------------------------

    function check_approveBuilderFee_layout_roundTrip(uint64 maxFeeRate, address builder) public pure {
        bytes memory e = C.encodeApproveBuilderFee(maxFeeRate, builder);
        _assertHeader(e, 12, 2);
        assert(_w(e, 0) == maxFeeRate);
        assert(_w(e, 1) == _a(builder));
        (uint64 m, address b) = C.decodeApproveBuilderFee(e);
        assert(m == maxFeeRate && b == builder);
    }

    function check_approveBuilderFee_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 2, "d");
        (uint64 m, address b) = C.decodeApproveBuilderFee(d);
        _assertSame(d, C.encodeApproveBuilderFee(m, b));
    }

    // -- 13. send asset ---------------------------------------------------

    function check_sendAsset_layout_roundTrip(
        address destination,
        address subAccount,
        uint32 sourceDex,
        uint32 destinationDex,
        uint64 token,
        uint64 weiAmount
    ) public pure {
        bytes memory e = C.encodeSendAsset(
            destination, subAccount, sourceDex, destinationDex, token, weiAmount
        );
        _assertHeader(e, 13, 6);
        assert(_w(e, 0) == _a(destination));
        assert(_w(e, 1) == _a(subAccount));
        assert(_w(e, 2) == sourceDex);
        assert(_w(e, 3) == destinationDex);
        assert(_w(e, 4) == token);
        assert(_w(e, 5) == weiAmount);
        (address d, address s, uint32 sd, uint32 dd, uint64 t, uint64 w) = C.decodeSendAsset(e);
        assert(d == destination && s == subAccount && sd == sourceDex);
        assert(dd == destinationDex && t == token && w == weiAmount);
    }

    function check_sendAsset_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 6, "d");
        _assertSame(d, _reencodeSendAsset(d));
    }

    function _reencodeSendAsset(bytes memory d) internal pure returns (bytes memory) {
        (address dst, address s, uint32 sd, uint32 dd, uint64 t, uint64 w) = C.decodeSendAsset(d);
        return C.encodeSendAsset(dst, s, sd, dd, t, w);
    }

    function ext_encodeDexUsdcTransfer(address account, uint32 sourceDex, uint32 destinationDex, uint64 usd)
        external
        pure
        returns (bytes memory)
    {
        return C.encodeDexUsdcTransfer(account, sourceDex, destinationDex, usd);
    }

    /// @dev The USDC transfer between dexes is the send-asset action from the account to
    ///      itself, no sub-account, token 0, with a wei amount of exactly `usd * 100` (so a
    ///      multiple of 100). It reverts exactly when the dexes are equal, `usd` is 0 or
    ///      `usd * 100` does not fit 64 bits.
    function check_dexUsdcTransfer(address account, uint32 sourceDex, uint32 destinationDex, uint64 usd)
        public
        view
    {
        try this.ext_encodeDexUsdcTransfer(account, sourceDex, destinationDex, usd) returns (bytes memory e) {
            assert(sourceDex != destinationDex);
            assert(usd != 0);
            assert(uint256(usd) * 100 <= type(uint64).max);
            _assertHeader(e, 13, 6);
            assert(_w(e, 0) == _a(account));
            assert(_w(e, 1) == 0);
            assert(_w(e, 2) == sourceDex);
            assert(_w(e, 3) == destinationDex);
            assert(_w(e, 4) == 0);
            assert(_w(e, 5) == uint256(usd) * 100);
            (address d, address s, uint32 sd, uint32 dd, uint64 t, uint64 w) = C.decodeSendAsset(e);
            assert(d == account && s == address(0) && sd == sourceDex && dd == destinationDex && t == 0);
            assert(uint256(w) == uint256(usd) * 100);
        } catch {
            assert(sourceDex == destinationDex || usd == 0 || uint256(usd) * 100 > type(uint64).max);
        }
    }

    /// @dev The documentation specifies uint32::MAX as the dex value that denotes spot.
    function check_sendAsset_spotDexConstant() public pure {
        assert(C.SPOT_DEX == 0xffffffff);
    }

    // -- 15. borrow lend --------------------------------------------------

    function check_borrowLend_layout_roundTrip(uint8 op, uint64 token, uint64 weiAmount) public pure {
        if (op > 1) return;
        bytes memory e = C.encodeBorrowLend(C.BorrowLendOp(op), token, weiAmount);
        _assertHeader(e, 15, 3);
        // Documented codes: Supply = 0, Withdraw = 1.
        assert(_w(e, 0) == op);
        assert(_w(e, 1) == token);
        assert(_w(e, 2) == weiAmount);
        (C.BorrowLendOp o, uint64 t, uint64 w) = C.decodeBorrowLend(e);
        assert(uint8(o) == op && t == token && w == weiAmount);
    }

    function check_borrowLend_opCodes() public pure {
        assert(_w(C.encodeBorrowLend(C.BorrowLendOp.Supply, 0, 0), 0) == 0);
        assert(_w(C.encodeBorrowLend(C.BorrowLendOp.Withdraw, 0, 0), 0) == 1);
    }

    function check_borrowLend_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 3, "d");
        (C.BorrowLendOp o, uint64 t, uint64 w) = C.decodeBorrowLend(d);
        _assertSame(d, C.encodeBorrowLend(o, t, w));
    }

    // -- 16. set abstraction ----------------------------------------------

    function check_setAbstraction_layout_roundTrip(address user, uint8 abstraction) public pure {
        if (abstraction > 2) return;
        bytes memory e = C.encodeSetAbstraction(user, C.Abstraction(abstraction));
        _assertHeader(e, 16, 2);
        assert(_w(e, 0) == _a(user));
        // Documented codes: disabled = 1, unifiedAccount = 2, portfolioMargin = 3.
        assert(_w(e, 1) == uint256(abstraction) + 1);
        (address u, C.Abstraction a) = C.decodeSetAbstraction(e);
        assert(u == user && uint8(a) == abstraction);
    }

    function check_setAbstraction_codes() public pure {
        assert(_w(C.encodeSetAbstraction(address(0), C.Abstraction.Disabled), 1) == 1);
        assert(_w(C.encodeSetAbstraction(address(0), C.Abstraction.UnifiedAccount), 1) == 2);
        assert(_w(C.encodeSetAbstraction(address(0), C.Abstraction.PortfolioMargin), 1) == 3);
    }

    function check_setAbstraction_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 2, "d");
        (address u, C.Abstraction a) = C.decodeSetAbstraction(d);
        _assertSame(d, C.encodeSetAbstraction(u, a));
    }

    // -- 17. outcome operation --------------------------------------------

    function check_outcomeOperation_layout_roundTrip(
        uint8 op,
        uint32 question,
        uint32 outcome,
        uint64 weiAmount
    ) public pure {
        if (op > 3) return;
        bytes memory e = C.encodeOutcomeOperation(C.OutcomeOp(op), question, outcome, weiAmount);
        _assertHeader(e, 17, 4);
        // Documented codes: SplitOutcome = 0, MergeOutcome = 1, MergeQuestion = 2, NegateOutcome = 3.
        assert(_w(e, 0) == op);
        assert(_w(e, 1) == question);
        assert(_w(e, 2) == outcome);
        assert(_w(e, 3) == weiAmount);
        // Documented rule: unused fields are zero.
        if (op == 0 || op == 1) assert(_w(e, 1) == 0);
        if (op == 2) assert(_w(e, 2) == 0);
        (C.OutcomeOp o, uint32 q, uint32 oc, uint64 w) = C.decodeOutcomeOperation(e);
        assert(uint8(o) == op && q == question && oc == outcome && w == weiAmount);
    }

    function check_outcomeOperation_typedEncoders(uint32 question, uint32 outcome, uint64 weiAmount)
        public
        pure
    {
        bytes memory e = C.encodeSplitOutcome(outcome, weiAmount);
        _assertHeader(e, 17, 4);
        assert(_w(e, 0) == 0 && _w(e, 1) == 0 && _w(e, 2) == outcome && _w(e, 3) == weiAmount);

        e = C.encodeMergeOutcome(outcome, weiAmount);
        _assertHeader(e, 17, 4);
        assert(_w(e, 0) == 1 && _w(e, 1) == 0 && _w(e, 2) == outcome && _w(e, 3) == weiAmount);

        e = C.encodeMergeQuestion(question, weiAmount);
        _assertHeader(e, 17, 4);
        assert(_w(e, 0) == 2 && _w(e, 1) == question && _w(e, 2) == 0 && _w(e, 3) == weiAmount);

        e = C.encodeNegateOutcome(question, outcome, weiAmount);
        _assertHeader(e, 17, 4);
        assert(_w(e, 0) == 3 && _w(e, 1) == question && _w(e, 2) == outcome && _w(e, 3) == weiAmount);
    }

    function check_outcomeOperation_decode_isCanonical() public view {
        bytes memory d = svm.createBytes(4 + 32 * 4, "d");
        (C.OutcomeOp o, uint32 q, uint32 oc, uint64 w) = C.decodeOutcomeOperation(d);
        _assertSame(d, C.encodeOutcomeOperation(o, q, oc, w));
    }

    // -- header -----------------------------------------------------------

    function check_header_layout(uint24 actionId) public pure {
        bytes4 h = C.header(actionId);
        assert(uint8(h[0]) == 1);
        assert(uint8(h[1]) == uint8(actionId >> 16));
        assert(uint8(h[2]) == uint8(actionId >> 8));
        assert(uint8(h[3]) == uint8(actionId));
    }

    function check_peekHeader_inverse(uint24 actionId) public pure {
        bytes memory d = abi.encodePacked(C.header(actionId), uint256(0));
        (uint8 version, uint24 id) = C.peekHeader(d);
        assert(version == 1 && id == actionId);
    }
}
