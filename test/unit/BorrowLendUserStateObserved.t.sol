// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";

/// @notice Decodes responses of precompile `0x811` (`borrowLendUserState`) that were really
///         returned by the chain on 2026-12-15, read-only (`eth_call`).
/// @dev The raw responses are in docs/precompile-probe-0x811-success-2026-12-15.txt and in the
///      step files of docs/testnet-run/. The precompile answers only for a user that has (or
///      has had) borrow-lend state for the token; otherwise it returns an error.
contract BorrowLendUserStateObservedTest is Test {
    /// @dev Testnet, the account of the testnet run, token 0, after a supply of 2.0 USDC
    ///      (step 24). The info API showed supply basis 2.0 at the same time.
    function test_decode_testnetAfterSupply() public pure {
        bytes memory r = abi.encodePacked(uint256(0), uint256(0), uint256(0x0bebc200), uint256(0x0bebc1ff));
        (bool ok, R.BorrowLendUserTokenState memory s) = R.decodeBorrowLendUserState(true, r);
        assertTrue(ok);
        assertEq(s.borrow.basis, 0);
        assertEq(s.borrow.value, 0);
        assertEq(s.supply.basis, 200_000_000);
        assertEq(s.supply.value, 199_999_999);
    }

    /// @dev Mainnet, a lender found in the sampled CoreWriter logs, token 0, block 53,970,362.
    ///      With 8 decimals the words read 23604464.46 and 23608798.69; the info API showed a
    ///      supply of 23.47 million for this account some minutes later (it withdraws often).
    function test_decode_mainnetLender() public pure {
        bytes memory r =
            abi.encodePacked(uint256(0), uint256(0), uint256(0x862d043e6b6f9), uint256(0x863352df6039f));
        (bool ok, R.BorrowLendUserTokenState memory s) = R.decodeBorrowLendUserState(true, r);
        assertTrue(ok);
        assertEq(s.borrow.basis, 0);
        assertEq(s.borrow.value, 0);
        assertEq(s.supply.basis, 0x862d043e6b6f9);
        assertEq(s.supply.value, 0x863352df6039f);
    }

    /// @dev Testnet, same account, after everything was withdrawn (step 29): four zero words.
    function test_decode_testnetAfterWithdraw() public pure {
        (bool ok, R.BorrowLendUserTokenState memory s) = R.decodeBorrowLendUserState(true, new bytes(128));
        assertTrue(ok);
        assertEq(s.supply.basis, 0);
        assertEq(s.supply.value, 0);
    }
}
