# Review

What was examined, and how. The review was made by the author. It is not an independent audit.

Terms: "Checked (Halmos)" means symbolic execution of a test contract in `test/symbolic/`
(solc 0.8.28, cancun, optimizer 200 runs, no IR pipeline; `VaultSymTest` runs on `VaultHarness`
and `MockERC20`). "Lean theorem (model)" means a theorem about definitions written by hand in
`lean/`. "Tested" means Foundry unit, fuzz or invariant tests on the contracts under `src/`.
"Observed" means seen on chain for the values tried. `proofs/PROPERTIES.md` gives the domain of
each check.

## 1. Record of the runs

| Question | Answer |
|----------|--------|
| Where do the stated results come from? | `proofs/halmos-report.txt` is assembled by `proofs/run.sh` from one log per test contract; its header names the date, the commit, the tool versions, the compiler settings and the solver binaries with their SHA-256. `proofs/lean-report.txt` is the output of `lean/scripts/check.sh`, which compiles the Lean files, prints the axioms of each public theorem and compares the theorem names declared with the names audited. `proofs/mutation-report.txt` is the output of `proofs/mutation_check.py`. |
| Can a vault check pass without exploring the operation? | The checks of deposit, redeem, report, deploy and recall constrain executions in which the operation returns. Defects placed on those paths are detected by the mutation checks (section 2), so the paths are explored. The revert conditions that are checked in both directions are the staleness condition and the vault as receiver. The assumptions are listed in `proofs/PROPERTIES.md`, section 6.1. |
| Do loop bounds cut executions? | The one loop with a symbolic condition in the library, `CoreUnits._fiveFigureUnit`, runs at most 15 times (2^64 < 10^20); the bound is 20. The checks named "every length" branch on a symbolic length and run with bound 300. `proofs/run.sh` copies each bound warning of Halmos into the report. |
| How is a solver timeout reported? | As a timeout, counted as not passed. Three statements were not decided within the timeout and are not claimed as checked: the floor characterisation of `toShares` and `toAssets`, the remainder bound of `mulDivDown`, and validity of the result of `ceilWirePx`. Each is covered by fuzz tests; the first also by Lean theorems about the model formulas. |
| What connects the Halmos checks and the Lean model? | Correspondence checks compare a compiled function with the expression the Lean model uses. The Lean theorems are about that expression over the natural numbers, including absence of wrap-around in the supported range. That the Solidity assertion and the Lean definition are the same formula is established by reading. The correspondence checks restate the implementation and are not counted as properties. |
| Statements about sequences of operations | Halmos checks one operation from an arbitrary state of the harness. Lean has an induction over a hand-written model of the steps (`inv_of_reachable`). Invariant tests run random sequences on the contract. No tool connects the model to the contract. |

## 2. Mutation checks

`proofs/mutation_check.py` applies one defect to a file under `src/`, runs the named Halmos
check or Foundry tests, and restores the file. A defect is "killed" when the check or a test
fails. Output: `proofs/mutation-report.txt`, one line per defect with the check, the solver and
the outcome.

103 runs: 100 killed, 2 inconclusive (solver timeout), 1 survived. 99 distinct defects, 99 killed by at least one run, 0 not killed by any run.

- The two inconclusive runs are timeouts of cvc5 in integer mode (60 s per assertion in the
  mutation runs) on "quotient rounds up" and "deposit without the virtual asset in the divisor".
  The same check with Yices kills each of the two defects.
- The surviving run is intended. A `floorWirePx` that returns its input passes the three checks
  that state rounding down, fixed points and absence of reverts, because none of them states
  that the result is valid. `check_floorWirePx_matchesFormulaPerMagnitude` kills it.
- 24 of the runs use Foundry tests instead of a Halmos check.

The set covers the codec, the sender, the read decoders, the asset ids, the unit conversions,
the share arithmetic, the vault (price formula, staleness, re-entrancy lock, token calls,
deploy, recall, minimum amounts) and the two example contracts. It is a hand-written list; it is
not a coverage measure.

## 3. Comparison with the primary sources

The documentation page "Interacting with HyperCore" and its two reference files were downloaded
on 2026-12-15; the SHA-256 digests of `L1Read.sol` and `CoreWriter.sol` are in `docs/SOURCES.md`.

| Compared | Result |
|----------|--------|
| Action table (id, field order, Solidity types, code values, notes) against `CoreActionCodec.sol` | The 16 rows match: ids 1 to 13 and 15 to 17. The table has no action 14. |
| Each `struct` of `L1Read.sol`, normalised for whitespace and comments, against `CoreRead.sol` | Identical, except that the reference wraps two single values in structs (`Withdrawable`, `CoreUserExists`) and the library returns the bare value. The ABI encoding is the same. |
| The 21 address constants and the argument list of each `staticcall` | Match, including the order `(perp_dex_index, user)` of the account margin summary and the `uint16` index of `position` against `uint32` of `position2`. |
| Notes column of the action table against the NatSpec of the encoders | Reflected. |
| Perp index convention of the read precompiles | Not stated by the sources. Observed by reads on both networks (`docs/BUILDER_DEX.md`, rules 1 to 4). |

The comparison was made by reading and with a text diff of the struct definitions. It is not
repeated by a test.

## 4. Reference vault

`ReferenceShareVault` is a reference example of share accounting for a vault whose assets are
partly held elsewhere. It is not a production design. The manager is trusted.

| # | Topic | Statement | Basis |
|---|-------|-----------|-------|
| V1 | Asset address without code | The constructor reverts with `AssetNotContract`. | Tested: `test_constructor_rejectsAssetWithoutCode` |
| V2 | Donation | Tokens sent to the vault change no accounting variable and no preview. | Checked (Halmos): `check_donation_doesNotMovePrice` |
| V3 | Inflated report before a deposit | In the model, a depositor's immediate loss is below `(A + 1) / 10^6 + 2` units, and a sole holder who redeems after another account's deposit receives at most the total assets from before that deposit. The scope of the second statement is one holder of the whole supply and one deposit by another account. | Lean theorem (model): `deposit_loss_bound`, `sole_holder_redeems_at_most_prior_assets`, `inflation_attack_never_profits`. Tested: `testFuzz_inflationAttack_neverProfits`, `test_zeroSupplyWithValue_lossWithinBound` |
| V4 | Rounding direction | Deposits round minted shares down; redemptions round paid assets down. There are no exact-output functions. | Lean theorem (model): `toShares_mul_le`, `toAssets_mul_le`. Tested: `testFuzz_conversions_areFloors`. Checked (Halmos): deposit and redeem use `ShareMath.toShares` and `toAssets` on idle plus external assets and the supply. |
| V5 | Redemption above pro-rata | `out * S <= s * A`. | Lean theorem (model): `toAssets_mul_shares_le`. Checked (Halmos) below 2^32 assets: `check_redeem_neverExceedsProRata`. Tested over the vault's range. |
| V6 | Deposit then immediate redemption | Returns at most the deposit. | Lean theorem (model): `deposit_then_redeem_le`. Checked (Halmos) below 2^32 assets. Tested over the vault's range. |
| V7 | Reported value | The manager can report any external value within the cap and receives deployed assets; nothing bounds a dishonest manager. A report changes the external value and the report time only. Deposits and redemptions revert when `externalAssets != 0` and `block.timestamp - lastReportAt > maxReportAge`; with no external assets they do not depend on the report time. `maxReportAge` is fixed at construction, between 1 second and 30 days. | Checked (Halmos): `check_report_effects`, `check_deposit_staleness`, `check_redeem_staleness`. Tested: `test_constructor_boundsMaxReportAge`, `test_noExternalAssets_neverStale` |
| V8 | Execution at the last reported value | Deposits and redemptions execute at the last reported value in the transaction that requests them. An account that deposits before a report of a gain shares that gain, and an account that redeems before a report of a loss avoids it, at the expense of the other holders. The reference design has no request queue and no settlement at the next report; a vault that holds value for third parties needs one or an equivalent. `depositMin` and `redeemMin` bound the price a caller accepts; they do not change who bears a reported change. | Tested: `test_depositBeforeGainReport_sharesTheGain`, `test_redeemBeforeLossReport_avoidsTheLoss` |
| V9 | Re-entrancy | Each state-changing function carries a lock; state is updated before the token call. | Tested (`test/unit/VaultReentrancy.t.sol`). The symbolic checks use a plain token. |
| V10 | Zero supply with non-zero assets | The next depositor's loss is within the bound of V3. The value attributed to the virtual shares cannot be withdrawn. | Tested: `test_zeroSupplyWithValue_lossWithinBound` |
| V11 | Zero assets with non-zero supply | A new depositor loses at most two units on immediate exit in the tested case. | Tested: `test_zeroAssetsWithSupply_newDepositorIsNotDiluted` |
| V12 | Range | Total assets are capped at 2^112 - 1 and the share supply at 2^127 - 1; a deposit or report beyond the cap reverts with a typed error. | Checked (Halmos): `check_toShares_revertsExactlyOutsideRange`, `check_deposit_effects`, `check_report_effects`. Lean theorem (model): `inv_of_reachable`. Tested: `test/unit/VaultDesign.t.sol` |
| V13 | Redemption that would pay zero | Reverts with `ZeroAssets`; the shares are kept. | Checked (Halmos): `check_redeem_effects`. Tested: `test_redeemPayingZero_reverts`, `test_redeem_dustSharesRevert` |
| V14 | Vault as receiver | A deposit to, a redemption to and a share transfer to the vault's address revert. | Checked (Halmos): `check_receiverIsVault_reverts` |
| V15 | Tokens that credit less than the amount sent | A deposit reverts with `UnexpectedAssetAmount` (balance difference). Rebasing tokens and tokens that change balances outside transfers are not supported. | Tested: `test_feeOnTransferAsset_depositReverts` |
| V16 | Liveness | A redemption is refused when idle assets do not cover it or when the report is stale (V7). A manager who stops reporting therefore blocks exits as well as entries while external assets are non-zero. | Tested: `test_redeem_limitedToIdleAssets`, `test_staleReport_blocksDepositAndRedeem` |

## 5. Library use

| Risk | Treatment |
|------|-----------|
| A raw precompile price or a lot count passed where a wire value (times 10^8) is expected | Both are `uint64`; the types do not prevent it. `CoreActionSender.limitOrderChecked` rejects a price that fails the tick rule and a size off the lot grid; it does not detect a value that is valid in the wrong unit. `src/examples/ExampleCoreTrader.sol` converts with `CoreUnits`. |
| A builder-dex asset id passed to a read precompile that takes a perp index | `CoreRead.positionOfAsset`, `markPxOfAsset`, `oraclePxOfAsset` and `perpAssetInfoOfAsset` take the asset id and convert with `CoreAssetIds.perpIndexOfAssetId` (Checked (Halmos)). The example contracts take the asset id. |
| `tryX` readers forward the remaining gas; a failed precompile call consumes what was forwarded | `rawRead` with a gas limit, or `rawReadBounded` with a gas limit and a response bound, followed by `decodeX`. |
| A read in the transaction that sends an action returns the state from before the action | Observed (`docs/CONTRACT_SENDER.md`, timing rule). Stated in the header of `CoreRead.sol`. |
| An outcome operation with a non-zero unused field is dropped by HyperCore | The generic encoder reverts; the typed encoders do not expose the field. |
| `floorWirePx` returns zero below the smallest increment; `evmToCoreWei` returns dust that the bridge burns | Both are return values the caller must read. `ceilWirePx` reverts for zero. |
| A USDC transfer between dexes whose wei amount is not a multiple of 100 has no effect | `encodeDexUsdcTransfer` takes the amount in perp units and rejects zero. Its `account` argument is the destination field: it must be the sending contract. It applies to dexes with USDC collateral. |
| HYPE has a system address outside the token formula, and its token index differs by network | The two-argument forms of `tokenSystemAddress` and `tokenIndexOfSystemAddress` take the HYPE token index (`HYPE_TOKEN_MAINNET`, `HYPE_TOKEN_TESTNET`). |
| README example | The text between the markers of `test/unit/ReadmeExample.t.sol`, compared by `tools/check_readme_example.py` and tested. |

## 6. Static analysis

Slither 0.11.6 on `src/` (`uvx --from slither-analyzer slither . --filter-paths "lib|test|script"`).

30 results from 7 detectors, each read by the author; none is treated as a defect.

| Detector | Results | Disposition |
|----------|---------|-------------|
| `reentrancy-balance` | 1 | `ReferenceShareVault._pull` reads the token balance before and after `transferFrom`. The callers carry the re-entrancy lock; the comparison is the check for tokens that credit less than the amount. |
| `unused-return` | 1 | `ExampleCoreAccount.snapshot` uses the dex and discards the market index returned by `perpDexOfAssetId`. Intended. |
| `reentrancy-events` | 1 | `ExampleCoreAccount.sendRawAndObserve` emits after the CoreWriter call. The callee is the system contract. |
| `timestamp` | 1 | The staleness condition of the vault compares block times by design. |
| `assembly` | 5 | Memory-safe assembly in the codec, the raw reads and the word readers. |
| `low-level-calls` | 20 | `staticcall` to the read precompiles and the token call of the vault. |
| `too-many-digits` | 1 | The 4-byte mask of the action header. |

## 7. Chain evidence

| Evidence | Where |
|----------|-------|
| 201 sampled CoreWriter payloads with a documented action id decode and encode again to the same bytes | `docs/SOURCES.md`, `test/fixtures/` |
| Testnet session on the default dex (34 payloads): emitted bytes equal the encoder output for each step; effect read back | `docs/TESTNET_RUN.md` |
| Testnet session on builder dexes (32 payloads), externally owned sender | `docs/BUILDER_DEX.md` |
| Testnet session with a contract as sender (29 payloads) | `docs/CONTRACT_SENDER.md` |
| Read-only probes of the read precompiles on both networks | `docs/SOURCES.md`, `docs/builder-dex-probe-*.txt` |

Testnet acceptance is evidence about mainnet, not proof.
