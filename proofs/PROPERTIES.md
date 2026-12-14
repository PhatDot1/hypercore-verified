# Properties

This file lists every property that is claimed, the tool that checked it, the domain and
assumptions of the check, and the outcome of the recorded run.

## How to read the status column

| Status | Meaning |
|--------|---------|
| **Proven (Halmos)** | The named `check_*` function was executed symbolically by Halmos on the machine used for the report and every assertion query returned "no counterexample". The raw result line is in `halmos-report.txt`. |
| **Not decided** | The check exists and was run; at least one solver query hit the timeout. This is not a proof and not a counterexample. The property is covered by fuzz tests only. |
| **Tested** | Foundry unit, fuzz or invariant tests only. |
| **Argument** | A step that is ordinary arithmetic written out in this file, not checked by a tool. |

No check in the recorded run produced a counterexample.

## Recorded run

| Item | Value |
|------|-------|
| Date | 2026-12-15 |
| Halmos | 0.3.3 |
| Solvers | cvc5 1.2.1 through the Halmos solver name `cvc5-int` (bit-vectors translated to integers: `--solve-bv-as-int=iand --iand-mode=bitwise`) for all contracts except `VaultSymTest`; Yices (Halmos default) for `VaultSymTest` |
| Per-assertion solver timeout | 60 s for the required set and for `ShareMathOpenSym16Test`; 30 s for `UnitsOpenSymTest` |
| Loop bound | 20 (`halmos.toml`). The only loop with a symbolic condition in the library is `CoreUnits._fiveFigureUnit`, which runs at most 15 times for a `uint64`, so the bound does not cut off any execution. Loops in the test helpers have concrete bounds. |
| Compiler | solc 0.8.28, optimizer 200 runs, EVM version cancun |
| Machine | Windows 11, Halmos installed with the pure-Python `safe-pysha3` stand-in in `tools/windows-sha3-shim` |
| Commands | `bash proofs/run.sh` (required set), `bash proofs/run.sh ShareMathOpenSym16Test`, `TIMEOUT=30s bash proofs/run.sh UnitsOpenSymTest` |

Why two solvers: with the default bit-vector solvers (Yices, Bitwuzla, Z3) the checks that contain
a division or remainder did not finish within the timeout; with `cvc5-int` they do. Conversely
the vault checks, which reason about storage mappings keyed by symbolic addresses, timed out with
`cvc5-int` and pass with Yices in seconds.

Totals of the recorded run are in the README and at the end of this file.

## 1. CoreWriter action codec (`src/CoreActionCodec.sol`)

Test contract `CodecSymTest`. Inputs are unbounded: every field takes every value of its Solidity
type.

| Property | Checks | Domain and assumptions | Status |
|----------|--------|------------------------|--------|
| Layout. For each of the 16 actions the encoding has the documented length, starts with `0x01` and the 3-byte big-endian action id (written as literals from the documentation table), and holds each field in its own 32-byte ABI word in the documented order. | `check_<action>_layout_roundTrip` (15 fixed-size actions), `check_header_layout` | All field values. | Proven (Halmos) |
| Round trip. `decode(encode(x)) == x` for every action. | same checks | All field values. | Proven (Halmos) |
| Canonical decoding. If a decoder accepts a byte string, re-encoding the decoded fields reproduces the input byte for byte. Hence, at the action's length, the decoder accepts exactly the image of the encoder. | `check_<action>_decode_isCanonical` | All byte strings **of the exact length of that action** (symbolic content, concrete length). Other lengths are rejected by a length comparison, which is unit tested and not symbolically checked. | Proven (Halmos) |
| Documented code values: time in force 1/2/3, finalize variant 1/2/3, borrow-lend 0/1, abstraction 1/2/3, spot dex `uint32` max. | `check_limitOrder_tifCodes`, `check_finalizeEvmContract_variantCodes`, `check_borrowLend_opCodes`, `check_setAbstraction_codes`, `check_sendAsset_spotDexConstant` | Concrete. | Proven (Halmos) |
| Outcome operation: the typed encoders set the unused fields to zero and agree with the generic encoder; the decoder rejects a non-zero unused field. | `check_outcomeOperation_layout_roundTrip`, `check_outcomeOperation_typedEncoders`, `check_outcomeOperation_decode_isCanonical` | All field values that the encoder accepts. | Proven (Halmos) |
| The encoding of a USD class transfer equals the expression in the documentation's example contract. | `check_usdClassTransfer_matchesDocumentationExample` | All field values. | Proven (Halmos) |
| Add API wallet (dynamic string): layout and round trip. | `check_addApiWallet_layout_roundTrip_len{0,1,31,32,33,64,65}` | **Name lengths 0, 1, 31, 32, 33, 64 and 65 bytes only**, symbolic content. Halmos needs a concrete length for dynamic data. Other lengths are fuzzed (`testFuzz_addApiWallet_roundTrip`). | Proven (Halmos) for the listed lengths; Tested otherwise |
| Add API wallet: canonical decoding. | `check_addApiWallet_decode_isCanonical_100bytes` (fully symbolic 100-byte input), `..._len{1,31,32,33,64,65}` (concrete length word, symbolic rest) | The listed input sizes only. | Proven (Halmos) for the listed sizes |
| `peekHeader` inverts `header`. | `check_peekHeader_inverse` | All action ids below 2^24. | Proven (Halmos) |
| Known-answer encodings, rejection of wrong length, version and id, arbitrary name lengths. | `test/unit/CoreActionCodec.t.sol` | 1000 fuzz runs per fuzz test. | Tested |
| The sender functions pass exactly the codec bytes to CoreWriter. | `test/unit/CoreActionSender.t.sol` | A mock at the CoreWriter address (`vm.etch`). | Tested |

What this does **not** show: that HyperCore accepts these bytes. The byte layout is compared with
the documentation, not with the chain. No action was submitted.

## 2. Read precompile decoders (`src/CoreRead.sol`)

Test contract `ReadSymTest`. For each fixed-size response type (N = documented size) the response
length is one of **0, N - 32, N - 1, N, N + 32 bytes**; the success flag and every response byte
are symbolic.

| Property | Checks | Domain and assumptions | Status |
|----------|--------|------------------------|--------|
| The decoder never reverts. | `check_decode<Type>_len<L>` for `Position`, `SpotBalance`, `UserVaultEquity`, `DelegatorSummary`, `Bbo`, `AccountMarginSummary`, `BorrowLendUserState`, `BorrowLendReserveState`, `OutcomeStatus`, `Uint64`, `Bool` | The five lengths above (four for `Uint64` and `Bool`). Other lengths are fuzzed. | Proven (Halmos) for the listed lengths |
| `ok` is true exactly when the call succeeded, the response has at least N bytes, and every field fits its documented Solidity type. | same | same | Proven (Halmos) for the listed lengths |
| When `ok`, every returned field equals the corresponding 32-byte word of the response; when not `ok`, the returned value is zero. | same | same | Proven (Halmos) for the listed lengths |
| The 21 address constants are `0x800` to `0x814` in the documented order. | `check_precompileAddresses` | Concrete. | Proven (Halmos) |
| `documentedGasCost` is `2000 + 65 * (input + output)`. | `check_documentedGasCost` | Lengths below 2^32. | Proven (Halmos) |
| The reading functions (`x`, `tryX`) send the documented argument encoding to the documented address, revert or return `false` on a failed call, and decode responses recorded from mainnet. | `test/unit/CoreRead.t.sol` | Mocked precompiles (`vm.mockCall`, `vm.etch`); no fork. | Tested |
| Dynamic responses (`delegations`, `perpAssetInfo`, `spotInfo`, `tokenInfo`, `tokenSupply`): failure on a failed call or a response shorter than 64 bytes; otherwise Solidity's `abi.decode`. | `test/unit/CoreRead.t.sol` | Malformed dynamic data reverts inside `abi.decode`; that path is not symbolically checked. | Tested |

## 3. Asset ids (`src/CoreAssetIds.sol`)

Test contract `AssetIdsSymTest`, unbounded inputs.

| Property | Checks | Status |
|----------|--------|--------|
| Spot asset id is `10000 + index`, with no overflow and no collision with the builder-perp range. | `check_spotAssetId` | Proven (Halmos) |
| Builder perp id is `100000 + dex * 10000 + index`, injective on its domain. | `check_builderPerpAssetId` | Proven (Halmos) |
| Outcome asset id is `100000000 + 10 * outcome + side`, injective on its domain. | `check_outcomeAssetId` | Proven (Halmos) |
| Token system address is `0x20` followed by the big-endian index, and `tokenIndexOfSystemAddress` is its inverse. | `check_tokenSystemAddress_layout`, `check_tokenIndexOfSystemAddress_inverse` | Proven (Halmos) |

## 4. Unit conversions (`src/CoreUnits.sol`)

Test contracts `UnitsSymTest` (decided) and `UnitsOpenSymTest` (not decided). Inputs are unbounded
within their Solidity types (`uint64` amounts and prices, `uint8` decimals, `int8` extra
decimals, `uint256` EVM amounts). The specification side uses a literal table of powers of ten.

| Property | Checks | Status |
|----------|--------|--------|
| `pow10(n)` equals the table for n <= 18 and reverts for n > 31. (19 <= n <= 31 is unit tested.) | `check_pow10_matchesTable`, `check_pow10_revertsAbove31` | Proven (Halmos) |
| Lots to wire size is exact: `wire == lots * 10^(8 - szDecimals)` in 256-bit arithmetic, so there is no truncation and no wrap. It reverts exactly when `szDecimals > 8` or the exact result exceeds `uint64`. | `check_lotsToWireSz_exact`, `check_lotsToWireSz_revertsOnlyWhenUnrepresentable` | Proven (Halmos) |
| Size round trip: wire to lots returns the original; wire to lots rounds down by less than one lot; the exact variant accepts only multiples; `floorWireSz` rounds down within one unit and is idempotent. | `check_lotsToWireSz_roundTrip`, `check_wireSzToLotsDown_isFloor`, `check_wireSzToLotsExact_onlyAcceptsMultiples`, `check_floorWireSz_properties` | Proven (Halmos) |
| Raw perp price to wire is exact (`wire * 10^(6 - szDecimals) == raw * 10^8`) and reverts exactly when unrepresentable. Same for spot with 8 in place of 6. | `check_perpPxToWire_exact`, `check_perpPxToWire_revertsOnlyWhenUnrepresentable`, `check_spotPxToWire_exact`, `check_spotPxToWire_revertsOnlyWhenUnrepresentable` | Proven (Halmos) |
| Price round trips; wire to raw rounds down or up by less than one raw unit, and up equals down exactly on multiples. | `check_perpPx_roundTrip`, `check_spotPx_roundTrip`, `check_wireToPerpPx_rounding`, `check_wireToSpotPx_rounding` | Proven (Halmos) |
| Tick rule: for a price with 5 + k digits (k = 0..15, which covers every non-zero `uint64`), `isValidWirePx` is true exactly when the price is a multiple of the decimal-place unit and is an integer price or a multiple of 10^k. Zero is never valid. | `check_isValidWirePx_matchesRulePerMagnitude`, `check_isValidWirePx_rejectsZero` | Proven (Halmos) |
| `floorWirePx` never reverts for valid decimals, rounds down by less than one increment, returns zero only below the increment, and leaves unchanged every price that passes `isValidWirePx`. | `check_floorWirePx_neverRevertsForValidDecimals`, `check_floorWirePx_roundsDownWithinIncrement`, `check_floorWirePx_fixesPricesThatPassIsValid` | Proven (Halmos) |
| **The result of `floorWirePx` is zero or a valid price** (and therefore `floorWirePx` is idempotent). The proven rows above do not imply this: a function that returned its input unchanged would satisfy them (mutation check M1 in `docs/REVIEW.md`). | `UnitsOpenSymTest`: `check_floorWirePx_resultPassesIsValid`, `check_floorWirePx_resultSatisfiesRulePerMagnitude`; fuzzed in `testFuzz_floorWirePx_isGreatestValidBelow` | **Not decided**; Tested |
| Tick rule against the existential statement ("p = m * 10^k for some k, m < 10^5"). | `UnitsOpenSymTest`: `check_isValidWirePx_matchesDocumentedRule`, `check_floorWirePx_resultIsValid`, `check_floorWirePx_fixesValidPrices`; fuzzed against a separate reference in `testFuzz_isValidWirePx_matchesReference` and `..._structured` | **Not decided**; Tested |
| EVM to Core wei (extra decimals 0..18): `evm == core * scale + dust` with `dust < scale`; reverts exactly when the extra decimals are out of `[-2, 18]` or the result exceeds `uint64`. Negative extra decimals: exact multiplication. | `check_evmToCoreWei_decomposition`, `check_evmToCoreWei_negativeExtra_exact`, `check_evmToCoreWei_revertsOnlyWhenUnrepresentable`, `check_weiConversions_rejectOutOfRangeExtra` | Proven (Halmos). The negative case is proven to match this library's stated formula; whether HyperCore uses the same formula is `@custom:unverified`. |
| Core to EVM wei is exact and cannot overflow (extra >= 0); decomposition with remainder (extra < 0); Core to EVM to Core returns the original; EVM to Core to EVM never increases the amount and loses exactly the dust. | `check_coreToEvmWei_exact`, `check_coreToEvmWei_negativeExtra_decomposition`, `check_coreEvmCore_roundTrip`, `check_evmCoreEvm_neverIncreases` | Proven (Halmos) |
| Raw-unit notional agrees with wire-format notional. | `UnitsOpenSymTest`: `check_perpNotional_consistentWithWire`, `check_spotNotional_consistentWithWire` (product of two unknowns); fuzzed in `testFuzz_notional_consistentWithWire` | **Not decided**; Tested |
| Documentation examples of the tick and lot size page. | `test/unit/CoreUnits.t.sol` | Tested |

## 5. Share arithmetic (`src/vault/ShareMath.sol`)

Notation: A total assets, S total shares, V = 10^6 virtual shares, a deposited assets, s shares.
`toShares(a, A, S) = floor(a * (S + V) / (A + 1))`, `toAssets(s, A, S) = floor(s * A / (S + V))`.
Supported range: every argument at most `MAX_AMOUNT` = 2^127 - 1.

### 5.1 Full supported range

Test contracts `ShareMathLemmaSymTest` and `ShareMathRangeSymTest`. No bound on operand width.

| Step | Statement | Checks | Status |
|------|-----------|--------|--------|
| L1 | For all 256-bit x, y and d != 0: `mulDivDown(x, y, d) == p / d` and `mulDivDown(x, y, d) * d <= p`, where p is `x * y` modulo 2^256. | `check_mulDivDown_isQuotientOfProduct`, `check_mulDivDown_quotientTimesDivisorAtMostProduct` | Proven (Halmos) |
| L2 | For all 256-bit p and d != 0, with q = p / d: `q * d <= p` and `p - q * d < d`. (A statement about EVM division; it involves no library code.) | `check_evmQuotient_remainderBelowDivisor` | Proven (Halmos) |
| L3 | In range, `toShares(a, A, S) == mulDivDown(a, S + V, A + 1)` and `toAssets(s, A, S) == mulDivDown(s, A, S + V)`. | `check_toShares_isMulDivDown`, `check_toAssets_isMulDivDown` | Proven (Halmos) |
| L4 | In range, a, s, A < 2^127, S + V < 2^128, A + 1 < 2^128, and both divisors are non-zero. | `check_factorsAreBelow128Bits` | Proven (Halmos) |
| L5 | Therefore each product in L3 is below 2^127 * 2^128 = 2^255 < 2^256, so p in L1 is the true product. | none | **Argument** (one multiplication of two bounds; the solvers did not decide the direct statement "the bounded product does not wrap") |
| R | The conversions revert exactly when an argument exceeds `MAX_AMOUNT`; in particular they never revert, overflow or divide by zero in range. | `check_toShares_revertsExactlyOutsideRange`, `check_toAssets_revertsExactlyOutsideRange`, `check_maxAmountConstant` | Proven (Halmos) |

Consequences of L1 to L5, over the whole supported range:

| Property | Follows from | Status |
|----------|--------------|--------|
| **Deposit rounding favours the vault**: `s * (A + 1) <= a * (S + V)`, and the error is below one share: `a * (S + V) < (s + 1) * (A + 1)`. | L1, L2, L3, L5 | Proven (Halmos) for L1 to L4, plus Argument L5 |
| **Redemption rounding favours the vault**: `out * (S + V) <= s * A`, and the error is below one asset unit. | same | same |
| **A redemption never exceeds the exact pro-rata claim**: `out * S <= out * (S + V) <= s * A`, and `out <= A` when `s <= S`. | previous row | same |

### 5.2 Multi-step properties, bounded

Test contracts `ShareMathSym16Test` and `ShareMathSym32Test`. **Bounds: asset amounts below 2^16
(respectively 2^32), share amounts below 2^36 (respectively 2^52).** The shares bound is 20 bits
wider so that states in which real shares exceed the 10^6 virtual shares are included.

| Property | Checks | Status |
|----------|--------|--------|
| **Deposit then redeem never profits**: for any prior state, depositing a and immediately redeeming the minted shares returns at most a. | `check_depositThenRedeem_neverProfits` | Proven (Halmos) within the bounds; Tested over the full range (`testFuzz_depositThenRedeem_neverProfits`) |
| A redemption never exceeds the pro-rata claim (direct statement). | `check_redeem_neverExceedsProRata` | Proven (Halmos) within the bounds; full range in 5.1 |
| The library constant V is 10^6. | `check_virtualSharesConstant` | Proven (Halmos) |

### 5.3 Multi-step properties, not decided

Test contract `ShareMathOpenSym16Test`, same 16-bit bounds, solver `cvc5-int`, 60 s. Yices and
Bitwuzla were tried on related rounding checks during development, also without a result.

| Property | Check | Status |
|----------|-------|--------|
| **Inflation bound**: for any prior state, the depositor's immediate loss satisfies `loss < (A + 1) / V + 2` asset units, where A is the total assets before the deposit. | `check_deposit_lossBound` | **Not decided**. Tested: `testFuzz_depositThenRedeem_neverProfits` asserts the bound; unit tests `test_inflationAttack_isUnprofitable`, `test_zeroSupplyWithValue_lossWithinBound`. |
| **First-depositor inflation attack never profits**: attacker deposits a0 into an empty vault, total assets are inflated by d, a victim deposits a, the attacker redeems everything and receives at most a0 + d. | `check_inflationAttack_neverProfits` | **Not decided**. Tested: `testFuzz_inflationAttack_neverProfits`. |
| A deposit does not lower the redemption value of existing shares. | `check_deposit_doesNotDiluteHolders` | **Not decided**. Tested: `testFuzz_deposit_doesNotDiluteHolders`. |
| A redemption does not lower the redemption value of the remaining shares. | `check_redeem_doesNotDiluteHolders` | **Not decided**. Tested: `testFuzz_redeem_doesNotDiluteHolders`. |

During development the first three properties of this table were also evaluated on two million
random cases with exact integer arithmetic in a separate script, with no violation. That script is
not part of the repository and its result is not a proof.

## 6. Reference vault (`src/vault/ReferenceShareVault.sol`)

Test contract `VaultSymTest`, solver Yices. Each check is an **inductive step**: the vault is put
in an arbitrary accounting state (symbolic idle assets, external assets, share supply, report
time, share balances of three symbolic accounts, token balances and allowances, block time) that
satisfies `idleAssets <= asset.balanceOf(vault)`, one operation is executed with a symbolic caller
and symbolic arguments, and the exact post-state is asserted.

Assumptions: the asset is `MockERC20`, a plain ERC-20 (no fees, no hooks, no rebasing); the
caller is not the vault or the token; the receiver is not the vault; the manager is a fixed
address; one operation per check (properties of sequences follow by induction over the checked
steps, which is an argument, not a tool result). Executions in which the operation reverts are
not constrained by these checks.

| Property | Checks | Status |
|----------|--------|--------|
| Initial state is empty and solvent. | `check_initialState` | Proven (Halmos) |
| **Deposit**: mints exactly the previewed shares, never zero; supply and the receiver's balance grow by the same amount; idle assets grow by exactly the deposit; exactly that many tokens move from the caller to the vault; total assets stay within the cap; other balances, the external value and the report time are unchanged; solvency is preserved. | `check_deposit_effects` | Proven (Halmos) |
| **Redeem**: pays exactly the previewed assets, at most the idle assets; burns exactly the shares from the caller; supply shrinks by the same amount; exactly that many tokens move to the receiver; solvency is preserved. | `check_redeem_effects` | Proven (Halmos) |
| **Supply and accounting consistency**: every operation changes the supply and the sum of the affected balances by the same amount (deposit, redeem), or leaves both unchanged (transfer, report, deploy, recall). | the six `_effects` checks | Proven (Halmos) per step. "Supply equals the sum of all balances" for a whole history is the induction over these steps (Argument) and is also an invariant test. |
| Share transfer moves shares only. | `check_transfer_effects` | Proven (Halmos) |
| **Report** is manager-only, sets the external value and the report time, respects the cap, and touches nothing else. | `check_report_effects` | Proven (Halmos) |
| **Deploy and recall** are manager-only and value-neutral: total assets are unchanged, tokens move between vault and manager by exactly the amount. | `check_deploy_effects`, `check_recall_effects` | Proven (Halmos) |
| **Donations do not move the price**: tokens sent directly to the vault change no accounting variable and no preview. | `check_donation_doesNotMovePrice` | Proven (Halmos) |
| Withdrawal never exceeds pro-rata; rounding favours the vault on both paths. | `redeem` pays `ShareMath.toAssets(...)` and `deposit` mints `ShareMath.toShares(...)` (asserted through the previews in the two checks above), so section 5.1 applies. | Proven (Halmos) + Argument L5 |
| Re-entry from a token hook into any state-changing function is rejected. | `test/unit/VaultReentrancy.t.sol` | Tested |
| Six invariants over random sequences of operations: idle assets are backed by tokens, surplus equals donations, supply equals the sum of balances, total assets equal net flows plus reported profit and loss, all shares together claim at most total assets, total assets within the cap. | `test/fuzz/VaultInvariant.t.sol` | Tested (64 runs of 64 calls) |
| Behaviour with stale reports, zero supply with value, zero assets with supply, dust redemptions, an asset address without code. | `test/unit/ReferenceShareVault.t.sol` | Tested |

Not covered by any check: the truth of the manager's report; fee-on-transfer, rebasing or
malicious asset tokens beyond the re-entrancy test; liveness (a redemption can be refused when
idle assets are insufficient or the report is stale).

## Mutation checks

`python proofs/mutation_check.py` introduces one defect at a time into the library and runs the
corresponding check, which must then fail. Results are in `mutation-report.txt`; the list of
defects and the findings are discussed in `docs/REVIEW.md`.

## Totals of the recorded run

| Test contract | Solver | Passed | Not decided | Counterexamples |
|---------------|--------|--------|-------------|-----------------|
| `CodecSymTest` | cvc5-int | 53 | 0 | 0 |
| `ReadSymTest` | cvc5-int | 55 | 0 | 0 |
| `AssetIdsSymTest` | cvc5-int | 5 | 0 | 0 |
| `UnitsSymTest` | cvc5-int | 29 | 0 | 0 |
| `ShareMathLemmaSymTest` | cvc5-int | 6 | 0 | 0 |
| `ShareMathRangeSymTest` | cvc5-int | 3 | 0 | 0 |
| `ShareMathSym16Test` | cvc5-int | 3 | 0 | 0 |
| `ShareMathSym32Test` | cvc5-int | 3 | 0 | 0 |
| `VaultSymTest` | yices | 8 | 0 | 0 |
| **Required set** | | **165** | **0** | **0** |
| `ShareMathOpenSym16Test` | cvc5-int, 60 s | 0 | 4 | 0 |
| `UnitsOpenSymTest` | cvc5-int, 30 s | 0 | 7 | 0 |
| **Open set** | | **0** | **11** | **0** |

Halmos prints a check that timed out as "failed" in its summary line ("0 passed; 4 failed"); the
individual lines show `[TIMEOUT]`, not `[FAIL]`.

The section headers of `halmos-report.txt` carry UTC timestamps (2026-12-14 evening UTC, which is
2026-12-15 in the local time zone of the machine).

`forge test` on the same tree: 121 tests passed, 0 failed, 0 skipped, in 10 suites (fuzz tests
with 1000 runs each; one invariant suite with 6 invariants, 64 runs of 64 calls).

Mutation checks: 25 defects, 23 killed, 1 killed only with a second solver, 1 survived. The
survivor shows that the proven `floorWirePx` properties do not imply that its result is a valid
price; see `docs/REVIEW.md`, M1.
