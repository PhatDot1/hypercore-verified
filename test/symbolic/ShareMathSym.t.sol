// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SymTest} from "halmos-cheatcodes/SymTest.sol";
import {ShareMath as M} from "../../src/vault/ShareMath.sol";

/// @notice Symbolic checks of the share arithmetic of the reference vault.
/// @dev The file has four parts.
///
///        - `ShareMathLemmaSymTest`: the rounding direction and rounding error of both
///          conversions, for the full supported range (no bound on operand width).
///        - `ShareMathRangeSymTest`: the conversions revert exactly outside the supported range.
///        - `ShareMathSym16Test` / `ShareMathSym32Test`: multi-step properties (a deposit followed
///          by a redemption), for bounded operands.
///        - `ShareMathOpenSym16Test`: multi-step properties that the solvers tried so far do
///          not decide within the timeout. They are kept so that the attempt is reproducible;
///          they are not proven, and they are covered by fuzz tests in `test/fuzz`.
///
///      The multi-step properties involve products and quotients of several unknowns (non-linear
///      integer arithmetic), which is why they are stated for bounded operands: every asset amount
///      is below 2^BITS and every share amount is below 2^(BITS + 20). The extra 20 bits let the
///      share supply exceed the 10^6 virtual shares, so that states where real shares dominate
///      are inside the bound.
///
///      Notation: A = total assets, S = total shares, V = virtual shares, a = deposited assets,
///      s = shares.
abstract contract ShareMathBounded is SymTest {
    uint256 internal constant V = 1e6;

    function _bits() internal pure virtual returns (uint256);

    /// @dev Unchecked product for the specification side. Every operand in these checks is
    ///      below 2^110 (BITS <= 32), so no product can reach 2^256.
    function _mul(uint256 a, uint256 b) internal pure returns (uint256 c) {
        unchecked {
            c = a * b;
        }
    }

    function _in(uint256 assets) internal pure returns (bool) {
        return assets < (uint256(1) << _bits());
    }

    function _inShares(uint256 shares) internal pure returns (bool) {
        return shares < (uint256(1) << (_bits() + 20));
    }
}

abstract contract ShareMathSymBase is ShareMathBounded {
    /// @dev The library constant is the value this specification assumes.
    function check_virtualSharesConstant() public pure {
        assert(M.VIRTUAL_SHARES == V);
    }

    /// @dev A redemption never pays more than the exact pro-rata claim s * A / S of the real
    ///      total assets, and never more than the total assets. (For the full range this also
    ///      follows from the lemma out * (S + V) <= s * A in `ShareMathLemmaSymTest`.)
    function check_redeem_neverExceedsProRata(uint256 s, uint256 A, uint256 S) public pure {
        if (!_inShares(s) || !_in(A) || !_inShares(S)) return;
        if (s > S) return;
        uint256 out = M.toAssets(s, A, S);
        assert(_mul(out, S) <= _mul(s, A));
        assert(out <= A);
    }

    /// @dev Depositing and immediately redeeming the minted shares never returns more than was
    ///      deposited, for any prior state of the vault.
    function check_depositThenRedeem_neverProfits(uint256 a, uint256 A, uint256 S) public pure {
        if (!_in(a) || !_in(A) || !_inShares(S)) return;
        uint256 s = M.toShares(a, A, S);
        uint256 out = M.toAssets(s, A + a, S + s);
        assert(out <= a);
    }
}

/// @notice Properties stated for the solver but not decided by it within the timeout.
abstract contract ShareMathOpenBase is ShareMathBounded {
    /// @dev Inflation bound. Whatever the prior state (including a total-assets figure inflated
    ///      by any amount), the depositor's immediate loss `a - out` satisfies
    ///      (loss - 2) * V < A + 1, i.e. loss < (A + 1) / V + 2 asset units, where A is the total
    ///      assets before the deposit.
    function check_deposit_lossBound(uint256 a, uint256 A, uint256 S) public pure {
        if (!_in(a) || !_in(A) || !_inShares(S)) return;
        uint256 s = M.toShares(a, A, S);
        uint256 out = M.toAssets(s, A + a, S + s);
        uint256 loss = a - out;
        if (loss >= 2) assert(_mul(loss - 2, V) < A + 1);
    }

    /// @dev First-depositor inflation attack. The attacker deposits a0 into an empty vault, the
    ///      total assets are then inflated by d (for example by an inflated report), a victim
    ///      deposits a, and the attacker redeems everything. The attacker never receives more
    ///      than the a0 + d it put in.
    function check_inflationAttack_neverProfits(uint256 a0, uint256 d, uint256 a) public pure {
        if (!_in(a0) || !_in(d) || !_in(a)) return;
        uint256 s0 = M.toShares(a0, 0, 0);
        uint256 s = M.toShares(a, a0 + d, s0);
        uint256 out = M.toAssets(s0, a0 + d + a, s0 + s);
        assert(out <= a0 + d);
    }

    /// @dev A deposit never lowers the redemption value of shares that already exist.
    function check_deposit_doesNotDiluteHolders(uint256 a, uint256 A, uint256 S, uint256 h) public pure {
        if (!_in(a) || !_in(A) || !_inShares(S) || !_inShares(h)) return;
        if (h > S) return;
        uint256 s = M.toShares(a, A, S);
        assert(M.toAssets(h, A + a, S + s) >= M.toAssets(h, A, S));
    }

    /// @dev A redemption never lowers the redemption value of the remaining shares.
    function check_redeem_doesNotDiluteHolders(uint256 s, uint256 A, uint256 S, uint256 h) public pure {
        if (!_inShares(s) || !_in(A) || !_inShares(S) || !_inShares(h)) return;
        if (s > S || h > S - s) return;
        uint256 out = M.toAssets(s, A, S);
        assert(M.toAssets(h, A - out, S - s) >= M.toAssets(h, A, S));
    }
}

/// @notice Multi-step properties for assets below 2^16 and shares below 2^36.
contract ShareMathSym16Test is ShareMathSymBase {
    function _bits() internal pure override returns (uint256) {
        return 16;
    }
}

/// @notice Multi-step properties for assets below 2^32 and shares below 2^52.
contract ShareMathSym32Test is ShareMathSymBase {
    function _bits() internal pure override returns (uint256) {
        return 32;
    }
}

/// @notice The undecided properties, for assets below 2^16 and shares below 2^36.
contract ShareMathOpenSym16Test is ShareMathOpenBase {
    function _bits() internal pure override returns (uint256) {
        return 16;
    }
}

/// @notice Rounding lemmas for the full supported range, with no bound on operand width.
/// @dev The proof of "rounding favours the vault" is split so that each solver query is easy:
///
///        1. `mulDivDown(x, y, d)` returns q = p / d, where p is the product x * y modulo 2^256,
///           and q * d <= p. For any p and d != 0 the quotient also satisfies p - q * d < d.
///           Checked for all 256-bit x, y, p and d != 0.
///        2. Inside the supported range, `toShares(a, A, S)` is `mulDivDown(a, S + V, A + 1)` and
///           `toAssets(s, A, S)` is `mulDivDown(s, A, S + V)`.
///        3. Inside the supported range every factor is below 2^128 and one factor of each
///           product is below 2^127, so p is the true product (2^127 * 2^128 = 2^255 < 2^256).
///           The factor bounds are checked here; the final multiplication of the two bounds is
///           ordinary arithmetic and is not a solver result.
///
///      Together: s * (A + 1) <= a * (S + V) < (s + 1) * (A + 1) for deposits and
///      out * (S + V) <= s * A < (out + 1) * (S + V) for redemptions, over the whole range.
contract ShareMathLemmaSymTest is SymTest {
    uint256 internal constant V = 1e6;
    uint256 internal constant MAX = (uint256(1) << 127) - 1;

    function _mul(uint256 a, uint256 b) internal pure returns (uint256 c) {
        unchecked {
            c = a * b;
        }
    }

    function check_mulDivDown_quotientTimesDivisorAtMostProduct(uint256 x, uint256 y, uint256 d) public pure {
        if (d == 0) return;
        uint256 q = M.mulDivDown(x, y, d);
        assert(_mul(q, d) <= _mul(x, y));
    }

    /// @dev `mulDivDown` is the EVM quotient of the wrapped product by `d`.
    function check_mulDivDown_isQuotientOfProduct(uint256 x, uint256 y, uint256 d) public pure {
        if (d == 0) return;
        assert(M.mulDivDown(x, y, d) == _mul(x, y) / d);
    }

    /// @dev Arithmetic lemma about the EVM quotient itself (no library code involved): for any
    ///      p and any d != 0, the quotient q = p / d satisfies q * d <= p and p - q * d < d.
    ///      With the previous check this gives the remainder bound for `mulDivDown`.
    function check_evmQuotient_remainderBelowDivisor(uint256 p, uint256 d) public pure {
        if (d == 0) return;
        uint256 q = p / d;
        assert(_mul(q, d) <= p);
        assert(p - _mul(q, d) < d);
    }

    function check_toShares_isMulDivDown(uint256 a, uint256 A, uint256 S) public pure {
        if (a > MAX || A > MAX || S > MAX) return;
        assert(M.toShares(a, A, S) == M.mulDivDown(a, S + V, A + 1));
    }

    function check_toAssets_isMulDivDown(uint256 s, uint256 A, uint256 S) public pure {
        if (s > MAX || A > MAX || S > MAX) return;
        assert(M.toAssets(s, A, S) == M.mulDivDown(s, A, S + V));
    }

    /// @dev Factor bounds used in step 3, and non-zero divisors.
    function check_factorsAreBelow128Bits(uint256 x, uint256 A, uint256 S) public pure {
        if (x > MAX || A > MAX || S > MAX) return;
        assert(x < uint256(1) << 127);
        assert(A < uint256(1) << 127);
        assert(S + V < uint256(1) << 128);
        assert(A + 1 < uint256(1) << 128);
        assert(A + 1 != 0 && S + V != 0);
    }
}

/// @notice Range behaviour of the share arithmetic, with no bound on operand width.
contract ShareMathRangeSymTest is SymTest {
    uint256 internal constant MAX = (uint256(1) << 127) - 1;

    function ext_toShares(uint256 a, uint256 A, uint256 S) external pure returns (uint256) {
        return M.toShares(a, A, S);
    }

    function ext_toAssets(uint256 s, uint256 A, uint256 S) external pure returns (uint256) {
        return M.toAssets(s, A, S);
    }

    function check_maxAmountConstant() public pure {
        assert(M.MAX_AMOUNT == MAX);
    }

    /// @dev toShares reverts exactly when an argument is above MAX_AMOUNT. In particular it
    ///      never reverts (so never overflows or divides by zero) inside the supported range.
    function check_toShares_revertsExactlyOutsideRange(uint256 a, uint256 A, uint256 S) public view {
        bool inRange = a <= MAX && A <= MAX && S <= MAX;
        try this.ext_toShares(a, A, S) {
            assert(inRange);
        } catch {
            assert(!inRange);
        }
    }

    function check_toAssets_revertsExactlyOutsideRange(uint256 s, uint256 A, uint256 S) public view {
        bool inRange = s <= MAX && A <= MAX && S <= MAX;
        try this.ext_toAssets(s, A, S) {
            assert(inRange);
        } catch {
            assert(!inRange);
        }
    }
}
