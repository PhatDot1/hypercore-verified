# Review

What was checked, and how. The review was made by the authors. It is not an independent audit.

## 1. Proof record

| Question | Check |
|----------|-------|
| Is every property called proven discharged by a tool run? | `proofs/halmos-report.txt` is assembled by `proofs/run.sh` from one log per test contract, with the exact command and solver. `lean/scripts/check.sh` compiles the Lean files and reports the axioms of every theorem. |
| Can a check pass vacuously? | The vault step checks constrain successful executions only. A defect on the success path of deposit, redeem, report, deploy and the donation check is found by the mutation checks, so the success path is explored. The assumptions are listed in `proofs/PROPERTIES.md`. |
| Do loop bounds cut executions? | The only loop with a symbolic condition in the library, `CoreUnits._fiveFigureUnit`, runs at most 15 times (2^64 < 10^20); the bound is 20. The every-length checks branch on a symbolic length and run with bound 300. No recorded result line reports a bound. |
| Are solver timeouts read as results? | No. A timeout is reported as a timeout. With cvc5 in integer mode and a 60 second limit, two share-arithmetic queries that have a counterexample are not decided; Yices decides both. |
| What joins Halmos and Lean? | A Halmos bridge check proves that the compiled function equals a formula; Lean proves the property of the formula over the natural numbers, including absence of wrap-around in the supported range. That the two formulas are the same is read, not machine-checked. Each bridge check has a mutation check. |
| Whole-history statements | Halmos proves each step; Lean proves the induction over a model of the steps (`inv_of_reachable`). |

## 2. Mutation checks

`proofs/mutation_check.py` applies one defect to the library, runs the named Halmos check, and
restores the source. The check must fail. Output: `proofs/mutation-report.txt`, which lists every
defect, check, solver and outcome.

54 runs: 51 killed, 2 inconclusive, 1 survived. 51 distinct defects, each killed by at least one run.

- The inconclusive runs are timeouts of cvc5 in integer mode on "quotient rounds up" and "deposit
  without the virtual asset in the divisor". Both defects are killed by the same check with Yices.
- The surviving run is intended. A `floorWirePx` that returns its input passes the three direct
  checks (rounds down by less than one increment, leaves valid prices unchanged, never reverts),
  because none of them states that the result is valid. The bridge check
  `check_floorWirePx_matchesFormulaPerMagnitude` kills it.
- With each of those three defects applied, `forge test` fails without a solver.

## 3. Comparison with the primary sources

The documentation page "Interacting with HyperCore" and its two reference files were downloaded on
2026-12-15; the SHA-256 digests of `L1Read.sol` and `CoreWriter.sol` are in `docs/SOURCES.md`.

| Compared | Result |
|----------|--------|
| Action table (id, field order, Solidity types, code values, notes) against `CoreActionCodec.sol` | All 16 rows match: ids 1 to 13 and 15 to 17. The table has no action 14. |
| Every `struct` of `L1Read.sol`, normalised for whitespace and comments, against `CoreRead.sol` | Identical, except that the reference wraps two single values in structs (`Withdrawable`, `CoreUserExists`) and the library returns the bare value. The ABI encoding is the same. |
| The 21 address constants and the argument list of every `staticcall` | All match, including the order `(perp_dex_index, user)` of the account margin summary and the `uint16` index of `position` against `uint32` of `position2`. |
| Notes column of the action table against the NatSpec of the encoders | All reflected. |
| Perp index convention of the read precompiles | Not stated by the sources. Established by reads on both networks (`docs/BUILDER_DEX.md`, rules 1 to 4). |

## 4. Vault threat review

`ReferenceShareVault` is a reference implementation. The manager is trusted.

| # | Topic | Assessment | Evidence |
|---|-------|------------|----------|
| V1 | Asset address without code | The constructor reverts with `AssetNotContract`. | `test_constructor_rejectsAssetWithoutCode` |
| V2 | Inflation by donation | Excluded. The vault accounts for its assets internally. | Halmos: `check_donation_doesNotMovePrice` |
| V3 | Inflation through an inflated report | A depositor's immediate loss is below `(A + 1) / 10^6 + 2` units, and the attacker recovers no more than it put in. | Halmos + Lean: `deposit_loss_bound`, `inflation_attack_never_profits` |
| V4 | Rounding direction | Deposits round minted shares down; redemptions round paid assets down. There are no exact-output functions. | Halmos + Lean: `proofs/PROPERTIES.md` |
| V5 | Withdrawal above pro-rata | Excluded: `out * S <= s * A`. | Lean: `toAssets_mul_shares_le` |
| V6 | Deposit then immediate redemption for profit | Excluded over the full supported range. | Halmos + Lean: `deposit_then_redeem_le` |
| V7 | Reported value | The manager can report any external value and receives deployed assets. No bound limits a malicious manager. A report changes only the external value and the report time; deposits and redemptions are refused when the report is older than `maxReportAge`. | Halmos: `check_report_effects`; unit tests |
| V8 | Re-entrancy | Every state-changing function carries a lock; state is updated before the token call. | Tested (`test/unit/VaultReentrancy.t.sol`), not proven: the symbolic checks use a plain token. |
| V9 | Zero supply with non-zero assets | The next depositor's loss is within the bound of V3. The value attributed to the virtual shares cannot be withdrawn. | `test_zeroSupplyWithValue_lossWithinBound` |
| V10 | Zero assets with non-zero supply | A new depositor loses at most two units on immediate exit. | `test_zeroAssetsWithSupply_newDepositorIsNotDiluted` |
| V11 | Range | Total assets are capped at 2^112 - 1 and the share supply at 2^127 - 1. | Halmos: `check_toShares_revertsExactlyOutsideRange`, `check_maxAmountConstant`; Lean `supply_le_max` |
| V12 | Dust redemption | Redeeming shares worth less than one asset unit pays zero and burns the shares. | `test_redeem_dustSharesMayPayZero` |
| V13 | Fee-on-transfer and rebasing tokens | Not supported. | The solvency check assumes a plain token. |
| V14 | Liveness | A redemption is refused when idle assets do not cover it or the report is stale. | `test_redeem_limitedToIdleAssets` |

## 5. Library use

| Risk | Treatment |
|------|-----------|
| A raw precompile price or a lot count passed where a wire value (times 10^8) is expected | Both are `uint64`; the types do not prevent it. `src/examples/ExampleCoreTrader.sol` converts with `CoreUnits`. |
| A builder-dex asset id passed to a read precompile that takes a perp index | `CoreRead.positionOfAsset`, `markPxOfAsset`, `oraclePxOfAsset` convert; `CoreAssetIds.perpIndexOfAssetId` is proven. |
| `tryX` readers lose the forwarded gas on a failed precompile call | `rawRead` with a gas limit plus `decodeX`. |
| An outcome operation with a non-zero unused field is dropped by HyperCore | The generic encoder reverts; the typed encoders do not expose the field. |
| `floorWirePx` returns zero below the smallest increment; `evmToCoreWei` returns dust that the bridge burns | Both are return values the caller must read. |
| A USDC transfer between dexes whose wei amount is not a multiple of 100 has no effect | `encodeDexUsdcTransfer` takes the amount in perp units. |
| README snippets | Excerpts of `src/examples/ExampleCoreTrader.sol`, built by `forge build` and tested. |

## 6. Chain evidence

| Evidence | Where |
|----------|-------|
| Real CoreWriter payloads decode and re-encode byte for byte | `docs/SOURCES.md`, `test/fixtures/` |
| Testnet session on the default dex: emitted bytes equal the encoder output for every step; effect read back | `docs/TESTNET_RUN.md` |
| Testnet session on builder dexes: the same, 32 steps | `docs/BUILDER_DEX.md` |
| Read-only probes of the read precompiles on both networks | `docs/SOURCES.md`, `docs/builder-dex-probe-*.txt` |

Testnet acceptance is evidence about mainnet, not proof.
