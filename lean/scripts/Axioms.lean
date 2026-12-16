-- SPDX-License-Identifier: MIT
import HyperCoreVerified
/-!
Axiom audit. Every line of output must mention only `propext`, `Classical.choice` and
`Quot.sound`, or report that the theorem depends on no axioms.
-/
open HyperCoreVerified
-- ShareMath
#print axioms V_pos
#print axioms evmToShares_eq
#print axioms evmToAssets_eq
#print axioms toShares_mul_le
#print axioms lt_toShares_succ_mul
#print axioms toAssets_mul_le
#print axioms lt_toAssets_succ_mul
#print axioms toAssets_mul_shares_le
#print axioms toAssets_le_totalAssets
#print axioms deposit_then_redeem_le
#print axioms deposit_loss_bound
#print axioms sole_holder_redeems_at_most_prior_assets
#print axioms inflation_attack_never_profits
#print axioms deposit_does_not_dilute
#print axioms redeem_does_not_dilute
-- Tick
#print axioms atMostFiveFigures_iff
#print axioms ruleAt_iff_docValid
#print axioms exists_magnitude
#print axioms floorPx_zero_or_docValid
#print axioms floorPx_le
#print axioms floorPx_eq_self_of_docValid
-- Units
#print axioms mul_mod_word_of_lt_two_pow_64
#print axioms perp_notional_consistent
#print axioms spot_notional_consistent
-- Vault
#print axioms sum_update_add
#print axioms inv_init
#print axioms inv_step
#print axioms inv_of_reachable
#print axioms bal_le_supply_of_reachable
#print axioms all_shares_claim_le_total
