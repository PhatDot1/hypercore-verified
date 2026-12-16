-- SPDX-License-Identifier: MIT
import Mathlib.Algebra.BigOperators.Group.Finset.Basic
import Mathlib.Algebra.Order.BigOperators.Group.Finset
import Mathlib.Data.Fintype.Basic
import Mathlib.Tactic.Linarith
import HyperCoreVerified.ShareMath

/-!
# Whole-history invariants of the reference vault

`ReferenceShareVault` is modelled as a transition system. A state records the accounting
variables of the contract, the share balance of every account, and the number of asset tokens
the contract holds. Each constructor of `Step` is one operation; its effect on the state is
exactly the effect that the corresponding Halmos check (`check_<operation>_effects` in
`test/symbolic/VaultSym.t.sol`) proves for the compiled contract, from an arbitrary state, for
an arbitrary caller and arbitrary arguments, whenever the call does not revert.

This file proves that four invariants hold in every state reachable from the initial state by
any finite sequence of such steps, in any order, by any callers. The induction over the
sequence, which a symbolic execution of single calls cannot perform, is done here.

What is not modelled: the amounts of shares and assets of a deposit or redemption are
arbitrary here (the invariants do not depend on the price), the asset token is a plain
ERC-20, and a reverted call is no step at all.
-/

namespace HyperCoreVerified

open Finset

variable {Acct : Type} [Fintype Acct] [DecidableEq Acct]

/-- `ReferenceShareVault.MAX_TOTAL_ASSETS`. -/
def totalAssetsCap : ℕ := 2 ^ 112 - 1

/-- The accounting state of the vault. -/
structure VaultState (Acct : Type) where
  /-- `idleAssets` -/
  idle : ℕ
  /-- `externalAssets` -/
  ext : ℕ
  /-- `totalSupply` -/
  supply : ℕ
  /-- `balanceOf` -/
  bal : Acct → ℕ
  /-- `asset.balanceOf(vault)` -/
  held : ℕ

/-- The state after construction. -/
def VaultState.init : VaultState Acct := ⟨0, 0, 0, fun _ => 0, 0⟩

/-- One successful operation. -/
inductive Step : VaultState Acct → VaultState Acct → Prop
  /-- `deposit`: `assets` enter, `shares` are minted to `receiver`. -/
  | deposit (σ : VaultState Acct) (receiver : Acct) (assets shares : ℕ)
      (hcap : σ.idle + assets + σ.ext ≤ totalAssetsCap) (hsup : σ.supply + shares ≤ maxAmount) :
      Step σ ⟨σ.idle + assets, σ.ext, σ.supply + shares,
        Function.update σ.bal receiver (σ.bal receiver + shares), σ.held + assets⟩
  /-- `redeem`: `shares` of `caller` are burned, `assets` leave. -/
  | redeem (σ : VaultState Acct) (caller : Acct) (shares assets : ℕ)
      (hs : shares ≤ σ.bal caller) (ha : assets ≤ σ.idle) :
      Step σ ⟨σ.idle - assets, σ.ext, σ.supply - shares,
        Function.update σ.bal caller (σ.bal caller - shares), σ.held - assets⟩
  /-- `redeem` with the vault itself as receiver: as `redeem`, but the tokens do not leave. -/
  | redeemToVault (σ : VaultState Acct) (caller : Acct) (shares assets : ℕ)
      (hs : shares ≤ σ.bal caller) (ha : assets ≤ σ.idle) :
      Step σ ⟨σ.idle - assets, σ.ext, σ.supply - shares,
        Function.update σ.bal caller (σ.bal caller - shares), σ.held⟩
  /-- `transfer`: the caller's balance is reduced, then the recipient's is increased. -/
  | transfer (σ : VaultState Acct) (caller dst : Acct) (shares : ℕ) (hs : shares ≤ σ.bal caller) :
      Step σ ⟨σ.idle, σ.ext, σ.supply,
        Function.update (Function.update σ.bal caller (σ.bal caller - shares)) dst
          (Function.update σ.bal caller (σ.bal caller - shares) dst + shares), σ.held⟩
  /-- `report`: the manager sets the external value. -/
  | report (σ : VaultState Acct) (newExt : ℕ) (hcap : σ.idle + newExt ≤ totalAssetsCap) :
      Step σ ⟨σ.idle, newExt, σ.supply, σ.bal, σ.held⟩
  /-- `deploy`: assets move from the vault to the manager. -/
  | deploy (σ : VaultState Acct) (assets : ℕ) (ha : assets ≤ σ.idle) :
      Step σ ⟨σ.idle - assets, σ.ext + assets, σ.supply, σ.bal, σ.held - assets⟩
  /-- `recall`: assets move from the manager back to the vault. -/
  | recallAssets (σ : VaultState Acct) (assets : ℕ) (ha : assets ≤ σ.ext) :
      Step σ ⟨σ.idle + assets, σ.ext - assets, σ.supply, σ.bal, σ.held + assets⟩
  /-- Tokens sent directly to the vault by anyone. -/
  | donate (σ : VaultState Acct) (amount : ℕ) :
      Step σ ⟨σ.idle, σ.ext, σ.supply, σ.bal, σ.held + amount⟩

/-- States reachable from the initial state by finitely many steps. -/
inductive Reachable : VaultState Acct → Prop
  | init : Reachable VaultState.init
  | step {σ τ : VaultState Acct} : Reachable σ → Step σ τ → Reachable τ

/-- The invariants. -/
structure Inv (σ : VaultState Acct) : Prop where
  /-- The share supply is the sum of all share balances. -/
  supply_eq_sum : σ.supply = ∑ x, σ.bal x
  /-- Solvency: the vault holds at least the tokens it accounts for as idle. -/
  idle_le_held : σ.idle ≤ σ.held
  /-- Total assets are within the cap. -/
  total_le_cap : σ.idle + σ.ext ≤ totalAssetsCap
  /-- The share supply is within the supported range of the share arithmetic. -/
  supply_le_max : σ.supply ≤ maxAmount

/-- Changing one balance changes the sum by the same amount. -/
theorem sum_update_add (f : Acct → ℕ) (i : Acct) (b : ℕ) :
    ∑ x, Function.update f i b x + f i = ∑ x, f x + b := by
  have h1 := Finset.add_sum_erase Finset.univ (Function.update f i b) (Finset.mem_univ i)
  have h2 := Finset.add_sum_erase Finset.univ f (Finset.mem_univ i)
  have h3 : ∑ x ∈ Finset.univ.erase i, Function.update f i b x = ∑ x ∈ Finset.univ.erase i, f x :=
    Finset.sum_congr rfl (fun x hx => Function.update_of_ne (Finset.ne_of_mem_erase hx) b f)
  rw [Function.update_self] at h1
  omega

omit [DecidableEq Acct] in
theorem inv_init : Inv (VaultState.init : VaultState Acct) :=
  ⟨by simp [VaultState.init], le_refl _, by simp [VaultState.init], by simp [VaultState.init]⟩

/-- Every step preserves the invariants. -/
theorem inv_step {σ τ : VaultState Acct} (hI : Inv σ) (h : Step σ τ) : Inv τ := by
  obtain ⟨h1, h2, h3, h4⟩ := hI
  cases h with
  | deposit receiver assets shares hcap hsup =>
    refine ⟨?_, ?_, ?_, hsup⟩
    · have := sum_update_add σ.bal receiver (σ.bal receiver + shares)
      simp only
      omega
    · simp only; omega
    · simp only; omega
  | redeem caller shares assets hs ha =>
    refine ⟨?_, ?_, ?_, ?_⟩
    · have := sum_update_add σ.bal caller (σ.bal caller - shares)
      simp only
      omega
    · simp only; omega
    · simp only; omega
    · simp only; omega
  | redeemToVault caller shares assets hs ha =>
    refine ⟨?_, ?_, ?_, ?_⟩
    · have := sum_update_add σ.bal caller (σ.bal caller - shares)
      simp only
      omega
    · simp only; omega
    · simp only; omega
    · simp only; omega
  | transfer caller dst shares hs =>
    refine ⟨?_, h2, h3, h4⟩
    have e1 := sum_update_add σ.bal caller (σ.bal caller - shares)
    have e2 := sum_update_add (Function.update σ.bal caller (σ.bal caller - shares)) dst
      (Function.update σ.bal caller (σ.bal caller - shares) dst + shares)
    simp only
    omega
  | report newExt hcap => exact ⟨h1, h2, hcap, h4⟩
  | deploy assets ha =>
    refine ⟨h1, ?_, ?_, h4⟩
    · simp only; omega
    · simp only; omega
  | recallAssets assets ha =>
    refine ⟨h1, ?_, ?_, h4⟩
    · simp only; omega
    · simp only; omega
  | donate amount =>
    refine ⟨h1, ?_, h3, h4⟩
    simp only; omega

/-- **The invariants hold in every reachable state.** -/
theorem inv_of_reachable {σ : VaultState Acct} (h : Reachable σ) : Inv σ := by
  induction h with
  | init => exact inv_init
  | step _ hstep ih => exact inv_step ih hstep

/-- In every reachable state no account holds more shares than the supply. -/
theorem bal_le_supply_of_reachable {σ : VaultState Acct} (h : Reachable σ) (x : Acct) :
    σ.bal x ≤ σ.supply := by
  rw [(inv_of_reachable h).supply_eq_sum]
  exact Finset.single_le_sum (fun _ _ => Nat.zero_le _) (Finset.mem_univ x)

omit [Fintype Acct] [DecidableEq Acct] in
/-- Redeeming the whole supply at once would pay at most the total assets. This is a property of
the formula and holds for every state of the model, reachable or not. -/
theorem all_shares_claim_le_total (σ : VaultState Acct) :
    toAssets σ.supply (σ.idle + σ.ext) σ.supply ≤ σ.idle + σ.ext :=
  toAssets_le_totalAssets (le_refl _)

end HyperCoreVerified
