// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";

/// @dev Stand-in for a read precompile: fails, or returns the stored bytes, for any input.
contract StubPrecompile {
    bool internal fail;
    bytes internal data;

    function stubSet(bool fail_, bytes calldata data_) external {
        fail = fail_;
        data = data_;
    }

    fallback(bytes calldata) external returns (bytes memory) {
        if (fail) revert();
        return data;
    }
}

/// @notice Symbolic checks of the five readers with variable-size responses (`delegations`,
///         `perpAssetInfo`, `spotInfo`, `tokenInfo`, `tokenSupply`), checked with Halmos.
/// @dev A stub is installed at the precompile address. Three groups of checks:
///
///        1. failed call: the reader reverts with `PrecompileReadFailed(precompile)`, for a
///           symbolic revert-or-not flag fixed to "fail";
///        2. short response: for every response length from 0 to 63 bytes with symbolic content,
///           the reader reverts with `PrecompileReadFailed(precompile)`;
///        3. well-formed response: for a response that is the ABI encoding of a value with
///           symbolic fields and bounded string and array lengths, the reader returns that value.
///
///      Responses of 64 bytes or more that are not a valid ABI encoding are handled by the
///      compiler-generated `abi.decode` and are not covered here.
contract ReadDynamicSymTest is SymTest, Test {
    StubPrecompile internal stub;

    function setUp() public {
        stub = new StubPrecompile();
    }

    function _install(address precompile, bool fail, bytes memory data) internal {
        vm.etch(precompile, address(stub).code);
        StubPrecompile(precompile).stubSet(fail, data);
    }

    function _precompile(uint256 which) internal pure returns (address) {
        if (which == 0) return R.DELEGATIONS;
        if (which == 1) return R.PERP_ASSET_INFO;
        if (which == 2) return R.SPOT_INFO;
        if (which == 3) return R.TOKEN_INFO;
        return R.TOKEN_SUPPLY;
    }

    function ext_delegations(address u) external view returns (R.Delegation[] memory) {
        return R.delegations(u);
    }

    function ext_perpAssetInfo(uint32 i) external view returns (R.PerpAssetInfo memory) {
        return R.perpAssetInfo(i);
    }

    function ext_spotInfo(uint32 i) external view returns (R.SpotInfo memory) {
        return R.spotInfo(i);
    }

    function ext_tokenInfo(uint32 i) external view returns (R.TokenInfo memory) {
        return R.tokenInfo(i);
    }

    function ext_tokenSupply(uint32 i) external view returns (R.TokenSupply memory) {
        return R.tokenSupply(i);
    }

    function ext_read(uint256 which, uint256 arg) external view {
        if (which == 0) R.delegations(address(uint160(arg)));
        else if (which == 1) R.perpAssetInfo(uint32(arg));
        else if (which == 2) R.spotInfo(uint32(arg));
        else if (which == 3) R.tokenInfo(uint32(arg));
        else R.tokenSupply(uint32(arg));
    }

    /// @dev The reader `which` reverts with PrecompileReadFailed(precompile).
    function _assertReadFails(uint256 which, uint256 arg) internal view {
        address p = _precompile(which);
        try this.ext_read(which, arg) {
            assert(false);
        } catch (bytes memory err) {
            assert(err.length == 36);
            assert(bytes4(err) == R.PrecompileReadFailed.selector);
            uint256 word;
            assembly {
                word := mload(add(err, 36))
            }
            assert(word == uint256(uint160(p)));
        }
    }

    // -- 1. failed call ---------------------------------------------------

    function check_dynamicReaders_revertOnFailedCall(uint8 which, uint32 arg) public {
        vm.assume(which < 5);
        _install(_precompile(which), true, "");
        _assertReadFails(which, arg);
    }

    // -- 2. short response ------------------------------------------------

    function check_dynamicReaders_revertOnShortResponse(uint8 which, uint32 arg, uint8 len) public {
        vm.assume(which < 5);
        for (uint256 l = 0; l < 64; l++) {
            if (len == l) {
                _install(_precompile(which), false, svm.createBytes(l, "response"));
                _assertReadFails(which, arg);
                return;
            }
        }
    }

    // -- 3. well-formed responses -----------------------------------------

    function _sameBytes(bytes memory a, bytes memory b) internal pure {
        assert(a.length == b.length);
        for (uint256 i = 0; i < a.length; i++) {
            assert(a[i] == b[i]);
        }
    }

    // A reverting path is not reported by Halmos. Each reader call below therefore goes through
    // try/catch and asserts false when the reader reverts, so these checks cannot pass vacuously.

    function _perpAssetInfo(uint32 arg) internal view returns (R.PerpAssetInfo memory v) {
        try this.ext_perpAssetInfo(arg) returns (R.PerpAssetInfo memory got) {
            v = got;
        } catch {
            assert(false);
        }
    }

    function _spotInfo(uint32 arg) internal view returns (R.SpotInfo memory v) {
        try this.ext_spotInfo(arg) returns (R.SpotInfo memory got) {
            v = got;
        } catch {
            assert(false);
        }
    }

    function _tokenInfoOrFail(uint32 arg) internal view returns (R.TokenInfo memory v) {
        try this.ext_tokenInfo(arg) returns (R.TokenInfo memory got) {
            v = got;
        } catch {
            assert(false);
        }
    }

    function _tokenSupply(uint32 arg) internal view returns (R.TokenSupply memory v) {
        try this.ext_tokenSupply(arg) returns (R.TokenSupply memory got) {
            v = got;
        } catch {
            assert(false);
        }
    }

    function _delegations(address user) internal view returns (R.Delegation[] memory v) {
        try this.ext_delegations(user) returns (R.Delegation[] memory got) {
            v = got;
        } catch {
            assert(false);
        }
    }

    /// @dev Coin name of every length from 0 to 40 bytes.
    function check_perpAssetInfo_returnsEncodedValue(uint8 len, uint32 arg) public {
        for (uint256 l = 0; l <= 40; l++) {
            if (len == l) {
                R.PerpAssetInfo memory v;
                v.coin = string(svm.createBytes(l, "coin"));
                v.marginTableId = uint32(svm.createUint(32, "marginTableId"));
                v.szDecimals = uint8(svm.createUint(8, "szDecimals"));
                v.maxLeverage = uint8(svm.createUint(8, "maxLeverage"));
                v.onlyIsolated = svm.createBool("onlyIsolated");
                _install(R.PERP_ASSET_INFO, false, abi.encode(v));
                R.PerpAssetInfo memory got = _perpAssetInfo(arg);
                _sameBytes(bytes(got.coin), bytes(v.coin));
                assert(got.marginTableId == v.marginTableId && got.szDecimals == v.szDecimals);
                assert(got.maxLeverage == v.maxLeverage && got.onlyIsolated == v.onlyIsolated);
                return;
            }
        }
    }

    /// @dev Market name of every length from 0 to 40 bytes.
    function check_spotInfo_returnsEncodedValue(uint8 len, uint32 arg) public {
        for (uint256 l = 0; l <= 40; l++) {
            if (len == l) {
                R.SpotInfo memory v;
                v.name = string(svm.createBytes(l, "name"));
                v.tokens[0] = uint64(svm.createUint(64, "token0"));
                v.tokens[1] = uint64(svm.createUint(64, "token1"));
                _install(R.SPOT_INFO, false, abi.encode(v));
                R.SpotInfo memory got = _spotInfo(arg);
                _sameBytes(bytes(got.name), bytes(v.name));
                assert(got.tokens[0] == v.tokens[0] && got.tokens[1] == v.tokens[1]);
                return;
            }
        }
    }

    /// @dev Token name of every length from 0 to 33 bytes, with 0 to 3 spot markets.
    function check_tokenInfo_returnsEncodedValue(uint8 len, uint8 spots, uint32 arg) public {
        vm.assume(spots <= 3);
        for (uint256 n = 0; n <= 3; n++) {
            if (spots != n) continue;
            for (uint256 l = 0; l <= 33; l++) {
                if (len == l) {
                    _tokenInfo(l, n, arg);
                    return;
                }
            }
        }
    }

    function _tokenInfo(uint256 l, uint256 n, uint32 arg) internal {
        R.TokenInfo memory v;
        v.name = string(svm.createBytes(l, "name"));
        v.spots = new uint64[](n);
        for (uint256 i = 0; i < n; i++) {
            v.spots[i] = uint64(svm.createUint(64, "spot"));
        }
        v.deployerTradingFeeShare = uint64(svm.createUint(64, "feeShare"));
        v.deployer = svm.createAddress("deployer");
        v.evmContract = svm.createAddress("evmContract");
        v.szDecimals = uint8(svm.createUint(8, "szDecimals"));
        v.weiDecimals = uint8(svm.createUint(8, "weiDecimals"));
        v.evmExtraWeiDecimals = int8(int256(svm.createInt(8, "extra")));
        _install(R.TOKEN_INFO, false, abi.encode(v));
        R.TokenInfo memory got = _tokenInfoOrFail(arg);
        _sameBytes(bytes(got.name), bytes(v.name));
        assert(got.spots.length == n);
        for (uint256 i = 0; i < n; i++) {
            assert(got.spots[i] == v.spots[i]);
        }
        assert(got.deployerTradingFeeShare == v.deployerTradingFeeShare);
        assert(got.deployer == v.deployer && got.evmContract == v.evmContract);
        assert(got.szDecimals == v.szDecimals && got.weiDecimals == v.weiDecimals);
        assert(got.evmExtraWeiDecimals == v.evmExtraWeiDecimals);
    }

    /// @dev 0 to 4 non-circulating balances.
    function check_tokenSupply_returnsEncodedValue(uint8 count, uint32 arg) public {
        for (uint256 n = 0; n <= 4; n++) {
            if (count == n) {
                R.TokenSupply memory v;
                v.maxSupply = uint64(svm.createUint(64, "maxSupply"));
                v.totalSupply = uint64(svm.createUint(64, "totalSupply"));
                v.circulatingSupply = uint64(svm.createUint(64, "circulatingSupply"));
                v.futureEmissions = uint64(svm.createUint(64, "futureEmissions"));
                v.nonCirculatingUserBalances = new R.UserBalance[](n);
                for (uint256 i = 0; i < n; i++) {
                    v.nonCirculatingUserBalances[i].user = svm.createAddress("user");
                    v.nonCirculatingUserBalances[i].balance = uint64(svm.createUint(64, "balance"));
                }
                _install(R.TOKEN_SUPPLY, false, abi.encode(v));
                R.TokenSupply memory got = _tokenSupply(arg);
                assert(got.maxSupply == v.maxSupply && got.totalSupply == v.totalSupply);
                assert(got.circulatingSupply == v.circulatingSupply);
                assert(got.futureEmissions == v.futureEmissions);
                assert(got.nonCirculatingUserBalances.length == n);
                for (uint256 i = 0; i < n; i++) {
                    assert(got.nonCirculatingUserBalances[i].user == v.nonCirculatingUserBalances[i].user);
                    assert(
                        got.nonCirculatingUserBalances[i].balance == v.nonCirculatingUserBalances[i].balance
                    );
                }
                return;
            }
        }
    }

    /// @dev 0 to 4 delegations.
    function check_delegations_returnsEncodedValue(uint8 count, address user) public {
        for (uint256 n = 0; n <= 4; n++) {
            if (count == n) {
                R.Delegation[] memory v = new R.Delegation[](n);
                for (uint256 i = 0; i < n; i++) {
                    v[i].validator = svm.createAddress("validator");
                    v[i].amount = uint64(svm.createUint(64, "amount"));
                    v[i].lockedUntilTimestamp = uint64(svm.createUint(64, "lockedUntil"));
                }
                _install(R.DELEGATIONS, false, abi.encode(v));
                R.Delegation[] memory got = _delegations(user);
                assert(got.length == n);
                for (uint256 i = 0; i < n; i++) {
                    assert(got[i].validator == v[i].validator && got[i].amount == v[i].amount);
                    assert(got[i].lockedUntilTimestamp == v[i].lockedUntilTimestamp);
                }
                return;
            }
        }
    }
}
