// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";

/// @notice Symbolic specification of the precompile response decoders, checked with Halmos.
/// @dev For each fixed-size response type and for response lengths of 0, N - 32, N - 1, N and
///      N + 32 bytes (N = the documented size of the type), with the success flag and every
///      response byte symbolic:
///
///        1. the decoder never reverts (the call is made through try/catch and the catch branch
///           asserts false);
///        2. it reports `ok` exactly when the call succeeded, the response holds at least N bytes
///           and every field fits its documented Solidity type;
///        3. when `ok`, each returned field equals the corresponding 32-byte word of the response;
///        4. when not `ok`, the returned value is zero.
contract ReadSymTest is SymTest {
    function _w(bytes memory r, uint256 i) internal pure returns (uint256 w) {
        assembly {
            w := mload(add(add(r, 32), mul(i, 32)))
        }
    }

    function _isU(uint256 w, uint256 bits) internal pure returns (bool) {
        return w < (uint256(1) << bits);
    }

    /// @dev True if w is the two's-complement sign extension of a 64-bit value.
    function _isI64(uint256 w) internal pure returns (bool) {
        return w < (uint256(1) << 63) || w >= type(uint256).max - (uint256(1) << 63) + 1;
    }

    function _response(uint256 len) internal view returns (bool success, bytes memory r) {
        success = svm.createBool("success");
        r = svm.createBytes(len, "response");
    }

    // -- external entry points (to observe reverts) -----------------------

    function ext_position(bool s, bytes memory r) external pure returns (bool, R.Position memory) {
        return R.decodePosition(s, r);
    }

    function ext_spotBalance(bool s, bytes memory r) external pure returns (bool, R.SpotBalance memory) {
        return R.decodeSpotBalance(s, r);
    }

    function ext_userVaultEquity(bool s, bytes memory r)
        external
        pure
        returns (bool, R.UserVaultEquity memory)
    {
        return R.decodeUserVaultEquity(s, r);
    }

    function ext_delegatorSummary(bool s, bytes memory r)
        external
        pure
        returns (bool, R.DelegatorSummary memory)
    {
        return R.decodeDelegatorSummary(s, r);
    }

    function ext_bbo(bool s, bytes memory r) external pure returns (bool, R.Bbo memory) {
        return R.decodeBbo(s, r);
    }

    function ext_accountMarginSummary(bool s, bytes memory r)
        external
        pure
        returns (bool, R.AccountMarginSummary memory)
    {
        return R.decodeAccountMarginSummary(s, r);
    }

    function ext_borrowLendUserState(bool s, bytes memory r)
        external
        pure
        returns (bool, R.BorrowLendUserTokenState memory)
    {
        return R.decodeBorrowLendUserState(s, r);
    }

    function ext_borrowLendReserveState(bool s, bytes memory r)
        external
        pure
        returns (bool, R.BorrowLendReserveState memory)
    {
        return R.decodeBorrowLendReserveState(s, r);
    }

    function ext_outcomeStatus(bool s, bytes memory r) external pure returns (bool, R.OutcomeStatus memory) {
        return R.decodeOutcomeStatus(s, r);
    }

    function ext_uint64(bool s, bytes memory r) external pure returns (bool, uint64) {
        return R.decodeUint64(s, r);
    }

    function ext_bool(bool s, bytes memory r) external pure returns (bool, bool) {
        return R.decodeBool(s, r);
    }

    // -- Position (5 words: int64, uint64, int64, uint32, bool) -----------

    function _position(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_position(success, r) returns (bool ok, R.Position memory p) {
            bool expected = success && len >= 160 && _isI64(_w(r, 0)) && _isU(_w(r, 1), 64)
                && _isI64(_w(r, 2)) && _isU(_w(r, 3), 32) && _isU(_w(r, 4), 1);
            assert(ok == expected);
            if (ok) {
                assert(uint256(int256(p.szi)) == _w(r, 0));
                assert(p.entryNtl == _w(r, 1));
                assert(uint256(int256(p.isolatedRawUsd)) == _w(r, 2));
                assert(p.leverage == _w(r, 3));
                assert((p.isIsolated ? 1 : 0) == _w(r, 4));
            } else {
                assert(
                    p.szi == 0 && p.entryNtl == 0 && p.isolatedRawUsd == 0 && p.leverage == 0 && !p.isIsolated
                );
            }
        } catch {
            assert(false);
        }
    }

    function check_decodePosition_len0() public view {
        _position(0);
    }

    function check_decodePosition_len128() public view {
        _position(128);
    }

    function check_decodePosition_len159() public view {
        _position(159);
    }

    function check_decodePosition_len160() public view {
        _position(160);
    }

    function check_decodePosition_len192() public view {
        _position(192);
    }

    // -- SpotBalance (3 x uint64) -----------------------------------------

    function _spotBalance(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_spotBalance(success, r) returns (bool ok, R.SpotBalance memory b) {
            bool expected =
                success && len >= 96 && _isU(_w(r, 0), 64) && _isU(_w(r, 1), 64) && _isU(_w(r, 2), 64);
            assert(ok == expected);
            if (ok) {
                assert(b.total == _w(r, 0) && b.hold == _w(r, 1) && b.entryNtl == _w(r, 2));
            } else {
                assert(b.total == 0 && b.hold == 0 && b.entryNtl == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeSpotBalance_len0() public view {
        _spotBalance(0);
    }

    function check_decodeSpotBalance_len64() public view {
        _spotBalance(64);
    }

    function check_decodeSpotBalance_len95() public view {
        _spotBalance(95);
    }

    function check_decodeSpotBalance_len96() public view {
        _spotBalance(96);
    }

    function check_decodeSpotBalance_len128() public view {
        _spotBalance(128);
    }

    // -- UserVaultEquity (2 x uint64) -------------------------------------

    function _userVaultEquity(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_userVaultEquity(success, r) returns (bool ok, R.UserVaultEquity memory e) {
            bool expected = success && len >= 64 && _isU(_w(r, 0), 64) && _isU(_w(r, 1), 64);
            assert(ok == expected);
            if (ok) {
                assert(e.equity == _w(r, 0) && e.lockedUntilTimestamp == _w(r, 1));
            } else {
                assert(e.equity == 0 && e.lockedUntilTimestamp == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeUserVaultEquity_len0() public view {
        _userVaultEquity(0);
    }

    function check_decodeUserVaultEquity_len32() public view {
        _userVaultEquity(32);
    }

    function check_decodeUserVaultEquity_len63() public view {
        _userVaultEquity(63);
    }

    function check_decodeUserVaultEquity_len64() public view {
        _userVaultEquity(64);
    }

    function check_decodeUserVaultEquity_len96() public view {
        _userVaultEquity(96);
    }

    // -- DelegatorSummary (4 x uint64) ------------------------------------

    function _delegatorSummary(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_delegatorSummary(success, r) returns (bool ok, R.DelegatorSummary memory s) {
            bool expected = success && len >= 128 && _isU(_w(r, 0), 64) && _isU(_w(r, 1), 64)
                && _isU(_w(r, 2), 64) && _isU(_w(r, 3), 64);
            assert(ok == expected);
            if (ok) {
                assert(s.delegated == _w(r, 0) && s.undelegated == _w(r, 1));
                assert(s.totalPendingWithdrawal == _w(r, 2) && s.nPendingWithdrawals == _w(r, 3));
            } else {
                assert(s.delegated == 0 && s.undelegated == 0);
                assert(s.totalPendingWithdrawal == 0 && s.nPendingWithdrawals == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeDelegatorSummary_len0() public view {
        _delegatorSummary(0);
    }

    function check_decodeDelegatorSummary_len96() public view {
        _delegatorSummary(96);
    }

    function check_decodeDelegatorSummary_len127() public view {
        _delegatorSummary(127);
    }

    function check_decodeDelegatorSummary_len128() public view {
        _delegatorSummary(128);
    }

    function check_decodeDelegatorSummary_len160() public view {
        _delegatorSummary(160);
    }

    // -- Bbo (2 x uint64) -------------------------------------------------

    function _bbo(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_bbo(success, r) returns (bool ok, R.Bbo memory b) {
            bool expected = success && len >= 64 && _isU(_w(r, 0), 64) && _isU(_w(r, 1), 64);
            assert(ok == expected);
            if (ok) {
                assert(b.bid == _w(r, 0) && b.ask == _w(r, 1));
            } else {
                assert(b.bid == 0 && b.ask == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeBbo_len0() public view {
        _bbo(0);
    }

    function check_decodeBbo_len32() public view {
        _bbo(32);
    }

    function check_decodeBbo_len63() public view {
        _bbo(63);
    }

    function check_decodeBbo_len64() public view {
        _bbo(64);
    }

    function check_decodeBbo_len96() public view {
        _bbo(96);
    }

    // -- AccountMarginSummary (int64, uint64, uint64, int64) --------------

    function _accountMarginSummary(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_accountMarginSummary(success, r) returns (bool ok, R.AccountMarginSummary memory s) {
            bool expected = success && len >= 128 && _isI64(_w(r, 0)) && _isU(_w(r, 1), 64)
                && _isU(_w(r, 2), 64) && _isI64(_w(r, 3));
            assert(ok == expected);
            if (ok) {
                assert(uint256(int256(s.accountValue)) == _w(r, 0));
                assert(s.marginUsed == _w(r, 1) && s.ntlPos == _w(r, 2));
                assert(uint256(int256(s.rawUsd)) == _w(r, 3));
            } else {
                assert(s.accountValue == 0 && s.marginUsed == 0 && s.ntlPos == 0 && s.rawUsd == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeAccountMarginSummary_len0() public view {
        _accountMarginSummary(0);
    }

    function check_decodeAccountMarginSummary_len96() public view {
        _accountMarginSummary(96);
    }

    function check_decodeAccountMarginSummary_len127() public view {
        _accountMarginSummary(127);
    }

    function check_decodeAccountMarginSummary_len128() public view {
        _accountMarginSummary(128);
    }

    function check_decodeAccountMarginSummary_len160() public view {
        _accountMarginSummary(160);
    }

    // -- BorrowLendUserTokenState (4 x uint64) ----------------------------

    function _borrowLendUserState(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_borrowLendUserState(success, r) returns (bool ok, R.BorrowLendUserTokenState memory s) {
            bool expected = success && len >= 128 && _isU(_w(r, 0), 64) && _isU(_w(r, 1), 64)
                && _isU(_w(r, 2), 64) && _isU(_w(r, 3), 64);
            assert(ok == expected);
            if (ok) {
                assert(s.borrow.basis == _w(r, 0) && s.borrow.value == _w(r, 1));
                assert(s.supply.basis == _w(r, 2) && s.supply.value == _w(r, 3));
            } else {
                assert(
                    s.borrow.basis == 0 && s.borrow.value == 0 && s.supply.basis == 0 && s.supply.value == 0
                );
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeBorrowLendUserState_len0() public view {
        _borrowLendUserState(0);
    }

    function check_decodeBorrowLendUserState_len96() public view {
        _borrowLendUserState(96);
    }

    function check_decodeBorrowLendUserState_len127() public view {
        _borrowLendUserState(127);
    }

    function check_decodeBorrowLendUserState_len128() public view {
        _borrowLendUserState(128);
    }

    function check_decodeBorrowLendUserState_len160() public view {
        _borrowLendUserState(160);
    }

    // -- BorrowLendReserveState (8 x uint64) ------------------------------

    function _borrowLendReserveState(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_borrowLendReserveState(success, r) returns (bool ok, R.BorrowLendReserveState memory s) {
            bool expected = success && len >= 256;
            for (uint256 i = 0; i < 8 && expected; i++) {
                expected = _isU(_w(r, i), 64);
            }
            assert(ok == expected);
            if (ok) {
                assert(s.borrowYearlyRateBps == _w(r, 0) && s.supplyYearlyRateBps == _w(r, 1));
                assert(s.balance == _w(r, 2) && s.utilizationBps == _w(r, 3));
                assert(s.oraclePx == _w(r, 4) && s.ltvBps == _w(r, 5));
                assert(s.totalSupplied == _w(r, 6) && s.totalBorrowed == _w(r, 7));
            } else {
                assert(s.borrowYearlyRateBps == 0 && s.supplyYearlyRateBps == 0 && s.balance == 0);
                assert(s.utilizationBps == 0 && s.oraclePx == 0 && s.ltvBps == 0);
                assert(s.totalSupplied == 0 && s.totalBorrowed == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeBorrowLendReserveState_len0() public view {
        _borrowLendReserveState(0);
    }

    function check_decodeBorrowLendReserveState_len224() public view {
        _borrowLendReserveState(224);
    }

    function check_decodeBorrowLendReserveState_len255() public view {
        _borrowLendReserveState(255);
    }

    function check_decodeBorrowLendReserveState_len256() public view {
        _borrowLendReserveState(256);
    }

    function check_decodeBorrowLendReserveState_len288() public view {
        _borrowLendReserveState(288);
    }

    // -- OutcomeStatus (uint8, uint64, uint32) ----------------------------

    function _outcomeStatus(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_outcomeStatus(success, r) returns (bool ok, R.OutcomeStatus memory s) {
            bool expected =
                success && len >= 96 && _isU(_w(r, 0), 8) && _isU(_w(r, 1), 64) && _isU(_w(r, 2), 32);
            assert(ok == expected);
            if (ok) {
                assert(s.status == _w(r, 0) && s.settledValue == _w(r, 1) && s.question == _w(r, 2));
            } else {
                assert(s.status == 0 && s.settledValue == 0 && s.question == 0);
            }
        } catch {
            assert(false);
        }
    }

    function check_decodeOutcomeStatus_len0() public view {
        _outcomeStatus(0);
    }

    function check_decodeOutcomeStatus_len64() public view {
        _outcomeStatus(64);
    }

    function check_decodeOutcomeStatus_len95() public view {
        _outcomeStatus(95);
    }

    function check_decodeOutcomeStatus_len96() public view {
        _outcomeStatus(96);
    }

    function check_decodeOutcomeStatus_len128() public view {
        _outcomeStatus(128);
    }

    // -- uint64 scalar (withdrawable, mark/oracle/spot price, L1 block) ---

    function _uint64(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_uint64(success, r) returns (bool ok, uint64 v) {
            bool expected = success && len >= 32 && _isU(_w(r, 0), 64);
            assert(ok == expected);
            if (ok) assert(v == _w(r, 0));
            else assert(v == 0);
        } catch {
            assert(false);
        }
    }

    function check_decodeUint64_len0() public view {
        _uint64(0);
    }

    function check_decodeUint64_len31() public view {
        _uint64(31);
    }

    function check_decodeUint64_len32() public view {
        _uint64(32);
    }

    function check_decodeUint64_len64() public view {
        _uint64(64);
    }

    // -- bool scalar (core user exists) -----------------------------------

    function _bool(uint256 len) internal view {
        (bool success, bytes memory r) = _response(len);
        try this.ext_bool(success, r) returns (bool ok, bool v) {
            bool expected = success && len >= 32 && _isU(_w(r, 0), 1);
            assert(ok == expected);
            if (ok) assert((v ? 1 : 0) == _w(r, 0));
            else assert(!v);
        } catch {
            assert(false);
        }
    }

    function check_decodeBool_len0() public view {
        _bool(0);
    }

    function check_decodeBool_len31() public view {
        _bool(31);
    }

    function check_decodeBool_len32() public view {
        _bool(32);
    }

    function check_decodeBool_len64() public view {
        _bool(64);
    }

    // -- documented constants ---------------------------------------------

    /// @dev Precompile addresses as listed in the L1Read.sol reference file.
    // -- every response length from 0 to 256 bytes ------------------------
    //
    // The length is a symbolic argument; each check branches on its value and runs the per-type
    // specification above at that concrete length (Halmos cannot allocate a byte array of
    // symbolic length). 256 bytes is the largest documented fixed size plus 32 or more.

    uint256 internal constant MAX_CHECKED_LENGTH = 256;

    function check_decodePosition_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _position(l);
                return;
            }
        }
    }

    function check_decodeSpotBalance_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _spotBalance(l);
                return;
            }
        }
    }

    function check_decodeUserVaultEquity_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _userVaultEquity(l);
                return;
            }
        }
    }

    function check_decodeDelegatorSummary_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _delegatorSummary(l);
                return;
            }
        }
    }

    function check_decodeBbo_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _bbo(l);
                return;
            }
        }
    }

    function check_decodeAccountMarginSummary_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _accountMarginSummary(l);
                return;
            }
        }
    }

    function check_decodeBorrowLendUserState_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _borrowLendUserState(l);
                return;
            }
        }
    }

    function check_decodeBorrowLendReserveState_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _borrowLendReserveState(l);
                return;
            }
        }
    }

    function check_decodeOutcomeStatus_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _outcomeStatus(l);
                return;
            }
        }
    }

    function check_decodeUint64_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _uint64(l);
                return;
            }
        }
    }

    function check_decodeBool_everyLengthUpTo256(uint16 len) public view {
        for (uint256 l = 0; l <= MAX_CHECKED_LENGTH; l++) {
            if (len == l) {
                _bool(l);
                return;
            }
        }
    }

    function check_precompileAddresses() public pure {
        assert(R.POSITION == address(0x800));
        assert(R.SPOT_BALANCE == address(0x801));
        assert(R.VAULT_EQUITY == address(0x802));
        assert(R.WITHDRAWABLE == address(0x803));
        assert(R.DELEGATIONS == address(0x804));
        assert(R.DELEGATOR_SUMMARY == address(0x805));
        assert(R.MARK_PX == address(0x806));
        assert(R.ORACLE_PX == address(0x807));
        assert(R.SPOT_PX == address(0x808));
        assert(R.L1_BLOCK_NUMBER == address(0x809));
        assert(R.PERP_ASSET_INFO == address(0x80a));
        assert(R.SPOT_INFO == address(0x80b));
        assert(R.TOKEN_INFO == address(0x80c));
        assert(R.TOKEN_SUPPLY == address(0x80d));
        assert(R.BBO == address(0x80e));
        assert(R.ACCOUNT_MARGIN_SUMMARY == address(0x80f));
        assert(R.CORE_USER_EXISTS == address(0x810));
        assert(R.BORROW_LEND_USER_STATE == address(0x811));
        assert(R.BORROW_LEND_RESERVE_STATE == address(0x812));
        assert(R.POSITION2 == address(0x813));
        assert(R.OUTCOME_STATUS == address(0x814));
    }

    function check_documentedGasCost(uint32 inputLen, uint32 outputLen) public pure {
        assert(
            R.documentedGasCost(inputLen, outputLen) == 2000 + 65 * (uint256(inputLen) + uint256(outputLen))
        );
    }
}
