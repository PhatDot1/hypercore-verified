-- SPDX-License-Identifier: MIT
import Mathlib.Tactic.Ring
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.NormNum

/-!
# The price tick rule

HyperCore accepts a price with at most `MAX_DECIMALS - szDecimals` decimal places and, unless it
is an integer, at most five significant figures. In wire units (the price times `10^8`) a price
`p` is therefore valid when

* `p` is positive,
* `p` is a multiple of the decimal-place unit `dec` (a power of ten, at most `10^8`), and
* `p` is a multiple of `10^8` (an integer price), or `p = m * 10^j` for some `j` and some
  `m < 10^5` (at most five significant figures).

This is `DocValid`. The last clause is an existential statement, which the SMT solvers used by
Halmos do not decide. Halmos instead proves that the compiled `isValidWirePx` and `floorWirePx`
equal `RuleAt` and `floorPx` below for a price of a given magnitude `k`. This file proves that
those per-magnitude formulas are equivalent to the documented rule.
-/

namespace HyperCoreVerified

/-- `p = m * 10^j` with `m < 10^5`: at most five significant figures. -/
def AtMostFiveFigures (p : ℕ) : Prop := ∃ j m : ℕ, p = m * 10 ^ j ∧ m < 10 ^ 5

/-- `p` has `5 + k` digits; `k = 0` also covers shorter numbers. -/
def HasMagnitude (k p : ℕ) : Prop := (k = 0 ∨ 10 ^ (4 + k) ≤ p) ∧ p < 10 ^ (5 + k)

/-- The documented rule, with the significant-figure clause in its existential form. -/
def DocValid (dec p : ℕ) : Prop := 0 < p ∧ p % dec = 0 ∧ (p % 10 ^ 8 = 0 ∨ AtMostFiveFigures p)

/-- The rule for a price of magnitude `k`, as Halmos proves it for `isValidWirePx`. -/
def RuleAt (k dec p : ℕ) : Prop := 0 < p ∧ p % dec = 0 ∧ (p % 10 ^ 8 = 0 ∨ p % 10 ^ k = 0)

/-- The price increment at magnitude `k`, as in `CoreUnits.wirePxIncrement`. -/
def increment (k dec : ℕ) : ℕ := if 10 ^ 8 ≤ 10 ^ k then 10 ^ 8 else if dec < 10 ^ k then 10 ^ k else dec

/-- `CoreUnits.floorWirePx` for a price of magnitude `k`, as Halmos proves it. -/
def floorPx (k dec p : ℕ) : ℕ := p - p % increment k dec

private theorem ten_pow_pos (n : ℕ) : 0 < 10 ^ n := Nat.pow_pos (by norm_num)

private theorem pow_le_of_lt {a b : ℕ} (h : 10 ^ a < 10 ^ b) : a ≤ b := by
  by_contra hc
  have : 10 ^ b ≤ 10 ^ a := Nat.pow_le_pow_right (by norm_num) (by omega)
  omega

/-- A multiple of `10^k` below `10^(5+k)` has at most five significant figures. -/
private theorem fiveFigures_of_dvd {k p : ℕ} (hd : 10 ^ k ∣ p) (hlt : p < 10 ^ (5 + k)) :
    AtMostFiveFigures p := by
  obtain ⟨c, rfl⟩ := hd
  refine ⟨k, c, by ring, ?_⟩
  have h : 10 ^ k * c < 10 ^ k * 10 ^ 5 := by
    have e : (10 : ℕ) ^ (5 + k) = 10 ^ k * 10 ^ 5 := by ring
    omega
  exact Nat.lt_of_mul_lt_mul_left h

/-- For a price of magnitude `k`, "at most five significant figures" means "multiple of
`10^k`". -/
theorem atMostFiveFigures_iff {k p : ℕ} (h : HasMagnitude k p) :
    AtMostFiveFigures p ↔ p % 10 ^ k = 0 := by
  constructor
  · rintro ⟨j, m, rfl, hm⟩
    apply Nat.mod_eq_zero_of_dvd
    by_cases hjk : k ≤ j
    · exact Dvd.dvd.mul_left (Nat.pow_dvd_pow 10 hjk) m
    · exfalso
      rcases h.1 with h0 | hlo
      · omega
      · have h1 : m * 10 ^ j < 10 ^ 5 * 10 ^ j := Nat.mul_lt_mul_of_pos_right hm (ten_pow_pos j)
        have h2 : (10 : ℕ) ^ 5 * 10 ^ j = 10 ^ (5 + j) := by ring
        have h3 : (10 : ℕ) ^ (5 + j) ≤ 10 ^ (4 + k) := Nat.pow_le_pow_right (by norm_num) (by omega)
        omega
  · intro hmod
    exact fiveFigures_of_dvd (Nat.dvd_of_mod_eq_zero hmod) h.2

/-- **The per-magnitude rule is the documented rule.** -/
theorem ruleAt_iff_docValid {k p : ℕ} (dec : ℕ) (h : HasMagnitude k p) :
    RuleAt k dec p ↔ DocValid dec p := by
  unfold RuleAt DocValid
  rw [atMostFiveFigures_iff h]

/-- Every non-zero 64-bit price has a magnitude between 0 and 15. -/
theorem exists_magnitude {p : ℕ} (hp : p < 2 ^ 64) : ∃ k, k ≤ 15 ∧ HasMagnitude k p := by
  have hex : ∃ k, p < 10 ^ (5 + k) := ⟨15, by norm_num; omega⟩
  refine ⟨Nat.find hex, Nat.find_min' hex (by norm_num; omega), ?_, Nat.find_spec hex⟩
  by_cases h0 : Nat.find hex = 0
  · exact Or.inl h0
  · right
    have hmin := Nat.find_min hex (m := Nat.find hex - 1) (by omega)
    have e : 5 + (Nat.find hex - 1) = 4 + Nat.find hex := by omega
    rw [e] at hmin
    omega

/-- The increment is a power of ten and the decimal-place unit divides it. -/
private theorem increment_spec {k e : ℕ} (he : e ≤ 8) :
    10 ^ e ∣ increment k (10 ^ e) ∧
      (increment k (10 ^ e) = 10 ^ 8 ∨ 10 ^ k ∣ increment k (10 ^ e)) := by
  unfold increment
  by_cases h1 : 10 ^ 8 ≤ 10 ^ k
  · simp only [h1, ↓reduceIte]
    exact ⟨Nat.pow_dvd_pow 10 he, Or.inl trivial⟩
  · simp only [h1, ↓reduceIte]
    by_cases h2 : 10 ^ e < 10 ^ k
    · simp only [h2, ↓reduceIte]
      exact ⟨Nat.pow_dvd_pow 10 (pow_le_of_lt h2), Or.inr (dvd_refl _)⟩
    · simp only [h2, ↓reduceIte]
      refine ⟨dvd_refl _, Or.inr (Nat.pow_dvd_pow 10 ?_)⟩
      by_contra hc
      have : 10 ^ e < 10 ^ k := Nat.pow_lt_pow_right (by norm_num) (by omega)
      exact h2 this

/-- **The result of `floorWirePx` is zero or a valid price under the documented rule.**
`dec = 10^e` is the decimal-place unit (`e ≤ 8`) and `k` is the magnitude of the input. -/
theorem floorPx_zero_or_docValid {k e p : ℕ} (he : e ≤ 8) (h : HasMagnitude k p) :
    floorPx k (10 ^ e) p = 0 ∨ DocValid (10 ^ e) (floorPx k (10 ^ e) p) := by
  by_cases hr : floorPx k (10 ^ e) p = 0
  · exact Or.inl hr
  · right
    obtain ⟨hdec, hfig⟩ := increment_spec (k := k) he
    have hdvd : increment k (10 ^ e) ∣ floorPx k (10 ^ e) p := Nat.dvd_sub_mod p
    have hle : floorPx k (10 ^ e) p ≤ p := Nat.sub_le _ _
    refine ⟨Nat.pos_of_ne_zero hr, Nat.mod_eq_zero_of_dvd (dvd_trans hdec hdvd), ?_⟩
    rcases hfig with h8 | hk
    · left
      rw [h8] at hdvd
      exact Nat.mod_eq_zero_of_dvd hdvd
    · right
      exact fiveFigures_of_dvd (dvd_trans hk hdvd) (lt_of_le_of_lt hle h.2)

/-- `floorWirePx` rounds down. -/
theorem floorPx_le (k dec p : ℕ) : floorPx k dec p ≤ p := Nat.sub_le _ _

/-- **A valid price is a fixed point of `floorWirePx`.** Here `k` is the magnitude of the price
itself. Together with `floorPx_zero_or_docValid` this gives idempotence: flooring the result
of a floor (at the magnitude of that result) changes nothing. -/
theorem floorPx_eq_self_of_docValid {k e p : ℕ} (h : HasMagnitude k p)
    (hv : DocValid (10 ^ e) p) : floorPx k (10 ^ e) p = p := by
  obtain ⟨_, hdec, hfig⟩ := hv
  have hk : p % 10 ^ 8 = 0 ∨ p % 10 ^ k = 0 := by
    rcases hfig with h8 | h5
    · exact Or.inl h8
    · exact Or.inr ((atMostFiveFigures_iff h).mp h5)
  have hmod : p % increment k (10 ^ e) = 0 := by
    unfold increment
    by_cases h1 : 10 ^ 8 ≤ 10 ^ k
    · simp only [h1, ↓reduceIte]
      rcases hk with h8 | hk'
      · exact h8
      · have h8k : 8 ≤ k := by
          by_contra hc
          have : 10 ^ k < 10 ^ 8 := Nat.pow_lt_pow_right (by norm_num) (by omega)
          omega
        exact Nat.mod_eq_zero_of_dvd
          (dvd_trans (Nat.pow_dvd_pow 10 h8k) (Nat.dvd_of_mod_eq_zero hk'))
    · simp only [h1, ↓reduceIte]
      by_cases h2 : 10 ^ e < 10 ^ k
      · simp only [h2, ↓reduceIte]
        rcases hk with h8 | hk'
        · have hk8 : k ≤ 8 := by
            by_contra hc
            have : 10 ^ 8 ≤ 10 ^ k := Nat.pow_le_pow_right (by norm_num) (by omega)
            exact h1 this
          exact Nat.mod_eq_zero_of_dvd
            (dvd_trans (Nat.pow_dvd_pow 10 hk8) (Nat.dvd_of_mod_eq_zero h8))
        · exact hk'
      · simp only [h2, ↓reduceIte]
        exact hdec
  unfold floorPx
  rw [hmod]
  rfl

end HyperCoreVerified
