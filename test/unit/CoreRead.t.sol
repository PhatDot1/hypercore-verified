// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";
import {CoreAssetIds} from "../../src/CoreAssetIds.sol";

/// @dev Exposes the library through external functions so that reverts can be asserted.
contract ReadCaller {
    function position(address u, uint16 p) external view returns (R.Position memory) {
        return R.position(u, p);
    }

    function position2(address u, uint32 p) external view returns (R.Position memory) {
        return R.position2(u, p);
    }

    function tryPosition(address u, uint16 p) external view returns (bool, R.Position memory) {
        return R.tryPosition(u, p);
    }

    function spotBalance(address u, uint64 t) external view returns (R.SpotBalance memory) {
        return R.spotBalance(u, t);
    }

    function userVaultEquity(address u, address v) external view returns (R.UserVaultEquity memory) {
        return R.userVaultEquity(u, v);
    }

    function tryUserVaultEquity(address u, address v) external view returns (bool, R.UserVaultEquity memory) {
        return R.tryUserVaultEquity(u, v);
    }

    function withdrawable(address u) external view returns (uint64) {
        return R.withdrawable(u);
    }

    function delegations(address u) external view returns (R.Delegation[] memory) {
        return R.delegations(u);
    }

    function delegatorSummary(address u) external view returns (R.DelegatorSummary memory) {
        return R.delegatorSummary(u);
    }

    function positionOfAsset(address u, uint32 id) external view returns (R.Position memory) {
        return R.positionOfAsset(u, id);
    }

    function markPxOfAsset(uint32 id) external view returns (uint64) {
        return R.markPxOfAsset(id);
    }

    function oraclePxOfAsset(uint32 id) external view returns (uint64) {
        return R.oraclePxOfAsset(id);
    }

    function markPx(uint32 i) external view returns (uint64) {
        return R.markPx(i);
    }

    function oraclePx(uint32 i) external view returns (uint64) {
        return R.oraclePx(i);
    }

    function tryOraclePx(uint32 i) external view returns (bool, uint64) {
        return R.tryOraclePx(i);
    }

    function spotPx(uint32 i) external view returns (uint64) {
        return R.spotPx(i);
    }

    function l1BlockNumber() external view returns (uint64) {
        return R.l1BlockNumber();
    }

    function tryL1BlockNumber() external view returns (bool, uint64) {
        return R.tryL1BlockNumber();
    }

    function perpAssetInfo(uint32 p) external view returns (R.PerpAssetInfo memory) {
        return R.perpAssetInfo(p);
    }

    function spotInfo(uint32 s) external view returns (R.SpotInfo memory) {
        return R.spotInfo(s);
    }

    function tokenInfo(uint32 t) external view returns (R.TokenInfo memory) {
        return R.tokenInfo(t);
    }

    function tokenSupply(uint32 t) external view returns (R.TokenSupply memory) {
        return R.tokenSupply(t);
    }

    function bbo(uint32 a) external view returns (R.Bbo memory) {
        return R.bbo(a);
    }

    function accountMarginSummary(uint32 d, address u) external view returns (R.AccountMarginSummary memory) {
        return R.accountMarginSummary(d, u);
    }

    function coreUserExists(address u) external view returns (bool) {
        return R.coreUserExists(u);
    }

    function borrowLendUserState(address u, uint64 t)
        external
        view
        returns (R.BorrowLendUserTokenState memory)
    {
        return R.borrowLendUserState(u, t);
    }

    function borrowLendReserveState(uint64 t) external view returns (R.BorrowLendReserveState memory) {
        return R.borrowLendReserveState(t);
    }

    function outcomeStatus(uint32 o) external view returns (R.OutcomeStatus memory) {
        return R.outcomeStatus(o);
    }

    function tryOutcomeStatus(uint32 o) external view returns (bool, R.OutcomeStatus memory) {
        return R.tryOutcomeStatus(o);
    }

    function rawRead(address pc, bytes memory input, uint256 gasLimit)
        external
        view
        returns (bool, bytes memory)
    {
        return R.rawRead(pc, input, gasLimit);
    }
}

/// @dev A precompile stand-in that always fails and consumes the gas it was given, which is the
///      documented behaviour of a read precompile on invalid input.
contract FailingPrecompile {
    fallback() external {
        assembly {
            invalid()
        }
    }
}

/// @dev A precompile stand-in that returns its own calldata, used to check argument encoding.
contract EchoPrecompile {
    fallback(bytes calldata input) external returns (bytes memory) {
        return input;
    }
}

/// @notice Fork-free tests of the precompile wrappers. Responses are mocked with `vm.mockCall`
///         and `vm.etch`. Several fixtures are responses recorded from HyperEVM mainnet with
///         read-only `eth_call` (see `docs/precompile-probe-2026-12-15.txt`).
contract CoreReadTest is Test {
    ReadCaller internal caller = new ReadCaller();

    address internal constant USER = 0x2222222222222222222222222222222222222222;

    function _expectFailure(address precompile) internal {
        vm.expectRevert(abi.encodeWithSelector(R.PrecompileReadFailed.selector, precompile));
    }

    // -- argument encoding and decoding with synthetic responses ----------

    function test_position_bothForms() public {
        R.Position memory p =
            R.Position({szi: -5, entryNtl: 100, isolatedRawUsd: -7, leverage: 20, isIsolated: true});
        vm.mockCall(R.POSITION, abi.encode(USER, uint16(3)), abi.encode(p));
        vm.mockCall(R.POSITION2, abi.encode(USER, uint32(110_000)), abi.encode(p));

        R.Position memory a = caller.position(USER, 3);
        assertEq(a.szi, -5);
        assertEq(a.entryNtl, 100);
        assertEq(a.isolatedRawUsd, -7);
        assertEq(a.leverage, 20);
        assertTrue(a.isIsolated);

        R.Position memory b = caller.position2(USER, 110_000);
        assertEq(b.szi, -5);
        assertEq(b.leverage, 20);
    }

    /// @dev The asset-id forms read the precompile with the asset id less 100000 for a builder
    ///      perp and with the asset id itself for a default-dex perp. Only those inputs are
    ///      mocked, so a read with the other number would fail.
    function test_ofAsset_readsWithPerpIndex() public {
        R.Position memory p = R.Position({
            szi: 120, entryNtl: 10_980_000, isolatedRawUsd: -10_221_782, leverage: 15, isIsolated: true
        });
        vm.mockCall(R.POSITION2, abi.encode(USER, uint32(600_002)), abi.encode(p));
        vm.mockCall(R.POSITION2, abi.encode(USER, uint32(3)), abi.encode(p));
        vm.mockCall(R.MARK_PX, abi.encode(uint32(600_002)), abi.encode(uint64(91_000)));
        vm.mockCall(R.ORACLE_PX, abi.encode(uint32(600_002)), abi.encode(uint64(91_500)));
        vm.mockCall(R.MARK_PX, abi.encode(uint32(3)), abi.encode(uint64(7)));

        R.Position memory a = caller.positionOfAsset(USER, 700_002);
        assertEq(a.szi, 120);
        assertEq(a.leverage, 15);
        assertTrue(a.isIsolated);
        assertEq(caller.positionOfAsset(USER, 3).szi, 120);
        assertEq(caller.markPxOfAsset(700_002), 91_000);
        assertEq(caller.oraclePxOfAsset(700_002), 91_500);
        assertEq(caller.markPxOfAsset(3), 7);

        vm.expectRevert(abi.encodeWithSelector(CoreAssetIds.NotAPerpAssetId.selector, 10_107));
        caller.markPxOfAsset(10_107);
        vm.expectRevert(abi.encodeWithSelector(CoreAssetIds.NotAPerpAssetId.selector, 100_000_010));
        caller.positionOfAsset(USER, 100_000_010);
    }

    function test_spotBalance() public {
        vm.mockCall(
            R.SPOT_BALANCE, abi.encode(USER, uint64(150)), abi.encode(uint64(9), uint64(4), uint64(2))
        );
        R.SpotBalance memory b = caller.spotBalance(USER, 150);
        assertEq(b.total, 9);
        assertEq(b.hold, 4);
        assertEq(b.entryNtl, 2);
    }

    function test_userVaultEquity() public {
        address vault = address(0xBEEF);
        vm.mockCall(R.VAULT_EQUITY, abi.encode(USER, vault), abi.encode(uint64(123), uint64(456)));
        R.UserVaultEquity memory e = caller.userVaultEquity(USER, vault);
        assertEq(e.equity, 123);
        assertEq(e.lockedUntilTimestamp, 456);
    }

    function test_scalars() public {
        vm.mockCall(R.WITHDRAWABLE, abi.encode(USER), abi.encode(uint64(11)));
        vm.mockCall(R.MARK_PX, abi.encode(uint32(1)), abi.encode(uint64(12)));
        vm.mockCall(R.ORACLE_PX, abi.encode(uint32(1)), abi.encode(uint64(13)));
        vm.mockCall(R.SPOT_PX, abi.encode(uint32(1)), abi.encode(uint64(14)));
        vm.mockCall(R.L1_BLOCK_NUMBER, bytes(""), abi.encode(uint64(15)));
        vm.mockCall(R.CORE_USER_EXISTS, abi.encode(USER), abi.encode(true));
        assertEq(caller.withdrawable(USER), 11);
        assertEq(caller.markPx(1), 12);
        assertEq(caller.oraclePx(1), 13);
        assertEq(caller.spotPx(1), 14);
        assertEq(caller.l1BlockNumber(), 15);
        assertTrue(caller.coreUserExists(USER));
    }

    function test_delegations() public {
        R.Delegation[] memory d = new R.Delegation[](2);
        d[0] = R.Delegation({validator: address(0x1), amount: 10, lockedUntilTimestamp: 100});
        d[1] = R.Delegation({validator: address(0x2), amount: 20, lockedUntilTimestamp: 200});
        vm.mockCall(R.DELEGATIONS, abi.encode(USER), abi.encode(d));
        R.Delegation[] memory got = caller.delegations(USER);
        assertEq(got.length, 2);
        assertEq(got[1].validator, address(0x2));
        assertEq(got[1].amount, 20);
        assertEq(got[1].lockedUntilTimestamp, 200);
    }

    function test_delegatorSummary() public {
        vm.mockCall(
            R.DELEGATOR_SUMMARY, abi.encode(USER), abi.encode(uint64(1), uint64(2), uint64(3), uint64(4))
        );
        R.DelegatorSummary memory s = caller.delegatorSummary(USER);
        assertEq(s.delegated, 1);
        assertEq(s.undelegated, 2);
        assertEq(s.totalPendingWithdrawal, 3);
        assertEq(s.nPendingWithdrawals, 4);
    }

    function test_accountMarginSummary_argumentOrder() public {
        // The dex index comes first, then the user.
        vm.mockCall(
            R.ACCOUNT_MARGIN_SUMMARY,
            abi.encode(uint32(1), USER),
            abi.encode(int64(-9), uint64(8), uint64(7), int64(-6))
        );
        R.AccountMarginSummary memory s = caller.accountMarginSummary(1, USER);
        assertEq(s.accountValue, -9);
        assertEq(s.marginUsed, 8);
        assertEq(s.ntlPos, 7);
        assertEq(s.rawUsd, -6);
    }

    function test_borrowLendUserState() public {
        vm.mockCall(
            R.BORROW_LEND_USER_STATE,
            abi.encode(USER, uint64(0)),
            abi.encode(uint64(1), uint64(2), uint64(3), uint64(4))
        );
        R.BorrowLendUserTokenState memory s = caller.borrowLendUserState(USER, 0);
        assertEq(s.borrow.basis, 1);
        assertEq(s.borrow.value, 2);
        assertEq(s.supply.basis, 3);
        assertEq(s.supply.value, 4);
    }

    /// @dev The wrappers send exactly `abi.encode(args)`; checked by echoing the calldata.
    function test_argumentEncoding_viaEcho() public {
        bytes memory echo = address(new EchoPrecompile()).code;
        vm.etch(R.ORACLE_PX, echo);
        assertEq(caller.oraclePx(7), 7);
        vm.etch(R.BORROW_LEND_RESERVE_STATE, echo);
        // A 32-byte echo is too short for the 8-word reserve state.
        _expectFailure(R.BORROW_LEND_RESERVE_STATE);
        caller.borrowLendReserveState(1);
    }

    // -- fixtures recorded from mainnet -----------------------------------

    function test_fixture_position_zeroWithLeverage20() public {
        bytes memory r =
            hex"00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000140000000000000000000000000000000000000000000000000000000000000000";
        vm.mockCall(R.POSITION, abi.encode(USER, uint16(0)), r);
        R.Position memory p = caller.position(USER, 0);
        assertEq(p.szi, 0);
        assertEq(p.leverage, 20);
        assertFalse(p.isIsolated);
    }

    function test_fixture_perpAssetInfo_btc() public {
        bytes memory r =
            hex"000000000000000000000000000000000000000000000000000000000000002000000000000000000000000000000000000000000000000000000000000000a0000000000000000000000000000000000000000000000000000000000000003800000000000000000000000000000000000000000000000000000000000000050000000000000000000000000000000000000000000000000000000000000028000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000034254430000000000000000000000000000000000000000000000000000000000";
        vm.mockCall(R.PERP_ASSET_INFO, abi.encode(uint32(0)), r);
        R.PerpAssetInfo memory info = caller.perpAssetInfo(0);
        assertEq(info.coin, "BTC");
        assertEq(info.marginTableId, 56);
        assertEq(info.szDecimals, 5);
        assertEq(info.maxLeverage, 40);
        assertFalse(info.onlyIsolated);
    }

    function test_fixture_spotInfo_purrUsdc() public {
        bytes memory r =
            hex"00000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000060000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000009505552522f555344430000000000000000000000000000000000000000000000";
        vm.mockCall(R.SPOT_INFO, abi.encode(uint32(0)), r);
        R.SpotInfo memory info = caller.spotInfo(0);
        assertEq(info.name, "PURR/USDC");
        assertEq(info.tokens[0], 1);
        assertEq(info.tokens[1], 0);
    }

    function test_fixture_tokenInfo_usdc() public {
        bytes memory r =
            hex"000000000000000000000000000000000000000000000000000000000000002000000000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000000000140000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000006b9e773128f453f5c2c60935ee2de2cbc5390a2400000000000000000000000000000000000000000000000000000000000000080000000000000000000000000000000000000000000000000000000000000008fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe000000000000000000000000000000000000000000000000000000000000000455534443000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000";
        vm.mockCall(R.TOKEN_INFO, abi.encode(uint32(0)), r);
        R.TokenInfo memory info = caller.tokenInfo(0);
        assertEq(info.name, "USDC");
        assertEq(info.spots.length, 0);
        assertEq(info.deployerTradingFeeShare, 0);
        assertEq(info.deployer, address(0));
        assertEq(info.evmContract, 0x6B9E773128f453f5c2C60935Ee2DE2CBc5390A24);
        assertEq(info.szDecimals, 8);
        assertEq(info.weiDecimals, 8);
        assertEq(info.evmExtraWeiDecimals, -2);
    }

    function test_fixture_tokenSupply() public {
        bytes memory r =
            hex"0000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a00000000000000000000000000000000000000000000000000000000000000002000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000017c0264c5d000000000000000000000000000000000000000000000000000000000000dead000000000000000000000000000000000000000000000000000000008bc09dfa";
        vm.mockCall(R.TOKEN_SUPPLY, abi.encode(uint32(0)), r);
        R.TokenSupply memory s = caller.tokenSupply(0);
        assertEq(s.maxSupply, 0);
        assertEq(s.nonCirculatingUserBalances.length, 2);
        assertEq(s.nonCirculatingUserBalances[0].user, address(0));
        assertEq(s.nonCirculatingUserBalances[0].balance, 0x17c0264c5d);
        assertEq(s.nonCirculatingUserBalances[1].user, address(0xdead));
        assertEq(s.nonCirculatingUserBalances[1].balance, 0x8bc09dfa);
    }

    function test_fixture_bbo() public {
        bytes memory r =
            hex"0000000000000000000000000000000000000000000000000000000000071caa0000000000000000000000000000000000000000000000000000000000071cb4";
        vm.mockCall(R.BBO, abi.encode(uint32(0)), r);
        R.Bbo memory b = caller.bbo(0);
        assertEq(b.bid, 0x71caa);
        assertEq(b.ask, 0x71cb4);
        assertLt(b.bid, b.ask);
    }

    function test_fixture_borrowLendReserveState() public {
        bytes memory r =
            hex"00000000000000000000000000000000000000000000000000000000000001f40000000000000000000000000000000000000000000000000000000000000101000000000000000000000000000000000000000000000000005f5d1e286c988500000000000000000000000000000000000000000000000000000000000016540000000000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000dea053066b8ac1000000000000000000000000000000000000000000000000007f4338638678fb";
        vm.mockCall(R.BORROW_LEND_RESERVE_STATE, abi.encode(uint64(0)), r);
        R.BorrowLendReserveState memory s = caller.borrowLendReserveState(0);
        assertEq(s.borrowYearlyRateBps, 500);
        assertEq(s.supplyYearlyRateBps, 257);
        assertEq(s.balance, 0x5f5d1e286c9885);
        assertEq(s.utilizationBps, 0x1654);
        assertEq(s.oraclePx, 1);
        assertEq(s.ltvBps, 0);
        assertEq(s.totalSupplied, 0xdea053066b8ac1);
        assertEq(s.totalBorrowed, 0x7f4338638678fb);
    }

    function test_fixture_outcomeStatus() public {
        bytes memory r =
            hex"0000000000000000000000000000000000000000000000000000000000000003000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000ffffffff";
        vm.mockCall(R.OUTCOME_STATUS, abi.encode(uint32(0)), r);
        R.OutcomeStatus memory s = caller.outcomeStatus(0);
        assertEq(s.status, R.OUTCOME_SETTLED_PRUNED);
        assertEq(s.settledValue, 0);
        assertEq(s.question, type(uint32).max);
    }

    // -- failure handling -------------------------------------------------

    /// @dev With nothing at the address the static call succeeds with empty data. This is what a
    ///      contract would see on a chain without the precompiles.
    function test_noPrecompile_reverts() public {
        _expectFailure(R.ORACLE_PX);
        caller.oraclePx(0);
        _expectFailure(R.POSITION);
        caller.position(USER, 0);
        _expectFailure(R.L1_BLOCK_NUMBER);
        caller.l1BlockNumber();
        _expectFailure(R.PERP_ASSET_INFO);
        caller.perpAssetInfo(0);
        _expectFailure(R.DELEGATIONS);
        caller.delegations(USER);
    }

    function test_noPrecompile_tryReturnsFalse() public view {
        (bool ok, uint64 px) = caller.tryOraclePx(0);
        assertFalse(ok);
        assertEq(px, 0);
        (bool ok2, R.Position memory p) = caller.tryPosition(USER, 0);
        assertFalse(ok2);
        assertEq(p.leverage, 0);
        (bool ok3,) = caller.tryL1BlockNumber();
        assertFalse(ok3);
    }

    function test_failingPrecompile_reverts() public {
        vm.etch(R.VAULT_EQUITY, address(new FailingPrecompile()).code);
        _expectFailure(R.VAULT_EQUITY);
        caller.userVaultEquity{gas: 2_000_000}(USER, address(0xBEEF));
    }

    function test_failingPrecompile_tryReturnsFalse() public {
        vm.etch(R.VAULT_EQUITY, address(new FailingPrecompile()).code);
        (bool ok, R.UserVaultEquity memory e) =
            caller.tryUserVaultEquity{gas: 2_000_000}(USER, address(0xBEEF));
        assertFalse(ok);
        assertEq(e.equity, 0);
    }

    /// @dev A failed precompile call consumes the gas forwarded to it; `rawRead` bounds that.
    function test_rawRead_boundsGasOfFailedCall() public {
        vm.etch(R.VAULT_EQUITY, address(new FailingPrecompile()).code);
        uint256 gasBefore = gasleft();
        (bool success,) = caller.rawRead(R.VAULT_EQUITY, abi.encode(USER, address(0xBEEF)), 30_000);
        uint256 used = gasBefore - gasleft();
        assertFalse(success);
        assertLt(used, 60_000);
        (bool ok,) = R.decodeUserVaultEquity(success, "");
        assertFalse(ok);
    }

    function test_mockCallRevert_reverts() public {
        vm.mockCallRevert(R.MARK_PX, abi.encode(uint32(999_999)), "");
        _expectFailure(R.MARK_PX);
        caller.markPx(999_999);
    }

    function test_malformedResponse_reverts() public {
        // A uint64 slot holding a value above uint64.
        vm.mockCall(R.ORACLE_PX, abi.encode(uint32(0)), abi.encode(uint256(type(uint64).max) + 1));
        _expectFailure(R.ORACLE_PX);
        caller.oraclePx(0);

        // A bool slot holding 2.
        vm.mockCall(R.CORE_USER_EXISTS, abi.encode(USER), abi.encode(uint256(2)));
        _expectFailure(R.CORE_USER_EXISTS);
        caller.coreUserExists(USER);

        // A response one word short.
        vm.mockCall(R.BBO, abi.encode(uint32(0)), abi.encode(uint64(1)));
        _expectFailure(R.BBO);
        caller.bbo(0);

        // An int64 slot that is not sign-extended.
        vm.mockCall(
            R.POSITION,
            abi.encode(USER, uint16(0)),
            abi.encode(uint256(1) << 64, uint64(0), int64(0), uint32(0), false)
        );
        _expectFailure(R.POSITION);
        caller.position(USER, 0);
    }

    function test_malformedResponse_tryReturnsFalse() public {
        vm.mockCall(R.OUTCOME_STATUS, abi.encode(uint32(0)), abi.encode(uint256(256), uint64(0), uint32(0)));
        (bool ok, R.OutcomeStatus memory s) = caller.tryOutcomeStatus(0);
        assertFalse(ok);
        assertEq(s.status, 0);
    }

    function test_documentedGasCost() public pure {
        // 2000 + 65 * (input_len + output_len), e.g. oraclePx: 32 bytes in, 32 bytes out.
        assertEq(R.documentedGasCost(32, 32), 6160);
    }

    // -- fuzz -------------------------------------------------------------

    /// @dev The decoders never revert, whatever the response.
    function testFuzz_decoders_neverRevert(bool success, bytes memory r) public pure {
        R.decodePosition(success, r);
        R.decodeSpotBalance(success, r);
        R.decodeUserVaultEquity(success, r);
        R.decodeDelegatorSummary(success, r);
        R.decodeBbo(success, r);
        R.decodeAccountMarginSummary(success, r);
        R.decodeBorrowLendUserState(success, r);
        R.decodeBorrowLendReserveState(success, r);
        R.decodeOutcomeStatus(success, r);
        R.decodeUint64(success, r);
        R.decodeBool(success, r);
    }

    function testFuzz_position_roundTrip(int64 szi, uint64 entryNtl, int64 raw, uint32 lev, bool iso)
        public
        pure
    {
        (bool ok, R.Position memory p) = R.decodePosition(true, abi.encode(szi, entryNtl, raw, lev, iso));
        assertTrue(ok);
        assertEq(p.szi, szi);
        assertEq(p.entryNtl, entryNtl);
        assertEq(p.isolatedRawUsd, raw);
        assertEq(p.leverage, lev);
        assertEq(p.isIsolated, iso);
    }
}
