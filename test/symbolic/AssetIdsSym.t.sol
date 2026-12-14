// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {CoreAssetIds as A} from "../../src/CoreAssetIds.sol";

/// @notice Symbolic checks of the asset id and system address arithmetic.
contract AssetIdsSymTest is SymTest {
    function ext_tokenIndexOfSystemAddress(address a) external pure returns (uint64) {
        return A.tokenIndexOfSystemAddress(a);
    }

    /// @dev Documented formula, and the result stays inside the spot range [10000, 100000).
    function check_spotAssetId(uint32 spotIndex) public pure {
        uint32 id = A.spotAssetId(spotIndex);
        assert(uint256(id) == 10_000 + uint256(spotIndex));
        assert(id >= 10_000 && id < 100_000);
    }

    /// @dev Documented formula, the result stays inside [100000, 100000000), and distinct
    ///      (dex, index) pairs give distinct ids.
    function check_builderPerpAssetId(uint32 dex, uint32 index, uint32 dex2, uint32 index2) public pure {
        uint32 id = A.builderPerpAssetId(dex, index);
        assert(uint256(id) == 100_000 + uint256(dex) * 10_000 + uint256(index));
        assert(id >= 100_000 && id < 100_000_000);
        uint32 id2 = A.builderPerpAssetId(dex2, index2);
        if (id == id2) assert(dex == dex2 && index == index2);
    }

    /// @dev Documented formula, sides restricted to 0 and 1, and injectivity.
    function check_outcomeAssetId(uint32 outcome, uint8 side, uint32 outcome2, uint8 side2) public pure {
        uint32 id = A.outcomeAssetId(outcome, side);
        assert(side <= 1);
        assert(uint256(id) == 100_000_000 + 10 * uint256(outcome) + uint256(side));
        assert(A.outcomeEncoding(outcome, side) == id - 100_000_000);
        uint32 id2 = A.outcomeAssetId(outcome2, side2);
        if (id == id2) assert(outcome == outcome2 && side == side2);
    }

    /// @dev First byte 0x20, token index big-endian in the low bytes, zeros in between.
    function check_tokenSystemAddress_layout(uint64 tokenIndex) public pure {
        bytes20 raw = bytes20(A.tokenSystemAddress(tokenIndex));
        assert(raw[0] == 0x20);
        for (uint256 i = 1; i < 12; i++) {
            assert(raw[i] == 0);
        }
        assert(uint64(uint160(raw)) == tokenIndex);
        assert(A.tokenIndexOfSystemAddress(address(raw)) == tokenIndex);
    }

    /// @dev The inverse accepts exactly the addresses of that form.
    function check_tokenIndexOfSystemAddress_inverse(address account) public view {
        try this.ext_tokenIndexOfSystemAddress(account) returns (uint64 index) {
            assert(A.tokenSystemAddress(index) == account);
        } catch {
            assert(uint160(account) >> 64 != uint160(0x20) << 88);
        }
    }
}
