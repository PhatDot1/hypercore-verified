// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ShareMath as M} from "../../src/vault/ShareMath.sol";

/// @notice Fuzz tests of the share arithmetic over the range used by the vault (assets below
///         2^112, shares at most `ShareMath.MAX_AMOUNT` = 2^127 - 1). These are the same
///         properties as `ShareMathSym.t.sol` states for the symbolic checker.
contract ShareMathFuzzTest is Test {
    uint256 internal constant V = 1e6;
    uint256 internal constant MAX_ASSETS = type(uint112).max;
    uint256 internal constant MAX_SHARES = type(uint128).max >> 1;

    /// @dev Spreads the input over all magnitudes instead of clustering near the maximum.
    function _spread(uint256 x, uint256 max) internal pure returns (uint256) {
        uint256 bits = (x >> 248) % 128;
        uint256 v = bits == 0 ? 0 : x & ((uint256(1) << bits) - 1);
        return v > max ? max : v;
    }

    function testFuzz_toShares_roundsDown(uint256 a, uint256 A, uint256 S) public pure {
        a = _spread(a, MAX_ASSETS);
        A = _spread(A, MAX_ASSETS);
        S = _spread(S, MAX_SHARES);
        uint256 s = M.toShares(a, A, S);
        assertLe(s * (A + 1), a * (S + V));
        assertLt(a * (S + V), (s + 1) * (A + 1));
    }

    /// Floor characterisation over the supported range, in checked 256-bit arithmetic (every
    /// product is below 2^256): s * (A + 1) <= a * (S + V) < (s + 1) * (A + 1) and
    /// out * (S + V) <= x * A < (out + 1) * (S + V).
    function testFuzz_conversions_areFloors(uint256 a, uint256 A, uint256 S) public pure {
        a = _spread(a, M.MAX_AMOUNT);
        A = _spread(A, M.MAX_AMOUNT);
        S = _spread(S, M.MAX_AMOUNT);
        uint256 v = M.VIRTUAL_SHARES;
        uint256 s = M.toShares(a, A, S);
        assertLe(s * (A + 1), a * (S + v));
        assertLt(a * (S + v), (s + 1) * (A + 1));
        uint256 out = M.toAssets(a, A, S);
        assertLe(out * (S + v), a * A);
        assertLt(a * A, (out + 1) * (S + v));
    }

    function testFuzz_redeem_neverExceedsProRata(uint256 s, uint256 A, uint256 S) public pure {
        A = _spread(A, MAX_ASSETS);
        S = _spread(S, MAX_SHARES);
        s = bound(_spread(s, MAX_SHARES), 0, S);
        uint256 out = M.toAssets(s, A, S);
        assertLe(out * (S + V), s * A);
        assertLe(out * S, s * A);
        assertLe(out, A);
    }

    function testFuzz_depositThenRedeem_neverProfits(uint256 a, uint256 A, uint256 S) public pure {
        a = _spread(a, MAX_ASSETS / 2);
        A = _spread(A, MAX_ASSETS / 2);
        S = _spread(S, MAX_SHARES / 2);
        uint256 s = M.toShares(a, A, S);
        vm.assume(s <= MAX_SHARES / 2);
        uint256 out = M.toAssets(s, A + a, S + s);
        assertLe(out, a);
        uint256 loss = a - out;
        if (loss >= 2) assertLt((loss - 2) * V, A + 1);
    }

    function testFuzz_inflationAttack_neverProfits(uint256 a0, uint256 d, uint256 a) public pure {
        a0 = _spread(a0, MAX_ASSETS >> 12);
        d = _spread(d, MAX_ASSETS / 4);
        a = _spread(a, MAX_ASSETS / 4);
        uint256 s0 = M.toShares(a0, 0, 0);
        uint256 s = M.toShares(a, a0 + d, s0);
        // The vault refuses a deposit that would take the share supply above MAX_AMOUNT.
        vm.assume(s0 + s <= MAX_SHARES);
        uint256 out = M.toAssets(s0, a0 + d + a, s0 + s);
        assertLe(out, a0 + d);
    }

    function testFuzz_deposit_doesNotDiluteHolders(uint256 a, uint256 A, uint256 S, uint256 h) public pure {
        a = _spread(a, MAX_ASSETS / 2);
        A = _spread(A, MAX_ASSETS / 2);
        S = _spread(S, MAX_SHARES / 2);
        h = bound(_spread(h, MAX_SHARES), 0, S);
        uint256 s = M.toShares(a, A, S);
        vm.assume(s <= MAX_SHARES / 2);
        assertGe(M.toAssets(h, A + a, S + s), M.toAssets(h, A, S));
    }

    function testFuzz_redeem_doesNotDiluteHolders(uint256 s, uint256 A, uint256 S, uint256 h) public pure {
        A = _spread(A, MAX_ASSETS);
        S = _spread(S, MAX_SHARES);
        s = bound(_spread(s, MAX_SHARES), 0, S);
        h = bound(_spread(h, MAX_SHARES), 0, S - s);
        uint256 out = M.toAssets(s, A, S);
        assertGe(M.toAssets(h, A - out, S - s), M.toAssets(h, A, S));
    }
}
