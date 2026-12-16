// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {CoreAssetIds as A} from "../../src/CoreAssetIds.sol";

/// @notice Symbolic checks of the asset id and system address arithmetic.
contract AssetIdsSymTest is SymTest {
    function ext_tokenIndexOfSystemAddress(address a) external pure returns (uint64) {
        return A.tokenIndexOfSystemAddress(a);
    }

    function ext_perpIndexOfAssetId(uint32 assetId) external pure returns (uint32) {
        return A.perpIndexOfAssetId(assetId);
    }

    function ext_assetIdOfPerpIndex(uint32 perpIndex) external pure returns (uint32) {
        return A.assetIdOfPerpIndex(perpIndex);
    }

    function ext_perpDexOfAssetId(uint32 assetId) external pure returns (uint32, uint32) {
        return A.perpDexOfAssetId(assetId);
    }

    function ext_builderPerpAssetId(uint32 dex, uint32 index) external pure returns (uint32) {
        return A.builderPerpAssetId(dex, index);
    }

    /// @dev `builderPerpAssetId` reverts exactly for dex 0, an index of 10000 or more, or an id
    ///      that would reach the outcome range.
    function check_builderPerpAssetId_revertsExactly(uint32 dex, uint32 index) public view {
        uint256 id = 100_000 + uint256(dex) * 10_000 + uint256(index);
        bool rejected = dex == 0 || index >= 10_000 || id >= 100_000_000;
        try this.ext_builderPerpAssetId(dex, index) {
            assert(!rejected);
        } catch {
            assert(rejected);
        }
    }

    /// @dev Two-argument forms: HYPE maps to the HYPE system address and back; every other
    ///      token keeps the general form.
    function check_tokenSystemAddress_withHype(uint64 tokenIndex, uint64 hypeTokenIndex) public pure {
        address a = A.tokenSystemAddress(tokenIndex, hypeTokenIndex);
        if (tokenIndex == hypeTokenIndex) {
            assert(a == A.HYPE_SYSTEM_ADDRESS);
        } else {
            assert(a == A.tokenSystemAddress(tokenIndex));
        }
        assert(A.tokenIndexOfSystemAddress(a, hypeTokenIndex) == tokenIndex);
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
        assert(dex >= 1 && index < 10_000);
        assert(uint256(id) == 100_000 + uint256(dex) * 10_000 + uint256(index));
        assert(id >= 110_000 && id < 100_000_000);
        uint32 id2 = A.builderPerpAssetId(dex2, index2);
        if (id == id2) assert(dex == dex2 && index == index2);
    }

    /// @dev The perp index of a builder perp is `dex * 10000 + index`, the asset id less
    ///      100000; it is at least 10000, so it never equals a default-dex perp index; the dex
    ///      is never the default dex.
    function check_builderPerpIndex(uint32 dex, uint32 index) public pure {
        uint32 perpIndex = A.builderPerpIndex(dex, index);
        assert(dex >= 1 && index < 10_000);
        assert(uint256(perpIndex) == uint256(dex) * 10_000 + uint256(index));
        assert(uint256(perpIndex) + 100_000 == uint256(A.builderPerpAssetId(dex, index)));
        assert(perpIndex >= 10_000);
        assert(A.perpIndexOfAssetId(A.builderPerpAssetId(dex, index)) == perpIndex);
    }

    /// @dev `perpIndexOfAssetId` accepts exactly the default-dex range [0, 10000) and the
    ///      builder range [110000, 100000000); it keeps the former and subtracts 100000 from
    ///      the latter; `assetIdOfPerpIndex` undoes it.
    function check_perpIndexOfAssetId(uint32 assetId) public view {
        try this.ext_perpIndexOfAssetId(assetId) returns (uint32 perpIndex) {
            if (assetId < 10_000) {
                assert(perpIndex == assetId);
            } else {
                assert(assetId >= 110_000 && assetId < 100_000_000);
                assert(uint256(perpIndex) + 100_000 == assetId);
                assert(perpIndex >= 10_000);
            }
            assert(A.assetIdOfPerpIndex(perpIndex) == assetId);
        } catch {
            assert((assetId >= 10_000 && assetId < 110_000) || assetId >= 100_000_000);
        }
    }

    /// @dev `assetIdOfPerpIndex` accepts exactly [0, 99900000); its result is a perp asset id
    ///      and `perpIndexOfAssetId` undoes it.
    function check_assetIdOfPerpIndex(uint32 perpIndex) public view {
        try this.ext_assetIdOfPerpIndex(perpIndex) returns (uint32 assetId) {
            assert(perpIndex < 99_900_000);
            assert(assetId < 10_000 || (assetId >= 110_000 && assetId < 100_000_000));
            assert(A.perpIndexOfAssetId(assetId) == perpIndex);
        } catch {
            assert(perpIndex >= 99_900_000);
        }
    }

    /// @dev Two different perp asset ids never share a perp index.
    function check_perpIndexOfAssetId_injective(uint32 assetId, uint32 assetId2) public pure {
        if (A.perpIndexOfAssetId(assetId) == A.perpIndexOfAssetId(assetId2)) assert(assetId == assetId2);
    }

    /// @dev `perpDexOfAssetId` returns (0, id) for a default-dex perp and undoes
    ///      `builderPerpAssetId` for a builder perp; it reverts exactly when
    ///      `perpIndexOfAssetId` does.
    function check_perpDexOfAssetId(uint32 assetId) public view {
        try this.ext_perpDexOfAssetId(assetId) returns (uint32 dex, uint32 index) {
            assert(index < 10_000);
            if (assetId < 10_000) {
                assert(dex == 0 && index == assetId);
            } else {
                assert(dex >= 1);
                assert(A.builderPerpAssetId(dex, index) == assetId);
                assert(A.builderPerpIndex(dex, index) == A.perpIndexOfAssetId(assetId));
            }
        } catch {
            assert((assetId >= 10_000 && assetId < 110_000) || assetId >= 100_000_000);
        }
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
