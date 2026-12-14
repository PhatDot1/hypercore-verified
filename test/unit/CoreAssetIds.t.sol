// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CoreAssetIds as A} from "../../src/CoreAssetIds.sol";

contract AssetIdsCaller {
    function spotAssetId(uint32 i) external pure returns (uint32) {
        return A.spotAssetId(i);
    }

    function builderPerpAssetId(uint32 d, uint32 i) external pure returns (uint32) {
        return A.builderPerpAssetId(d, i);
    }

    function outcomeAssetId(uint32 o, uint8 s) external pure returns (uint32) {
        return A.outcomeAssetId(o, s);
    }

    function tokenIndexOfSystemAddress(address a) external pure returns (uint64) {
        return A.tokenIndexOfSystemAddress(a);
    }
}

/// @notice The worked examples of the documentation.
contract CoreAssetIdsTest is Test {
    AssetIdsCaller internal caller = new AssetIdsCaller();

    function test_spot_example() public pure {
        // PURR/USDC has spot index 0 and asset id 10000. HYPE on mainnet has spot index 107.
        assertEq(A.spotAssetId(0), 10_000);
        assertEq(A.spotAssetId(107), 10_107);
    }

    function test_builderPerp_example() public pure {
        // perp_dex_index = 1, index_in_meta = 0 -> 110000.
        assertEq(A.builderPerpAssetId(1, 0), 110_000);
    }

    function test_outcome_example() public pure {
        // outcome 1, side 0 -> encoding 10, asset id 100000010.
        assertEq(A.outcomeEncoding(1, 0), 10);
        assertEq(A.outcomeAssetId(1, 0), 100_000_010);
        assertEq(A.outcomeAssetId(1, 1), 100_000_011);
    }

    function test_systemAddress_example() public pure {
        // Token index 200 -> 0x20000000000000000000000000000000000000c8.
        assertEq(A.tokenSystemAddress(200), 0x20000000000000000000000000000000000000C8);
        // The initial holder in the mainnet PURR contract is the system address of token 1.
        assertEq(A.tokenSystemAddress(1), 0x2000000000000000000000000000000000000001);
        assertEq(A.tokenIndexOfSystemAddress(0x20000000000000000000000000000000000000C8), 200);
        assertEq(A.HYPE_SYSTEM_ADDRESS, 0x2222222222222222222222222222222222222222);
    }

    function test_reverts() public {
        vm.expectRevert(abi.encodeWithSelector(A.IndexOutOfRange.selector, 90_000));
        caller.spotAssetId(90_000);
        vm.expectRevert(abi.encodeWithSelector(A.IndexOutOfRange.selector, 10_000));
        caller.builderPerpAssetId(1, 10_000);
        vm.expectRevert(abi.encodeWithSelector(A.InvalidOutcomeSide.selector, 2));
        caller.outcomeAssetId(1, 2);
        vm.expectRevert(abi.encodeWithSelector(A.NotATokenSystemAddress.selector, A.HYPE_SYSTEM_ADDRESS));
        caller.tokenIndexOfSystemAddress(A.HYPE_SYSTEM_ADDRESS);
    }

    function testFuzz_systemAddress_roundTrip(uint64 tokenIndex) public pure {
        assertEq(A.tokenIndexOfSystemAddress(A.tokenSystemAddress(tokenIndex)), tokenIndex);
    }
}
