-- SPDX-License-Identifier: MIT
import Mathlib.Tactic.Ring
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.NormNum

/-!
# Notional consistency

`CoreUnits` computes a notional in two ways: from raw units (`lots * rawPx`) and from wire
values (`wirePx * wireSz / 10^8`). Halmos proves the exact relations between raw and wire
values that appear as hypotheses below, and that the compiled notional functions are the EVM
product (and quotient) of their arguments. This file proves that the two notionals agree.
-/

namespace HyperCoreVerified

/-- A product of two 64-bit values does not wrap modulo `2^256`. -/
theorem mul_mod_word_of_lt_two_pow_64 {x y : ℕ} (hx : x < 2 ^ 64) (hy : y < 2 ^ 64) :
    x * y % 2 ^ 256 = x * y := by
  apply Nat.mod_eq_of_lt
  calc x * y ≤ 2 ^ 64 * 2 ^ 64 := Nat.mul_le_mul (by omega) (by omega)
    _ < 2 ^ 256 := by norm_num

/-- Perp: the wire notional (units of `10^-8`) is exactly 100 times the raw notional (units
of `10^-6`). The hypotheses are the exactness statements checked with Halmos for `lotsToWireSz`
and `perpPxToWire`. -/
theorem perp_notional_consistent {lots rawPx wireSz wirePx d : ℕ} (hd : d ≤ 6)
    (hsz : wireSz = lots * 10 ^ (8 - d)) (hpx : wirePx * 10 ^ (6 - d) = rawPx * 10 ^ 8) :
    wirePx * wireSz / 10 ^ 8 = lots * rawPx * 100 := by
  have e1 : (10 : ℕ) ^ 8 = 10 ^ (2 + d) * 10 ^ (6 - d) := by
    rw [← pow_add]; congr 1; omega
  have hpx' : wirePx = rawPx * 10 ^ (2 + d) := by
    have : wirePx * 10 ^ (6 - d) = rawPx * 10 ^ (2 + d) * 10 ^ (6 - d) := by
      rw [hpx, e1]; ring
    exact Nat.eq_of_mul_eq_mul_right (Nat.pow_pos (by norm_num)) this
  have e2 : (10 : ℕ) ^ (2 + d) * 10 ^ (8 - d) = 100 * 10 ^ 8 := by
    rw [← pow_add]
    have : 2 + d + (8 - d) = 10 := by omega
    rw [this]; norm_num
  subst hsz hpx'
  have : rawPx * 10 ^ (2 + d) * (lots * 10 ^ (8 - d)) = lots * rawPx * 100 * 10 ^ 8 := by
    calc rawPx * 10 ^ (2 + d) * (lots * 10 ^ (8 - d))
        = lots * rawPx * (10 ^ (2 + d) * 10 ^ (8 - d)) := by ring
      _ = lots * rawPx * 100 * 10 ^ 8 := by rw [e2]; ring
  rw [this]
  exact Nat.mul_div_cancel _ (by norm_num)

/-- Spot: the wire notional equals the raw notional (both in units of `10^-8`). -/
theorem spot_notional_consistent {lots rawPx wireSz wirePx d : ℕ} (hd : d ≤ 8)
    (hsz : wireSz = lots * 10 ^ (8 - d)) (hpx : wirePx * 10 ^ (8 - d) = rawPx * 10 ^ 8) :
    wirePx * wireSz / 10 ^ 8 = lots * rawPx := by
  have e1 : (10 : ℕ) ^ 8 = 10 ^ d * 10 ^ (8 - d) := by
    rw [← pow_add]; congr 1; omega
  have hpx' : wirePx = rawPx * 10 ^ d := by
    have : wirePx * 10 ^ (8 - d) = rawPx * 10 ^ d * 10 ^ (8 - d) := by
      rw [hpx, e1]; ring
    exact Nat.eq_of_mul_eq_mul_right (Nat.pow_pos (by norm_num)) this
  subst hsz hpx'
  have : rawPx * 10 ^ d * (lots * 10 ^ (8 - d)) = lots * rawPx * 10 ^ 8 := by
    calc rawPx * 10 ^ d * (lots * 10 ^ (8 - d))
        = lots * rawPx * (10 ^ d * 10 ^ (8 - d)) := by ring
      _ = lots * rawPx * 10 ^ 8 := by rw [← e1]
  rw [this]
  exact Nat.mul_div_cancel _ (by norm_num)

end HyperCoreVerified
