-- SPDX-License-Identifier: MIT
import Mathlib.Tactic.Ring
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.NormNum

/-!
# Share arithmetic of the reference vault

Exact statements over the natural numbers about the two conversion formulas of
`src/vault/ShareMath.sol`:

    toShares a A S = ⌊a * (S + V) / (A + 1)⌋        (shares minted for a deposit of `a`)
    toAssets s A S = ⌊s * A / (S + V)⌋              (assets paid for redeeming `s` shares)

with `V = 10^6` virtual shares, `A` the total assets and `S` the total shares.

The link to the Solidity code is made in two steps.

* Halmos checks (`test/symbolic/ShareMathSym.t.sol`) show that, for arguments in the supported
  range, the compiled functions return `evmToShares` and `evmToAssets` below: the EVM quotient of
  a product taken modulo `2^256`.
* `evmToShares_eq` and `evmToAssets_eq` in this file show that in the supported range nothing
  wraps, so the EVM expressions equal the exact formulas.

Everything after that is a statement about the exact formulas and holds for all natural numbers.
-/

namespace HyperCoreVerified

/-- Number of virtual shares (`ShareMath.VIRTUAL_SHARES`). -/
def V : ℕ := 10 ^ 6

/-- Largest supported argument (`ShareMath.MAX_AMOUNT`). -/
def maxAmount : ℕ := 2 ^ 127 - 1

/-- The EVM word modulus. -/
def wordModulus : ℕ := 2 ^ 256

/-- Shares minted for a deposit of `a`, given totals `A` and `S` before the deposit. -/
def toShares (a A S : ℕ) : ℕ := a * (S + V) / (A + 1)

/-- Assets paid for redeeming `s` shares, given totals `A` and `S` before the redemption. -/
def toAssets (s A S : ℕ) : ℕ := s * A / (S + V)

theorem V_pos : 0 < V := by unfold V; norm_num

/-! ## The EVM expressions equal the exact formulas in the supported range -/

/-- `ShareMath.mulDivDown` as EVM arithmetic: the product wraps modulo `2^256`. -/
def evmMulDivDown (x y d : ℕ) : ℕ := x * y % wordModulus / d

/-- `ShareMath.toShares` as EVM arithmetic (unchecked additions wrap modulo `2^256`). -/
def evmToShares (a A S : ℕ) : ℕ := evmMulDivDown a ((S + V) % wordModulus) ((A + 1) % wordModulus)

/-- `ShareMath.toAssets` as EVM arithmetic. -/
def evmToAssets (s A S : ℕ) : ℕ := evmMulDivDown s A ((S + V) % wordModulus)

/-- No intermediate value wraps for a deposit conversion in the supported range. -/
theorem evmToShares_eq {a A S : ℕ} (ha : a ≤ maxAmount) (hA : A ≤ maxAmount) (hS : S ≤ maxAmount) :
    evmToShares a A S = toShares a A S := by
  unfold evmToShares evmMulDivDown toShares
  unfold maxAmount at ha hA hS
  unfold V wordModulus
  have h1 : S + 10 ^ 6 < 2 ^ 128 := by omega
  have h2 : A + 1 < 2 ^ 256 := by omega
  have h3 : S + 10 ^ 6 < 2 ^ 256 := by omega
  have h4 : a * (S + 10 ^ 6) < 2 ^ 256 := by
    calc a * (S + 10 ^ 6) ≤ 2 ^ 127 * 2 ^ 128 :=
          Nat.mul_le_mul (by omega) (by omega)
      _ < 2 ^ 256 := by norm_num
  rw [Nat.mod_eq_of_lt h3, Nat.mod_eq_of_lt h2, Nat.mod_eq_of_lt h4]

/-- No intermediate value wraps for a redemption conversion in the supported range. -/
theorem evmToAssets_eq {s A S : ℕ} (hs : s ≤ maxAmount) (hA : A ≤ maxAmount) (hS : S ≤ maxAmount) :
    evmToAssets s A S = toAssets s A S := by
  unfold evmToAssets evmMulDivDown toAssets
  unfold maxAmount at hs hA hS
  unfold V wordModulus
  have h3 : S + 10 ^ 6 < 2 ^ 256 := by omega
  have h4 : s * A < 2 ^ 256 := by
    calc s * A ≤ 2 ^ 127 * 2 ^ 127 := Nat.mul_le_mul (by omega) (by omega)
      _ < 2 ^ 256 := by norm_num
  rw [Nat.mod_eq_of_lt h3, Nat.mod_eq_of_lt h4]

/-! ## Rounding -/

/-- Deposit rounding favours the vault. -/
theorem toShares_mul_le (a A S : ℕ) : toShares a A S * (A + 1) ≤ a * (S + V) :=
  Nat.div_mul_le_self _ _

/-- The deposit rounding error is less than one share. -/
theorem lt_toShares_succ_mul (a A S : ℕ) : a * (S + V) < (toShares a A S + 1) * (A + 1) :=
  (Nat.div_lt_iff_lt_mul (Nat.succ_pos A)).mp (Nat.lt_succ_self _)

/-- Redemption rounding favours the vault. -/
theorem toAssets_mul_le (s A S : ℕ) : toAssets s A S * (S + V) ≤ s * A :=
  Nat.div_mul_le_self _ _

/-- The redemption rounding error is less than one asset unit. -/
theorem lt_toAssets_succ_mul (s A S : ℕ) : s * A < (toAssets s A S + 1) * (S + V) :=
  (Nat.div_lt_iff_lt_mul (Nat.add_pos_right S V_pos)).mp (Nat.lt_succ_self _)

/-! ## Redemption never exceeds the pro-rata claim -/

/-- A redemption pays at most the exact pro-rata share of the total assets. -/
theorem toAssets_mul_shares_le (s A S : ℕ) : toAssets s A S * S ≤ s * A :=
  le_trans (Nat.mul_le_mul_left _ (Nat.le_add_right S V)) (toAssets_mul_le s A S)

/-- Redeeming at most the whole supply pays at most the total assets. -/
theorem toAssets_le_totalAssets {s A S : ℕ} (h : s ≤ S) : toAssets s A S ≤ A := by
  unfold toAssets
  apply Nat.div_le_of_le_mul
  have : s ≤ S + V := le_trans h (Nat.le_add_right S V)
  exact Nat.mul_le_mul_right A this

/-! ## Deposit followed by redemption -/

/-- Depositing `a` and immediately redeeming the minted shares returns at most `a`,
for every prior state of the vault. -/
theorem deposit_then_redeem_le (a A S : ℕ) :
    toAssets (toShares a A S) (A + a) (S + toShares a A S) ≤ a := by
  have h1 := toShares_mul_le a A S
  generalize toShares a A S = s at h1
  unfold toAssets
  apply Nat.div_le_of_le_mul
  nlinarith [h1]

/-- Inflation bound. For every prior state, the immediate loss `a - out` of a depositor
satisfies `(loss - 2) * V < A + 1`, that is `loss < (A + 1) / V + 2`, where `A` is the total
assets before the deposit. (Natural-number subtraction: the statement is trivial when the
loss is below 2.) -/
theorem deposit_loss_bound (a A S : ℕ) :
    (a - toAssets (toShares a A S) (A + a) (S + toShares a A S) - 2) * V < A + 1 := by
  have f1 := lt_toShares_succ_mul a A S
  have f2 := lt_toAssets_succ_mul (toShares a A S) (A + a) (S + toShares a A S)
  generalize toShares a A S = s at f1 f2
  generalize toAssets s (A + a) (S + s) = out at f2
  by_cases h : a ≤ out + 2
  · have : a - out - 2 = 0 := by omega
    rw [this]; omega
  · obtain ⟨L, hL⟩ : ∃ L, a = out + 2 + L := ⟨a - (out + 2), by omega⟩
    subst hL
    have e : out + 2 + L - out - 2 = L := by omega
    rw [e]
    have hLT : L * (S + V) < A + 1 := by nlinarith [f1, f2, Nat.zero_le (s * L), Nat.zero_le (S + V)]
    exact lt_of_le_of_lt (Nat.mul_le_mul_left L (Nat.le_add_left V S)) hLT

/-! ## First-depositor inflation attack -/

/-- If one party holds all `s₀` real shares of a vault with total assets `A₁`, then after any
deposit `a` by someone else, redeeming all `s₀` shares pays at most `A₁`: the holder cannot
take any of the newcomer's deposit. -/
theorem sole_holder_redeems_at_most_prior_assets (s₀ A₁ a : ℕ) :
    toAssets s₀ (A₁ + a) (s₀ + toShares a A₁ s₀) ≤ A₁ := by
  have f1 := lt_toShares_succ_mul a A₁ s₀
  generalize toShares a A₁ s₀ = s at f1
  unfold toAssets
  have hpos : 0 < s₀ + s + V := Nat.add_pos_right _ V_pos
  apply Nat.lt_succ_iff.mp
  apply (Nat.div_lt_iff_lt_mul hpos).mpr
  have hV : 1 ≤ V := V_pos
  have hAV : A₁ ≤ A₁ * V := Nat.le_mul_of_pos_right A₁ V_pos
  nlinarith [f1, hV, hAV, Nat.zero_le (a * V)]

/-- The inflation attack is never profitable. The attacker deposits `a₀` into an empty vault,
the total assets are then inflated by `d` (by any means), a victim deposits `a`, and the
attacker redeems everything. The attacker receives at most the `a₀ + d` it put in. -/
theorem inflation_attack_never_profits (a₀ d a : ℕ) :
    toAssets (toShares a₀ 0 0) (a₀ + d + a)
        (toShares a₀ 0 0 + toShares a (a₀ + d) (toShares a₀ 0 0)) ≤ a₀ + d :=
  sole_holder_redeems_at_most_prior_assets (toShares a₀ 0 0) (a₀ + d) a

/-! ## No dilution -/

/-- A deposit never lowers the redemption value of any amount `h` of existing shares. -/
theorem deposit_does_not_dilute (a A S h : ℕ) :
    toAssets h A S ≤ toAssets h (A + a) (S + toShares a A S) := by
  have g2 := toShares_mul_le a A S
  have g1 := toAssets_mul_le h A S
  generalize toShares a A S = s at g2
  generalize hq : toAssets h A S = q at g1
  unfold toAssets
  have hT : 0 < S + V := Nat.add_pos_right S V_pos
  have hpos : 0 < S + s + V := Nat.add_pos_right _ V_pos
  apply (Nat.le_div_iff_mul_le hpos).mpr
  have hsA : s * A ≤ a * (S + V) := by nlinarith [g2]
  have e1 : q * s * (S + V) ≤ h * a * (S + V) := by
    calc q * s * (S + V) = q * (S + V) * s := by ring
      _ ≤ h * A * s := Nat.mul_le_mul_right s g1
      _ = h * (s * A) := by ring
      _ ≤ h * (a * (S + V)) := Nat.mul_le_mul_left h hsA
      _ = h * a * (S + V) := by ring
  have e2 : q * s ≤ h * a := Nat.le_of_mul_le_mul_right e1 hT
  nlinarith [g1, e2]

/-- A redemption never lowers the redemption value of any amount `h` of the remaining
shares. -/
theorem redeem_does_not_dilute {s S : ℕ} (A h : ℕ) (hs : s ≤ S) :
    toAssets h A S ≤ toAssets h (A - toAssets s A S) (S - s) := by
  have g3 := toAssets_mul_le s A S
  have hout : toAssets s A S ≤ A := toAssets_le_totalAssets hs
  have g1 := toAssets_mul_le h A S
  generalize toAssets s A S = out at g3 hout
  generalize hq : toAssets h A S = q at g1
  obtain ⟨S', rfl⟩ : ∃ S', S = s + S' := ⟨S - s, by omega⟩
  obtain ⟨A', rfl⟩ : ∃ A', A = out + A' := ⟨A - out, by omega⟩
  have eS : s + S' - s = S' := by omega
  have eA : out + A' - out = A' := by omega
  rw [eS, eA]
  unfold toAssets
  have hT : 0 < s + S' + V := Nat.add_pos_right _ V_pos
  have hT' : 0 < S' + V := Nat.add_pos_right _ V_pos
  apply (Nat.le_div_iff_mul_le hT').mpr
  have hk : out * (S' + V) ≤ s * A' := by nlinarith [g3]
  have hAT : (out + A') * (S' + V) ≤ A' * (s + S' + V) := by nlinarith [hk]
  have e1 : q * (S' + V) * (s + S' + V) ≤ h * A' * (s + S' + V) := by
    calc q * (S' + V) * (s + S' + V) = q * (s + S' + V) * (S' + V) := by ring
      _ ≤ h * (out + A') * (S' + V) := Nat.mul_le_mul_right _ g1
      _ = h * ((out + A') * (S' + V)) := by ring
      _ ≤ h * (A' * (s + S' + V)) := Nat.mul_le_mul_left h hAT
      _ = h * A' * (s + S' + V) := by ring
  exact Nat.le_of_mul_le_mul_right e1 hT

end HyperCoreVerified
