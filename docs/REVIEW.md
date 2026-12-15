# Review

This document records a deliberately adversarial review of the repository, carried out on
2026-12-15 by the authors before the first release. It is **not an independent audit**: the people
(and tools) that wrote the code also reviewed it. Four readings were made, each from a different
point of view. Each section lists what was checked, what was found, and what was changed.

Sections 1 to 4 describe the first pass. A second pass on the same day closed the items that the
first pass had left as "not decided", "argument" or "bounded"; it is section 5. Where a finding of
the first pass was later resolved, the row says so under "Later".

## 1. Formal-methods reading

Question: is every property that the repository calls "proven" actually discharged by the solver
on the machine used for the report, with no vacuous pass, and are bounds and timeouts stated?

### Findings

| # | Finding | Action |
|---|---------|--------|
| F1 | Six of the bounded share-arithmetic checks did not finish within the solver timeout (cvc5 in integer mode; Yices and Bitwuzla were also tried on the rounding checks): the rounding check of each of the two conversions, the loss bound, the inflation attack, and the two no-dilution checks. An earlier draft of the properties table would have listed them with the others. | The rounding checks were replaced by a decomposition that the solver decides over the **full** supported range (`ShareMathLemmaSymTest`, steps L1 to L4 in `proofs/PROPERTIES.md`), with one remaining step (L5, a bounded product does not wrap) stated as an arithmetic argument because no solver decided it. The other four checks were moved to `ShareMathOpenSym16Test`, are reported as **not decided**, and are excluded from every count of proven properties. `ShareMath` gained a `mulDivDown` function so that the lemmas refer to library code. **Later:** L5 and the four properties are proven in Lean (section 5); the four undecided checks were removed. |
| F2 | The bound of the multi-step share checks hid the interesting case. All amounts were limited to 16 (or 32) bits, while the library uses 10^6 (about 2^20) virtual shares. With a share supply below 2^16 the virtual shares always dominate, so states in which real depositors hold most of the supply were outside the bound. | Share amounts are now bounded 20 bits above asset amounts (2^36 and 2^52). The two decided multi-step checks pass with the wider bound. |
| F3 | A deliberately false variant of a share-arithmetic property ("deposit then redeem returns exactly the deposit") was given to the solver as a probe. It timed out instead of producing a counterexample, while another false variant ("returns strictly less") failed immediately with a counterexample. So for this class of query a timeout carries no information in either direction. | Stated in `proofs/PROPERTIES.md`: "not decided" is neither a proof nor evidence of a defect. |
| F4 | The vault step checks constrain only executions in which the operation succeeds. If an assumption made every execution revert, they would pass vacuously. | Covered by mutation checks (below): a defect placed on the success path of deposit, redeem, report, deploy and the donation check is found, which shows the success path is explored. The assumptions are listed in `proofs/PROPERTIES.md` section 6. None of them is contradictory: `caller` is not the vault or the token, `receiver` is not the vault (this assumption was removed later, section 5, S4), a third account is distinct from both, and `idleAssets <= balance`. |
| F5 | The loop bound (`loop = 20` in `halmos.toml`) must not cut off executions. | The only loop with a symbolic condition in the library, `CoreUnits._fiveFigureUnit`, multiplies a limit by ten from 10^5 while the `uint64` argument is not below it; 2^64 is below 10^20, so it runs at most 15 times. Loops in test helpers have concrete bounds. Halmos reported no bound in any result line (`bounds: []`). |
| F6 | Three tick-rule checks written against the existential form of the rule ("p = m * 10^k for some k with m below 10^5") did not finish; one ran for 346 seconds. | They were moved to `UnitsOpenSymTest` and reported as not decided. A per-magnitude statement of the same rule, with the magnitude index as an extra symbolic input, is decided and is what the table calls proven. That the *result* of `floorWirePx` is a valid price is **not decided** in either form; the README says so. An idempotence check that produced 1841 paths and timed out was removed during development; idempotence is no longer claimed as proven. **Later:** validity of the result, idempotence and the existential form are proven with Halmos + Lean (section 5); `UnitsOpenSymTest` was removed. |
| F7 | Two notional-consistency checks (a product of two unknowns) time out. | Moved to `UnitsOpenSymTest`; a fuzz test was added (`testFuzz_notional_consistentWithWire`). **Later:** proven with Halmos + Lean (section 5). |
| F8 | The vault checks timed out with the solver used for everything else (including a plain share transfer), and passed in seconds with the Halmos default solver. A single-solver run would have reported four vault properties as timeouts, or, worse, a report assembled from different ad hoc runs would not be reproducible. | `proofs/run.sh` fixes the solver per test contract and records the exact command in the report. **Later:** the vault solver was changed from Yices to Bitwuzla (section 5, S4). |
| F9 | Dynamic data. The add-API-wallet checks cover name lengths 0, 1, 31, 32, 33, 64 and 65 only, canonical-decoding checks cover the exact length of each action only, and the read-decoder checks cover five response lengths per type. | Already stated in the test files; now stated per row in `proofs/PROPERTIES.md`. Other lengths are fuzzed. **Later:** extended to every name length up to 128 and every response length up to 256 (section 5); still bounded. |
| F10 | "Supply equals the sum of balances" and other whole-history statements are not single solver results: the solver proves each step, the induction is an argument. | Labelled as such in `proofs/PROPERTIES.md`. **Later:** the induction is a Lean theorem over a model of the steps (section 5). |

### Mutation checks (first pass)

The table below is the state after the first pass. The current list and outcomes, including the
mutants added in the second pass, are in section 5 and in `proofs/mutation-report.txt`.

For each headline property one or more defects were introduced into the library, the
corresponding Halmos check was run, and the source was restored. The check must fail. The script
is `proofs/mutation_check.py` and its output is `proofs/mutation-report.txt`.

| Property | Defect introduced | Check run | Outcome |
|----------|-------------------|-----------|---------|
| Action byte layout | `limitPx` and `sz` swapped in the limit order encoding | `check_limitOrder_layout_roundTrip` | Killed |
| Action id | Spot send encoded with id 14 instead of 6 | `check_spotSend_layout_roundTrip` | Killed |
| Code values | Time-in-force code off by one | `check_limitOrder_tifCodes` | Killed |
| Canonical decoding | Decoder accepts any non-zero word as a `bool` | `check_vaultTransfer_decode_isCanonical` | Killed |
| Read decoder: short response | Position decoder accepts 128 bytes | `check_decodePosition_len128`, `_len159` | Killed |
| Read decoder: field ranges | Range check of one field removed | `check_decodePosition_len160` | Killed |
| Precompile addresses | One address constant changed | `check_precompileAddresses` | Killed |
| Asset ids | Spot id off by one | `check_spotAssetId` | Killed |
| No silent truncation | Size conversion truncates to 64 bits instead of reverting | `check_lotsToWireSz_exact` | Killed |
| Price scaling | Perp price scaled with the spot exponent | `check_perpPxToWire_exact` | Killed |
| Wei conversion | Dust not reported | `check_evmToCoreWei_decomposition` | Killed |
| Tick rule | Six significant figures accepted | `check_isValidWirePx_matchesRulePerMagnitude` | Killed |
| Tick rule | `floorWirePx` returns its input unchanged | the three proven `floorWirePx` checks | **Survived** (see M1) |
| Rounding favours the vault | Quotient rounds up | `check_mulDivDown_*` with cvc5 in integer mode | Inconclusive (timeout, twice); **killed** with Yices |
| Rounding favours the vault | Quotient too large by one | `check_mulDivDown_*` | Killed |
| Conversion formulas | Deposit uses `S + V + 1` | `check_toShares_isMulDivDown` | Killed |
| Withdrawal at most pro-rata | Redemption uses `A + 1` | `check_toAssets_isMulDivDown` | Killed |
| Supported range | Range check of one argument removed | `check_toShares_revertsExactlyOutsideRange` | Killed |
| Deposit then redeem never profits | Deposit mints 2 * 10^6 extra shares | `check_depositThenRedeem_neverProfits` (16-bit) | Killed |
| Vault accounting | Deposit credits one unit too many | `check_deposit_effects` | Killed |
| Supply consistency | Redeem does not reduce the supply | `check_redeem_effects` | Killed |
| Solvency | Redeem pays without reducing idle assets | `check_redeem_effects` | Killed |
| Donations | Total assets read from the token balance | `check_donation_doesNotMovePrice` | Killed |
| Access control | Deploy without the manager check | `check_deploy_effects` | Killed |
| Total assets cap | Report without the cap | `check_report_effects` | Killed |

25 defects: 23 killed, 1 survived, 1 killed only with a second solver.

**M1, a real gap found by the mutation checks.** A `floorWirePx` that returns its input unchanged
passes all three `floorWirePx` checks that the solver decides ("rounds down by less than one
increment", "leaves valid prices unchanged", "never reverts"). Those three statements do not say
that the result is a valid price. The statements that do say it are the ones the solver does not
decide (`UnitsOpenSymTest`). The Foundry tests do catch this defect: with it applied,
`test_floorWirePx_examples` and `testFuzz_floorWirePx_isGreatestValidBelow` fail. Consequence for
the claims at that time: "`floorWirePx` returns a valid price" was tested, not proven. **Later:**
the bridge check `check_floorWirePx_matchesFormulaPerMagnitude` was added; it kills this mutant
(section 5), and validity of the result is proven in Lean from the bridged formula.

**M2.** The defect "quotient rounds up" was not found by cvc5 in integer mode within 60 seconds
(the query has a counterexample, the solver did not produce it) and was found by Yices
immediately. A pass reported by cvc5 in integer mode is a completed proof of unsatisfiability and
is not weakened by this, but it shows that this solver configuration is slow at finding
counterexamples for non-linear queries, which is one more reason not to read anything into a
timeout.

The Halmos loop-bound warning was also exercised deliberately: running one tick check with
`--loop 3` produced the warning "paths have not been fully explored due to the loop unrolling
bound", and the recorded runs with `loop = 20` produced no such warning.

## 2. Protocol-engineer reading

Question: does every action layout, precompile address and return struct match the primary
sources, field by field?

Method. The documentation page "Interacting with HyperCore" and the two attached reference files
were downloaded again on 2026-12-15. The SHA-256 digests of `L1Read.sol` and `CoreWriter.sol` are
the ones recorded in `docs/SOURCES.md`. Then:

- the action table (id, field order, Solidity types, code values, notes) was compared row by row
  with the constants, encoder signatures and `abi.encode` argument lists of `CoreActionCodec.sol`;
- every `struct` of `L1Read.sol` was extracted, normalised for whitespace and comments, and
  compared mechanically with the structs of `CoreRead.sol`;
- the 21 address constants and the argument list of every `staticcall` in `L1Read.sol` were
  compared with `CoreRead.sol`.

### Findings

| # | Finding | Action |
|---|---------|--------|
| P1 | All 16 action rows match: ids 1 to 13 and 15 to 17, field order, types, and the code values of time in force, finalize variant, borrow-lend operation, abstraction and outcome operation. The table has no action 14. | None needed. |
| P2 | All structs are textually identical to the reference file, except that the reference wraps two single values in structs (`Withdrawable { uint64 }`, `CoreUserExists { bool }`) and the library returns the bare value. The ABI encoding of a struct with one static field is that field, so the decoding is the same. | None needed; noted here. |
| P3 | All 21 addresses and all argument encodings match, including the order `(perp_dex_index, user)` of the account margin summary and the `uint16` perp index of `position` versus `uint32` of `position2`. | None needed. |
| P4 | The notes column of the table (builder fee rate in tenths of a basis point, empty API wallet name, sub-account source, zero amount meaning "maximal", unused outcome fields, amount a multiple of the outcome size) was compared with the NatSpec of the encoders. | All are reflected. None needed. |
| P5 | `0x811` (borrow-lend user state) answered the probe with an error for the arguments tried, so no successful response was observed. Its layout is confirmed from the reference file only. | Already in `docs/SOURCES.md`; repeated in the README. **Later:** probed again with 30 argument encodings on mainnet and 13 on testnet; every one returned an error (section 5, S6). **Later still:** successful responses were observed once accounts with borrow-lend state were used (section 5, S6). |
| P6 | Nothing was observed in operation: no action was submitted, testnet was not probed (it was probed read-only later, section 5, S6), and the unit of USD-denominated fields is not given by the sources. | Stated in the README under "Items that could not be confirmed". The two negative-decimals conversions remain `@custom:unverified`. |

## 3. Vault security reading

Question: how would an attacker, or an unlucky sequence of events, take value from depositors of
`ReferenceShareVault`? Each item is either excluded by a check, bounded, or documented.

| # | Topic | Assessment | Evidence or action |
|---|-------|------------|--------------------|
| V1 | Asset address without code | **Defect found.** A call to an address without code succeeds with empty return data, which `_callAsset` accepts (to support tokens that return nothing). A vault deployed with such an asset would mint shares for free. | **Fixed**: the constructor now reverts with `AssetNotContract`. Unit test `test_constructor_rejectsAssetWithoutCode`. |
| V2 | First-depositor inflation by donation | Excluded. The vault accounts for its assets internally; tokens sent to it do not change `totalAssets()` or any preview. | Proven (Halmos): `check_donation_doesNotMovePrice`. |
| V3 | First-depositor inflation by other means | Without the manager, total assets rise only through deposits, which mint shares at the current price. With an inflated report (manager error or collusion) the virtual shares bound a depositor's immediate loss to less than `(A + 1) / 10^6 + 2` units, and the attacker cannot recover more than it put in. | First pass: not proven (fuzzed; Halmos checks not decided). **Later: proven** with Halmos + Lean, `deposit_loss_bound` and `inflation_attack_never_profits` (`proofs/PROPERTIES.md` section 5.2). |
| V4 | Rounding direction | Deposits round the minted shares down, redemptions round the paid assets down. There are no exact-output functions (`mint`, `withdraw`), which is where rounding up would be required, so there is no third path. | Proven (Halmos + Lean): `proofs/PROPERTIES.md` sections 5.1 and 5.2. |
| V5 | Withdrawal above pro-rata | Excluded: `out * S <= s * A`. | Same sections (`toAssets_mul_shares_le`); bounded direct check `check_redeem_neverExceedsProRata`. |
| V6 | Deposit then immediate redemption for profit | Excluded. | Proven (Halmos + Lean) over the full supported range, `deposit_then_redeem_le`; the direct Halmos check is kept for assets below 2^32 and shares below 2^52. |
| V7 | Reported-value manipulation | The manager is trusted. It can report any external value, and it receives deployed assets, so a malicious manager can take everything; no bound in this repository limits that. What the checks show is that a report changes only the external value and the report time, and that deposits and redemptions are refused when the report is older than `maxReportAge` (unless nothing is held outside). A wrong report shifts value between depositors who enter or leave before it is corrected. | `check_report_effects` (Halmos); `test_staleReport_blocksDepositAndRedeem`. Documented in the README. |
| V8 | Re-entrancy | Every state-changing function carries a lock, and state is updated before the token call. | **Added while preparing this review**: the lock, the hooked token mock and `test/unit/VaultReentrancy.t.sol`, which re-enters each of the six functions from a token hook during deposit, redeem, deploy and recall. Tested, not proven: the symbolic checks use a plain token. |
| V9 | Zero supply with non-zero assets (everyone redeemed and dust or a positive report remains) | The next depositor's loss is within the bound of V3; the value attributed to the virtual shares stays in the vault and cannot be withdrawn by anyone. | **Test added**: `test_zeroSupplyWithValue_lossWithinBound`. Documented as a limitation. |
| V10 | Zero assets with non-zero supply (a total loss was reported) | A new deposit mints at the collapsed price; the new depositor loses at most two units on immediate exit, and previous holders gain almost nothing. A large deposit can be refused by the share supply cap. | **Test added**: `test_zeroAssetsWithSupply_newDepositorIsNotDiluted`. |
| V11 | Decimals extremes | Total assets are capped at 2^112 - 1 and the share supply at 2^127 - 1 (**the supply cap was added while preparing this review**, so that every later conversion stays in the range where the arithmetic is exact and redemptions cannot revert for range reasons). For an 18-decimal token this allows about 5 * 10^15 whole tokens. After a large reported loss the share price falls, more shares are minted per unit, and deposits can hit the supply cap; redemptions are unaffected. For a token with very few decimals the rounding loss of up to about two units per round trip is not negligible in value. | `check_toShares_revertsExactlyOutsideRange`, `check_deposit_effects`; documented. |
| V12 | Dust redemption | Redeeming fewer shares than one asset unit is worth pays zero and burns the shares. The loss is below one unit. | **Test added**: `test_redeem_dustSharesMayPayZero`. Documented. |
| V13 | Fee-on-transfer, rebasing or otherwise non-standard asset tokens | Not supported. A token that delivers less than the nominal amount would make `idleAssets` exceed the balance. | Documented; the solvency check assumes a plain token. |
| V14 | Liveness | A redemption is refused when idle assets do not cover it or the report is stale. This is by design in a vault whose assets are elsewhere. | Documented; `test_redeem_limitedToIdleAssets`. |

## 4. Library-user reading

Question: can the API be misused easily, do the README examples compile, are the limitations
stated plainly?

| # | Finding | Action |
|---|---------|--------|
| U1 | README code must compile. | The README snippets are excerpts of `src/examples/ExampleCoreTrader.sol`, which is built by `forge build` and tested by `test/unit/ExampleCoreTrader.t.sol`. |
| U2 | The most likely misuse is passing a raw precompile price or a lot count where a wire value (times 10^8) is expected. | The example converts explicitly with `CoreUnits`; the README lists this first among the things a caller must know. The types cannot prevent it: both are `uint64`. |
| U3 | `tryX` readers do not protect against the gas loss of a failed precompile call. | Stated in the `CoreRead` header and in the README; `rawRead` with a gas limit plus `decodeX` is shown in the example. |
| U4 | An outcome operation with a non-zero unused field is silently dropped by HyperCore. | The generic encoder reverts on it and the typed encoders (`encodeSplitOutcome` and so on) do not expose the unused field. |
| U5 | `floorWirePx` returns zero for a price below the smallest increment; `evmToCoreWei` returns dust that the bridge burns. A caller who ignores either return value loses money. | Both are in the NatSpec; the example checks for zero. |
| U6 | The CI workflow referred to a file that does not exist, `halmos.toml` stated a different timeout from the one used, and build artefacts of the Windows shim were in the tree. | Fixed. |
| U7 | The CI workflow has not been confirmed to pass. | Stated in the README. |
| U8 | "Not audited" and the list of unproven properties must be impossible to miss. | First block of the README, and the Limitations section. |

## 5. Second pass: closing the open items

Question: for each item that the first pass left as "not decided", "argument", "bounded" or "not
observed", can a tool that runs on this machine prove it, and if not, why not?

Method. The SMT solvers did not decide the non-linear arithmetic. Each such property was split:
Halmos proves that the compiled function equals a formula (a bridge check), and Lean 4 with
mathlib proves the property of the formula over the natural numbers, including that nothing wraps
in the supported range. The chain and its one unchecked joint are described in
`proofs/PROPERTIES.md`.

| # | Item | Result |
|---|------|--------|
| S1 | Inflation loss bound, first-depositor attack, no dilution on deposit and on redemption (four checks that timed out) | Proven in Lean for the exact formulas (`deposit_loss_bound`, `inflation_attack_never_profits`, `deposit_does_not_dilute`, `redeem_does_not_dilute`), bridged by the Halmos lemma checks. Statement changes are listed in `proofs/PROPERTIES.md`, "Changes to statements". |
| S2 | Result of `floorWirePx` valid, idempotence, existential tick rule | New bridge check `check_floorWirePx_matchesFormulaPerMagnitude`; Lean `floorPx_zero_or_docValid`, `floorPx_eq_self_of_docValid`, `ruleAt_iff_docValid`, `exists_magnitude`. The mutant of M1 is now killed. |
| S3 | Notional consistency; the no-wrap step L5; full-range deposit-then-redeem and pro-rata | Lean `perp_notional_consistent`, `spot_notional_consistent`, `evmToShares_eq`, `evmToAssets_eq`, `deposit_then_redeem_le`, `toAssets_mul_shares_le`, with bridge checks. |
| S4 | Whole-history vault invariants | Lean induction over a transition system (`inv_of_reachable`). While matching the model to the checks, the assumption "receiver is not the vault" was removed from the Halmos checks. The redeem check then timed out with Yices in the case receiver = vault; it was split into two checks and the vault solver was changed to Bitwuzla, which decides all nine. The step checks now also assert the pre-conditions the model uses (shares at most the balance, amounts at most idle or external assets, supply at most the cap) and the two constants. **The correspondence between model and contract is by reading**, and is listed as not proven. |
| S5 | Dynamic lengths | Every add-API-wallet name length up to 128 bytes and every fixed-size response length up to 256 bytes, by branching on a symbolic length. A first run of these checks silently explored only 20 lengths: Halmos' loop bound applies to the repeated symbolic comparison, and it printed a warning. The bound was raised to 300 for the three test contracts with such checks and `proofs/run.sh` now copies any such warning into the report; the recorded run has none. (Raising it for every contract made the unit-conversion checks, which contain the library's one symbolic loop, several times slower, so the other contracts keep 20.) The five variable-size readers got their first symbolic checks (failed call, short response, well-formed response with bounded lengths). Unbounded lengths and malformed variable-size responses remain unproven: Halmos needs a concrete length for each case. |
| S6 | Precompile `0x811`; testnet | Read-only probes only. `0x811` returned an error for all 30 argument encodings tried on mainnet, including tokens for which `0x812` reports a reserve, and for all 13 on testnet. No successful response was observed at that point. Testnet otherwise matches mainnet (`docs/SOURCES.md`). **Closed later on 2026-12-15:** those probes used users without borrow-lend state. For the account of the testnet run after its first supply, and for a mainnet lender found in the sampled logs, `0x811` returns the four words of the reference file, and the library decoder accepts them (`test/unit/BorrowLendUserStateObserved.t.sol`). |

| S7 | "Never submitted to HyperCore" | True for mainnet; no longer true for testnet (end of this row). First closed as far as it goes without a key: 201 real CoreWriter payloads (13 of the 16 action ids) decode and re-encode byte for byte, and for ids 1, 3, 4, 6, 7, 13 and some of 11 a matching HyperCore record of the sender was found. Ids 2, 5, 8 never appeared; ids 9, 10, 12, 15, 16, 17 are "emitted only". An undocumented action id 14 was found on mainnet. A fork was checked and cannot settle the question (precompiles return empty data). A testnet harness was written and, later on 2026-12-15, run on testnet action by action: an effect on HyperCore testnet was observed for ids 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13 and 16 in a first session, and for ids 15 and 17 in a second one once the amounts were right (2.0 USDC for a first supply; 100000 `wei` per outcome share); none for id 8, which needs a token deployer (`docs/TESTNET_RUN.md`). The account, transaction hashes and block positions of that run are withheld and a few values in the published payloads are substituted, as that file states; the run can be repeated with any account using `script/TestnetSubmit.s.sol`. Nothing was submitted on mainnet; testnet acceptance is evidence about mainnet, not proof. |

Findings of the second pass about the method itself:

- **A silent bound.** S5 above: without reading the warning, "every length up to 256" would have
  been claimed on the strength of 20 lengths.
- **Solver dependence.** One vault check is decided by Bitwuzla and not by Yices or cvc5 in
  integer mode within 60 seconds. As before, a timeout carries no information.
- **The unchecked joint.** A Lean theorem says nothing about Solidity code. The Halmos bridge
  checks are what tie the two together, and the identity of the formulas on both sides is read,
  not checked. Each bridge check therefore has a mutation check.
- **Lean build mode.** The Lean files were compiled with `lean` directly against an existing
  mathlib build; `lake build` was not run.

### Mutation checks (current)

| Defect introduced | Check run | Solver | Outcome |
|---|---|---|---|
| Codec: swap limitPx and sz in the limit order encoding | `CodecSymTest`: `check_limitOrder_layout_roundTrip` | cvc5-int | Killed |
| Codec: wrong action id for spot send | `CodecSymTest`: `check_spotSend_layout_roundTrip` | cvc5-int | Killed |
| Codec: time-in-force code off by one | `CodecSymTest`: `check_limitOrder_tifCodes` | cvc5-int | Killed |
| Codec: decoder accepts a non-canonical bool | `CodecSymTest`: `check_vaultTransfer_decode_isCanonical` | cvc5-int | Killed |
| Read: position decoder accepts a short response | `ReadSymTest`: `check_decodePosition_len(128|159)` | bitwuzla | Killed |
| Read: position decoder skips the range check of one field | `ReadSymTest`: `check_decodePosition_len160` | bitwuzla | Killed |
| Read: position decoder rejects a well-formed 200-byte response (a length not among the five listed) | `ReadSymTest`: `check_decodePosition_everyLengthUpTo256` | bitwuzla | Killed |
| Read: variable-size readers accept a 40-byte response | `ReadDynamicSymTest`: `check_dynamicReaders_revertOnShortResponse` | cvc5-int | Killed |
| Read: variable-size readers ignore a failed call | `ReadDynamicSymTest`: `check_dynamicReaders_revertOnFailedCall` | cvc5-int | Killed |
| Read: perpAssetInfo reads the spot info precompile | `ReadDynamicSymTest`: `check_perpAssetInfo_returnsEncodedValue` | cvc5-int | Killed |
| Codec: add API wallet decoder skips the padding check for names longer than 96 bytes | `CodecSymTest`: `check_addApiWallet_decode_isCanonical_everyLengthUpTo128` | cvc5-int | Killed |
| Read: wrong precompile address | `ReadSymTest`: `check_precompileAddresses` | bitwuzla | Killed |
| Asset ids: wrong spot offset | `AssetIdsSymTest`: `check_spotAssetId` | cvc5-int | Killed |
| Units: size conversion truncates to 64 bits instead of reverting | `UnitsSymTest`: `check_lotsToWireSz_exact` | cvc5-int | Killed |
| Units: perp price scaled with the spot exponent | `UnitsSymTest`: `check_perpPxToWire_exact` | cvc5-int | Killed |
| Units: EVM to Core conversion drops the dust | `UnitsSymTest`: `check_evmToCoreWei_decomposition` | cvc5-int | Killed |
| Tick rule: six significant figures accepted | `UnitsSymTest`: `check_isValidWirePx_matchesRulePerMagnitude` | cvc5-int | Killed |
| Tick rule: floorWirePx returns its input unchanged (survives the three direct checks) | `UnitsSymTest`: `check_floorWirePx_(roundsDownWithinIncrement|fixesPricesThatPassIsValid|neverRevertsForValidDecimals)` | cvc5-int | Survived |
| Tick rule: floorWirePx returns its input unchanged (Lean bridge check) | `UnitsSymTest`: `check_floorWirePx_matchesFormulaPerMagnitude` | cvc5-int | Killed |
| Tick rule: increment takes the smaller of the two units (Lean bridge check) | `UnitsSymTest`: `check_floorWirePx_matchesFormulaPerMagnitude` | cvc5-int | Killed |
| Tick rule: floorWirePx maps zero to a non-zero price | `UnitsSymTest`: `check_floorWirePx_zero` | cvc5-int | Killed |
| Notional: wire notional divided by the wrong scale (Lean bridge check) | `UnitsSymTest`: `check_wireNotionalDown_isQuotientOfProduct` | cvc5-int | Killed |
| Notional: perp notional off by one (Lean bridge check) | `UnitsSymTest`: `check_rawNotional_isProduct` | cvc5-int | Killed |
| Notional: spot notional uses the price twice (Lean bridge check) | `UnitsSymTest`: `check_rawNotional_isProduct` | cvc5-int | Killed |
| Share math: quotient rounds up | `ShareMathLemmaSymTest`: `check_mulDivDown_(quotientTimesDivisorAtMostProduct|isQuotientOfProduct)` | cvc5-int | Inconclusive |
| Share math: quotient rounds up, second solver | `ShareMathLemmaSymTest`: `check_mulDivDown_(quotientTimesDivisorAtMostProduct|isQuotientOfProduct)` | yices | Killed |
| Share math: quotient too large by one | `ShareMathLemmaSymTest`: `check_mulDivDown_(quotientTimesDivisorAtMostProduct|isQuotientOfProduct)` | cvc5-int | Killed |
| Share math: deposit ignores the virtual asset in the divisor | `ShareMathLemmaSymTest`: `check_toShares_isMulDivDown` | cvc5-int | Killed |
| Share math: redemption pays from a virtual asset | `ShareMathLemmaSymTest`: `check_toAssets_isMulDivDown` | cvc5-int | Killed |
| Share math: range check removed | `ShareMathRangeSymTest`: `check_toShares_revertsExactlyOutsideRange` | cvc5-int | Killed |
| Share math: deposit rounds up (bounded deposit-then-redeem check) | `ShareMathSym16Test`: `check_depositThenRedeem_neverProfits` | cvc5-int | Killed |
| Share math: deposit without the virtual asset in the divisor (Lean bridge check) | `ShareMathLemmaSymTest`: `check_toShares_isMulDivDown` | cvc5-int | Inconclusive |
| Share math: virtual shares constant reduced to 1 (Lean bridge check) | `ShareMathLemmaSymTest`: `check_toShares_isMulDivDown|check_toAssets_isMulDivDown` | cvc5-int | Killed |
| Share math: supported range widened to 128 bits (no-wrap premise of the Lean proof) | `ShareMathRangeSymTest`: `check_maxAmountConstant` | cvc5-int | Killed |
| Vault: deposit credits one unit too many | `VaultSymTest`: `check_deposit_effects` | bitwuzla | Killed |
| Vault: redeem does not reduce the supply | `VaultSymTest`: `check_redeem_effects` | bitwuzla | Killed |
| Vault: redeem pays without reducing idle assets (insolvency) | `VaultSymTest`: `check_redeem_effects` | bitwuzla | Killed |
| Vault: total assets read from the token balance (donation moves the price) | `VaultSymTest`: `check_donation_doesNotMovePrice` | bitwuzla | Killed |
| Vault: deploy without the manager check | `VaultSymTest`: `check_deploy_effects` | bitwuzla | Killed |
| Vault: report without the total assets cap | `VaultSymTest`: `check_report_effects` | bitwuzla | Killed |
| Vault: deposit without the share supply cap (Lean invariant supply_le_max) | `VaultSymTest`: `check_deposit_effects` | bitwuzla | Killed |
| Vault: total assets cap raised (constant used by the Lean model) | `VaultSymTest`: `check_initialState` | bitwuzla | Killed |
| Vault: redeem to the vault itself skips the idle-asset reduction | `VaultSymTest`: `check_redeem_toVault_effects` | bitwuzla | Killed |
| Vault: transfer does not debit the sender | `VaultSymTest`: `check_transfer_effects` | bitwuzla | Killed |
| Share math: deposit without the virtual asset in the divisor, second solver | `ShareMathLemmaSymTest`: `check_toShares_isMulDivDown` | yices | Killed |

45 runs: 42 killed, 2 inconclusive, 1 survived. The whole set was run again on 2026-12-15 with the
same result, run for run; `proofs/mutation-report.txt` is the output of that second run and ends
with a summary that counts runs and distinct defects (42 defects, 42 killed by at least one run,
0 not killed).

- The two inconclusive runs are solver timeouts of `cvc5-int` on a query that has a counterexample
  ("quotient rounds up" and "deposit without the virtual asset in the divisor"). The same two
  defects are killed when the same check is run with Yices; those are the two "second solver"
  rows.
- The one survivor is kept on purpose. It is the defect of M1 (`floorWirePx` returns its input)
  run against the three direct `floorWirePx` checks of the first pass, which it still survives.
  The same defect is killed by the bridge check `check_floorWirePx_matchesFormulaPerMagnitude`
  (next row of the table).
- Counting each defect once: 42 distinct defects, every one killed by at least one check.
- None of the three is an equivalent mutant: each changes observable behaviour and each is killed
  by a symbolic check (the Yices rows and the bridge-check row above). They are also detected without a solver: with
  each of the three defects applied in turn, `forge test` (symbolic tests excluded) failed, with
  4, 5 and 1 failing tests respectively (among them `test_floorWirePx_examples`,
  `test_inflationAttack_isUnprofitable`); checked on 2026-12-15, sources restored afterwards.
- What stays true: with `cvc5-int` and a 60 second limit, the two share-arithmetic queries are
  not decided when a counterexample exists. The recorded passing runs of the same checks use
  `cvc5-int`; a timeout there would be reported as a timeout, not as a pass.

## Summary of changes made by this review

- `ShareMath`: explicit supported range (`MAX_AMOUNT`), `mulDivDown`, full-range rounding lemmas in
  place of bounded checks that did not finish.
- `ReferenceShareVault`: constructor rejects an asset without code; re-entrancy lock; share supply
  cap.
- Symbolic tests: undecided checks separated into `*Open*` contracts; share bounds widened;
  per-magnitude tick-rule checks added; solver fixed per contract in `proofs/run.sh`.
- New tests: re-entrancy, zero-supply and zero-asset states, dust redemption, asset without code,
  notional consistency fuzz.
- `proofs/mutation_check.py` and its report.
- Documentation: statuses in `proofs/PROPERTIES.md` distinguish proven, not decided, tested and
  argument; README limitations rewritten to match.

Second pass:

- `lean/`: Lean 4 proofs of the share arithmetic, the tick rule, notional consistency and the
  vault invariants, with a check script and an axiom report.
- Symbolic tests: bridge checks for the Lean proofs; the eleven undecided checks removed;
  every-length checks; `ReadDynamicSymTest`; redeem with the vault as receiver; vault solver
  changed to Bitwuzla; loop bound 300 for the every-length contracts and bound warnings recorded.
- `proofs/mutation_check.py`: mutants for every new check.
- No change to the library source under `src/` was needed in the second pass.
