# Review

This document records a deliberately adversarial review of the repository, carried out on
2026-12-15 by the authors before the first release. It is **not an independent audit**: the people
(and tools) that wrote the code also reviewed it. Four readings were made, each from a different
point of view. Each section lists what was checked, what was found, and what was changed.

## 1. Formal-methods reading

Question: is every property that the repository calls "proven" actually discharged by the solver
on the machine used for the report, with no vacuous pass, and are bounds and timeouts stated?

### Findings

| # | Finding | Action |
|---|---------|--------|
| F1 | Six of the bounded share-arithmetic checks did not finish within the solver timeout (cvc5 in integer mode; Yices and Bitwuzla were also tried on the rounding checks): the rounding check of each of the two conversions, the loss bound, the inflation attack, and the two no-dilution checks. An earlier draft of the properties table would have listed them with the others. | The rounding checks were replaced by a decomposition that the solver decides over the **full** supported range (`ShareMathLemmaSymTest`, steps L1 to L4 in `proofs/PROPERTIES.md`), with one remaining step (L5, a bounded product does not wrap) stated as an arithmetic argument because no solver decided it. The other four checks were moved to `ShareMathOpenSym16Test`, are reported as **not decided**, and are excluded from every count of proven properties. `ShareMath` gained a `mulDivDown` function so that the lemmas refer to library code. |
| F2 | The bound of the multi-step share checks hid the interesting case. All amounts were limited to 16 (or 32) bits, while the library uses 10^6 (about 2^20) virtual shares. With a share supply below 2^16 the virtual shares always dominate, so states in which real depositors hold most of the supply were outside the bound. | Share amounts are now bounded 20 bits above asset amounts (2^36 and 2^52). The two decided multi-step checks pass with the wider bound. |
| F3 | A deliberately false variant of a share-arithmetic property ("deposit then redeem returns exactly the deposit") was given to the solver as a probe. It timed out instead of producing a counterexample, while another false variant ("returns strictly less") failed immediately with a counterexample. So for this class of query a timeout carries no information in either direction. | Stated in `proofs/PROPERTIES.md`: "not decided" is neither a proof nor evidence of a defect. |
| F4 | The vault step checks constrain only executions in which the operation succeeds. If an assumption made every execution revert, they would pass vacuously. | Covered by mutation checks (below): a defect placed on the success path of deposit, redeem, report, deploy and the donation check is found, which shows the success path is explored. The assumptions are listed in `proofs/PROPERTIES.md` section 6. None of them is contradictory: `caller` is not the vault or the token, `receiver` is not the vault, a third account is distinct from both, and `idleAssets <= balance`. |
| F5 | The loop bound (`loop = 20` in `halmos.toml`) must not cut off executions. | The only loop with a symbolic condition in the library, `CoreUnits._fiveFigureUnit`, multiplies a limit by ten from 10^5 while the `uint64` argument is not below it; 2^64 is below 10^20, so it runs at most 15 times. Loops in test helpers have concrete bounds. Halmos reported no bound in any result line (`bounds: []`). |
| F6 | Three tick-rule checks written against the existential form of the rule ("p = m * 10^k for some k with m below 10^5") did not finish; one ran for 346 seconds. | They were moved to `UnitsOpenSymTest` and reported as not decided. A per-magnitude statement of the same rule, with the magnitude index as an extra symbolic input, is decided and is what the table calls proven. That the *result* of `floorWirePx` is a valid price is **not decided** in either form; the README says so. An idempotence check that produced 1841 paths and timed out was removed during development; idempotence is no longer claimed as proven. |
| F7 | Two notional-consistency checks (a product of two unknowns) time out. | Moved to `UnitsOpenSymTest`; a fuzz test was added (`testFuzz_notional_consistentWithWire`). |
| F8 | The vault checks timed out with the solver used for everything else (including a plain share transfer), and passed in seconds with the Halmos default solver. A single-solver run would have reported four vault properties as timeouts, or, worse, a report assembled from different ad hoc runs would not be reproducible. | `proofs/run.sh` fixes the solver per test contract and records the exact command in the report. |
| F9 | Dynamic data. The add-API-wallet checks cover name lengths 0, 1, 31, 32, 33, 64 and 65 only, canonical-decoding checks cover the exact length of each action only, and the read-decoder checks cover five response lengths per type. | Already stated in the test files; now stated per row in `proofs/PROPERTIES.md`. Other lengths are fuzzed. |
| F10 | "Supply equals the sum of balances" and other whole-history statements are not single solver results: the solver proves each step, the induction is an argument. | Labelled as such in `proofs/PROPERTIES.md`. |

### Mutation checks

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
the claims: "`floorWirePx` returns a valid price" is **tested, not proven**, and the README and
`proofs/PROPERTIES.md` say so.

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
| P5 | `0x811` (borrow-lend user state) answered the probe with an error for the arguments tried, so no successful response was observed. Its layout is confirmed from the reference file only. | Already in `docs/SOURCES.md`; repeated in the README. |
| P6 | Nothing was observed in operation: no action was submitted, testnet was not probed, and the unit of USD-denominated fields is not given by the sources. | Stated in the README under "Items that could not be confirmed". The two negative-decimals conversions remain `@custom:unverified`. |

## 3. Vault security reading

Question: how would an attacker, or an unlucky sequence of events, take value from depositors of
`ReferenceShareVault`? Each item is either excluded by a check, bounded, or documented.

| # | Topic | Assessment | Evidence or action |
|---|-------|------------|--------------------|
| V1 | Asset address without code | **Defect found.** A call to an address without code succeeds with empty return data, which `_callAsset` accepts (to support tokens that return nothing). A vault deployed with such an asset would mint shares for free. | **Fixed**: the constructor now reverts with `AssetNotContract`. Unit test `test_constructor_rejectsAssetWithoutCode`. |
| V2 | First-depositor inflation by donation | Excluded. The vault accounts for its assets internally; tokens sent to it do not change `totalAssets()` or any preview. | Proven (Halmos): `check_donation_doesNotMovePrice`. |
| V3 | First-depositor inflation by other means | Without the manager, total assets rise only through deposits, which mint shares at the current price. With an inflated report (manager error or collusion) the virtual shares bound a depositor's immediate loss to less than `(A + 1) / 10^6 + 2` units, and the attacker cannot recover more than it put in. | **Not proven**: both statements are fuzzed (`test/fuzz/ShareMathFuzz.t.sol`) and unit tested; the Halmos checks are not decided (`ShareMathOpenSym16Test`). |
| V4 | Rounding direction | Deposits round the minted shares down, redemptions round the paid assets down. There are no exact-output functions (`mint`, `withdraw`), which is where rounding up would be required, so there is no third path. | Proven (Halmos) with one arithmetic argument: `proofs/PROPERTIES.md` section 5.1. |
| V5 | Withdrawal above pro-rata | Excluded: `out * S <= s * A`. | Same section; bounded direct check `check_redeem_neverExceedsProRata`. |
| V6 | Deposit then immediate redemption for profit | Excluded within the stated bounds. | Proven (Halmos) for assets below 2^32 and shares below 2^52; fuzzed over the full range. |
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
| U7 | The CI workflow has never run, and the install command contains a placeholder owner because the repository is not published. | Stated in the README. |
| U8 | "Not audited" and the list of unproven properties must be impossible to miss. | First block of the README, and the Limitations section. |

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
