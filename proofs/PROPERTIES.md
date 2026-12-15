# Properties

This file lists every property that is claimed, the tool that checked it, the domain and
assumptions of the check, and the outcome of the recorded run.

## How to read the status column

| Status | Meaning |
|--------|---------|
| **Proven (Halmos)** | The named `check_*` function was executed symbolically by Halmos on the machine used for the report and every assertion query returned "no counterexample". The raw result line is in `halmos-report.txt`. |
| **Proven (Halmos + Lean)** | A two-link chain, described below. The named Halmos checks prove that the compiled function equals a stated formula; the named Lean theorems prove that the formula has the property. Both tools ran and passed on the machine used for the report (`halmos-report.txt`, `lean-report.txt`). |
| **Proven (Lean) for the model** | A Lean theorem about a transition system that is written in Lean. The link to the contract is described with the property. |
| **Tested** | Foundry unit, fuzz or invariant tests only. |

No check in the recorded run produced a counterexample, and none timed out.

### The Halmos + Lean chain

Some properties are statements about products and quotients of several unknowns over the whole
supported range. The SMT solvers used by Halmos did not decide them within the timeout (they were
listed as "not decided" in an earlier state of this file). They are now proven in two links.

1. **Bridge (Halmos).** A `check_*` function proves, on the compiled bytecode and for every input
   in the supported range, that a library function returns the value of a stated formula in EVM
   word arithmetic (for example: `mulDivDown(x, y, d)` is the EVM quotient by `d` of the EVM
   product `x * y`). The bridge checks are named in each row.
2. **Mathematics (Lean 4 with mathlib).** A theorem proves that the EVM-word formula equals the
   exact formula over the natural numbers when the arguments are in the supported range (no
   wrap-around), and that the exact formula has the property. The theorems are in `lean/`, named
   in each row.

What joins the two links is that the formula asserted in the Solidity check and the Lean
definition are the same formula. **That identity is established by reading the two texts side by
side; no tool checks it.** The definitions are short (`lean/HyperCoreVerified/ShareMath.lean`
lines defining `evmMulDivDown`, `evmToShares`, `evmToAssets`; `Tick.lean` defining `increment` and
`floorPx`), each cites the Solidity check it mirrors, and the mutation checks confirm that each
bridge check fails when the library function is changed. The Lean model of EVM arithmetic is
only this: multiplication and addition are taken modulo 2^256 and division rounds down.

### Lean check

| Item | Value |
|------|-------|
| Toolchain | Lean 4.36.0 (`lean/lean-toolchain`), mathlib tag `v4.36.0` (`lean/lakefile.toml`, `lean/lake-manifest.json`) |
| Command | `HV_MATHLIB_FROM=<a project with mathlib v4.36.0 built> bash lean/scripts/check.sh` |
| Result | All four modules compile; no `sorry`, `admit`, `native_decide` or `axiom` in the sources; 30 public theorems, 30 audited with `#print axioms`; every one depends only on a subset of `propext`, `Classical.choice`, `Quot.sound`. Output: `lean-report.txt`. |
| Build mode | **Local mode.** Each file was compiled with `lean` directly against a mathlib build that already existed on the machine (same toolchain, same tag). The standard route, `lake build`, which fetches mathlib from git at the pinned tag, is implemented in the same script and **was not run** (the machine did not have the disk space for a second mathlib build). |

## Recorded run

| Item | Value |
|------|-------|
| Date | 2026-12-15 |
| Halmos | 0.3.3 |
| Solvers | cvc5 1.2.1 through the Halmos solver name `cvc5-int` (bit-vectors translated to integers: `--solve-bv-as-int=iand --iand-mode=bitwise`) for all contracts except `VaultSymTest` and `ReadSymTest`; Bitwuzla (the binary Halmos downloads) for those two |
| Per-assertion solver timeout | 60 s |
| Loop bound | 20 by default (`halmos.toml`); 300 for `CodecSymTest`, `ReadSymTest` and `ReadDynamicSymTest` (`proofs/run.sh`). The bound limits how often a branch with a symbolic condition is taken at one program location. In the library the only such code is `CoreUnits._fiveFigureUnit`, which loops at most 15 times for a `uint64`. The "every length up to N" checks compare a symbolic length with up to 257 concrete lengths in turn, which needs the larger bound. Halmos prints a warning when the bound cuts off a path; `proofs/run.sh` copies such warnings into the report, and the recorded run has none. |
| Compiler | solc 0.8.28, optimizer 200 runs, EVM version cancun |
| Machine | Windows 11, Halmos installed with the pure-Python `safe-pysha3` stand-in in `tools/windows-sha3-shim` |
| Command | `bash proofs/run.sh <Contract>`, once per test contract (see "Totals of the recorded run") |

Why two solvers: with the bit-vector solvers (Yices, Bitwuzla, Z3) the checks that contain a
division or remainder did not finish within the timeout; with `cvc5-int` they do. Conversely the
vault checks, which reason about storage mappings keyed by symbolic addresses, timed out with
`cvc5-int`. Bitwuzla decides all nine vault checks. Yices, the Halmos default, decides eight of
them and timed out on `check_redeem_toVault_effects`. The read-decoder checks contain no
division; they are run with Bitwuzla because `cvc5-int` hit the timeout on a few of their several
thousand queries (details at the end of this file).

Totals of the recorded run are in the README and at the end of this file.

## 1. CoreWriter action codec (`src/CoreActionCodec.sol`)

Test contract `CodecSymTest`. Inputs are unbounded: every field takes every value of its Solidity
type.

| Property | Checks | Domain and assumptions | Status |
|----------|--------|------------------------|--------|
| Layout. For each of the 16 actions the encoding has the documented length, starts with `0x01` and the 3-byte big-endian action id (written as literals from the documentation table), and holds each field in its own 32-byte ABI word in the documented order. | `check_<action>_layout_roundTrip` (15 fixed-size actions), `check_header_layout` | All field values. | Proven (Halmos) |
| Round trip. `decode(encode(x)) == x` for every action. | same checks | All field values. | Proven (Halmos) |
| Canonical decoding. If a decoder accepts a byte string, re-encoding the decoded fields reproduces the input byte for byte. Hence, at the action's length, the decoder accepts exactly the image of the encoder. | `check_<action>_decode_isCanonical` | All byte strings **of the exact length of that action** (symbolic content, concrete length). Other lengths are rejected by a comparison of the length with a constant, which is unit tested and not symbolically checked. | Proven (Halmos) |
| Documented code values: time in force 1/2/3, finalize variant 1/2/3, borrow-lend 0/1, abstraction 1/2/3, spot dex `uint32` max. | `check_limitOrder_tifCodes`, `check_finalizeEvmContract_variantCodes`, `check_borrowLend_opCodes`, `check_setAbstraction_codes`, `check_sendAsset_spotDexConstant` | Concrete. | Proven (Halmos) |
| Outcome operation: the typed encoders set the unused fields to zero and agree with the generic encoder; the decoder rejects a non-zero unused field. | `check_outcomeOperation_layout_roundTrip`, `check_outcomeOperation_typedEncoders`, `check_outcomeOperation_decode_isCanonical` | All field values that the encoder accepts. | Proven (Halmos) |
| The encoding of a USD class transfer equals the expression in the documentation's example contract. | `check_usdClassTransfer_matchesDocumentationExample` | All field values. | Proven (Halmos) |
| Add API wallet (dynamic string): layout and round trip. | `check_addApiWallet_layout_roundTrip_everyLengthUpTo128` (the length is a symbolic argument and the check branches on each value), and `..._len{0,1,31,32,33,64,65}` | **Every name length from 0 to 128 bytes**, symbolic content. Longer names are fuzzed (`testFuzz_addApiWallet_roundTrip`). | Proven (Halmos) for names of at most 128 bytes; Tested above |
| Add API wallet: canonical decoding. | `check_addApiWallet_decode_isCanonical_everyLengthUpTo128` (length word 1 to 128, every other byte symbolic), `..._100bytes` (fully symbolic 100-byte input, the only size with an empty name), `..._len{1,31,32,33,64,65}` | Inputs whose length word is at most 128. | Proven (Halmos) for names of at most 128 bytes |
| `peekHeader` inverts `header`. | `check_peekHeader_inverse` | All action ids below 2^24. | Proven (Halmos) |
| Known-answer encodings, rejection of wrong length, version and id, name lengths above 128. | `test/unit/CoreActionCodec.t.sol` | 1000 fuzz runs per fuzz test. | Tested |
| The sender functions pass exactly the codec bytes to CoreWriter. | `test/unit/CoreActionSender.t.sol` | A mock at the CoreWriter address (`vm.etch`). | Tested |

What this does **not** show: that HyperCore accepts these bytes. The byte layout is compared with
the documentation, not with the chain. What was observed on chain is in section 7 and in
`docs/TESTNET_RUN.md`.

## 2. Read precompile decoders (`src/CoreRead.sol`)

Test contracts `ReadSymTest` (fixed-size responses) and `ReadDynamicSymTest` (variable-size
responses). The success flag and every response byte are symbolic. For each fixed-size response
type (N = documented size, at most 256 bytes) the response length is **every length from 0 to 256
bytes**: the length is a symbolic argument and the check branches on each value, because Halmos
cannot allocate a byte array of symbolic length. The older checks at the five lengths 0, N - 32,
N - 1, N and N + 32 are kept.

| Property | Checks | Domain and assumptions | Status |
|----------|--------|------------------------|--------|
| The decoder never reverts. | `check_decode<Type>_everyLengthUpTo256` and `check_decode<Type>_len<L>` for `Position`, `SpotBalance`, `UserVaultEquity`, `DelegatorSummary`, `Bbo`, `AccountMarginSummary`, `BorrowLendUserState`, `BorrowLendReserveState`, `OutcomeStatus`, `Uint64`, `Bool` | Response lengths 0 to 256 bytes. Longer responses are fuzzed. | Proven (Halmos) for responses of at most 256 bytes |
| `ok` is true exactly when the call succeeded, the response has at least N bytes, and every field fits its documented Solidity type. | same | same | same |
| When `ok`, every returned field equals the corresponding 32-byte word of the response; when not `ok`, the returned value is zero. | same | same | same |
| The 21 address constants are `0x800` to `0x814` in the documented order. | `check_precompileAddresses` | Concrete. | Proven (Halmos) |
| `documentedGasCost` is `2000 + 65 * (input + output)`. | `check_documentedGasCost` | Lengths below 2^32. | Proven (Halmos) |
| Variable-size readers (`delegations`, `perpAssetInfo`, `spotInfo`, `tokenInfo`, `tokenSupply`): a failed call makes the reader revert with `PrecompileReadFailed(precompile)`. | `check_dynamicReaders_revertOnFailedCall` | A stub contract installed at the precompile address (`vm.etch`); any argument. | Proven (Halmos) |
| Variable-size readers: a response shorter than 64 bytes makes the reader revert with `PrecompileReadFailed(precompile)`. | `check_dynamicReaders_revertOnShortResponse` | Every response length from 0 to 63 bytes, symbolic content. | Proven (Halmos) |
| Variable-size readers: when the response is the ABI encoding of a value, the reader returns that value, field by field. | `check_perpAssetInfo_returnsEncodedValue` (name of 0 to 40 bytes), `check_spotInfo_returnsEncodedValue` (name of 0 to 40 bytes), `check_tokenInfo_returnsEncodedValue` (name of 0 to 33 bytes, 0 to 3 spot markets), `check_tokenSupply_returnsEncodedValue` (0 to 4 balances), `check_delegations_returnsEncodedValue` (0 to 4 delegations) | Symbolic field values; **string and array lengths within the stated bounds only**; the response is produced by `abi.encode`, so this covers well-formed responses only. | Proven (Halmos) within the bounds |
| Variable-size readers: a response of 64 bytes or more that is **not** a valid ABI encoding. | none | The library passes it to the compiler-generated `abi.decode`, which reverts or decodes. No property is claimed and none is checked symbolically. | Not proven (unit tested for one malformed case) |
| The reading functions (`x`, `tryX`) send the documented argument encoding to the documented address, revert or return `false` on a failed call, and decode responses recorded from mainnet. | `test/unit/CoreRead.t.sol` | Mocked precompiles (`vm.mockCall`, `vm.etch`); no fork. | Tested |

## 3. Asset ids (`src/CoreAssetIds.sol`)

Test contract `AssetIdsSymTest`, unbounded inputs.

| Property | Checks | Status |
|----------|--------|--------|
| Spot asset id is `10000 + index`, with no overflow and no collision with the builder-perp range. | `check_spotAssetId` | Proven (Halmos) |
| Builder perp id is `100000 + dex * 10000 + index`, injective on its domain. | `check_builderPerpAssetId` | Proven (Halmos) |
| Outcome asset id is `100000000 + 10 * outcome + side`, injective on its domain. | `check_outcomeAssetId` | Proven (Halmos) |
| Token system address is `0x20` followed by the big-endian index, and `tokenIndexOfSystemAddress` is its inverse. | `check_tokenSystemAddress_layout`, `check_tokenIndexOfSystemAddress_inverse` | Proven (Halmos) |

## 4. Unit conversions (`src/CoreUnits.sol`)

Test contract `UnitsSymTest`. Inputs are unbounded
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
| Bridge: for a price with 5 + k digits, `wirePxIncrement` is 10^8 when 10^k >= 10^8 and otherwise the larger of 10^k and the decimal-place unit, and `floorWirePx(p) == p - p % increment`. Zero is mapped to zero. | `check_floorWirePx_matchesFormulaPerMagnitude`, `check_floorWirePx_zero` | Proven (Halmos) |
| **The result of `floorWirePx` is zero or a valid price**, where valid is the documented rule in its existential form: positive, a multiple of the decimal-place unit, and an integer price or of the form m * 10^j with m < 10^5. | Bridge: previous row. Lean: `floorPx_zero_or_docValid`, `exists_magnitude` (every non-zero price below 2^64 has a magnitude k <= 15). | **Proven (Halmos + Lean)** |
| **`floorWirePx` is idempotent**: a price that is valid by the documented rule is returned unchanged, so flooring a floored price changes nothing. | Bridge: the same row. Lean: `floorPx_eq_self_of_docValid`, with the previous row. | **Proven (Halmos + Lean)** |
| **Tick rule in its existential form**: `isValidWirePx(p)` is true exactly when p is positive, a multiple of the decimal-place unit, and an integer price or equal to m * 10^j for some j and some m < 10^5. | Bridge: `check_isValidWirePx_matchesRulePerMagnitude`, `check_isValidWirePx_rejectsZero`. Lean: `atMostFiveFigures_iff`, `ruleAt_iff_docValid`, `exists_magnitude`. | **Proven (Halmos + Lean)** |
| EVM to Core wei (extra decimals 0..18): `evm == core * scale + dust` with `dust < scale`; reverts exactly when the extra decimals are out of `[-2, 18]` or the result exceeds `uint64`. Negative extra decimals: exact multiplication. | `check_evmToCoreWei_decomposition`, `check_evmToCoreWei_negativeExtra_exact`, `check_evmToCoreWei_revertsOnlyWhenUnrepresentable`, `check_weiConversions_rejectOutOfRangeExtra` | Proven (Halmos). The negative case is proven to match this library's stated formula; whether HyperCore uses the same formula is `@custom:unverified`. |
| Core to EVM wei is exact and cannot overflow (extra >= 0); decomposition with remainder (extra < 0); Core to EVM to Core returns the original; EVM to Core to EVM never increases the amount and loses exactly the dust. | `check_coreToEvmWei_exact`, `check_coreToEvmWei_negativeExtra_decomposition`, `check_coreEvmCore_roundTrip`, `check_evmCoreEvm_neverIncreases` | Proven (Halmos) |
| Bridge: `wireNotionalDown(px, sz)` is the EVM quotient by 10^8 of the EVM product; `perpNotional` and `spotNotional` are the EVM product of their arguments. | `check_wireNotionalDown_isQuotientOfProduct`, `check_rawNotional_isProduct` | Proven (Halmos) |
| **Notional consistency.** For a position of `lots` at raw price `rawPx`, with `wireSz = lotsToWireSz(lots)` and `wirePx = perpPxToWire(rawPx)`: `wireNotionalDown(wirePx, wireSz) == perpNotional(lots, rawPx) * 100` exactly (the wire notional is in units of 10^-8, the raw perp notional in units of 10^-6). For spot: `wireNotionalDown(wirePx, wireSz) == spotNotional(lots, rawPx)` exactly. No product wraps. | Bridges: previous row, `check_lotsToWireSz_exact` (`wireSz == lots * 10^(8 - d)`), `check_perpPxToWire_exact`, `check_spotPxToWire_exact` (`wirePx * 10^(6 - d) == rawPx * 10^8`, respectively with 8). Lean: `perp_notional_consistent`, `spot_notional_consistent`, `mul_mod_word_of_lt_two_pow_64`. Also fuzzed in `testFuzz_notional_consistentWithWire`. | **Proven (Halmos + Lean)** |
| Documentation examples of the tick and lot size page. | `test/unit/CoreUnits.t.sol` | Tested |

## 5. Share arithmetic (`src/vault/ShareMath.sol`)

Notation: A total assets, S total shares, V = 10^6 virtual shares, a deposited assets, s shares.
`toShares(a, A, S) = floor(a * (S + V) / (A + 1))`, `toAssets(s, A, S) = floor(s * A / (S + V))`.
Supported range: every argument at most `MAX_AMOUNT` = 2^127 - 1.

### 5.1 Bridge: the code computes the exact formulas

Test contracts `ShareMathLemmaSymTest` and `ShareMathRangeSymTest`. No bound on operand width.

| Step | Statement | Checks or theorems | Status |
|------|-----------|--------------------|--------|
| L1 | For all 256-bit x, y and d != 0: `mulDivDown(x, y, d) == p / d` and `mulDivDown(x, y, d) * d <= p`, where p is `x * y` modulo 2^256. | `check_mulDivDown_isQuotientOfProduct`, `check_mulDivDown_quotientTimesDivisorAtMostProduct` | Proven (Halmos) |
| L2 | For all 256-bit p and d != 0, with q = p / d: `q * d <= p` and `p - q * d < d`. (A statement about EVM division; it involves no library code.) | `check_evmQuotient_remainderBelowDivisor` | Proven (Halmos) |
| L3 | In range, `toShares(a, A, S) == mulDivDown(a, S + V, A + 1)` and `toAssets(s, A, S) == mulDivDown(s, A, S + V)`. | `check_toShares_isMulDivDown`, `check_toAssets_isMulDivDown` | Proven (Halmos) |
| L4 | In range, a, s, A < 2^127, S + V < 2^128, A + 1 < 2^128, and both divisors are non-zero. | `check_factorsAreBelow128Bits` | Proven (Halmos) |
| C | The constants: V is 10^6 and `MAX_AMOUNT` is 2^127 - 1. | `check_virtualSharesConstant`, `check_maxAmountConstant` | Proven (Halmos) |
| L5 | **No wrap.** In range, the EVM expressions of L1 and L3 (product modulo 2^256, then quotient) equal the exact formulas `floor(a * (S + V) / (A + 1))` and `floor(s * A / (S + V))` over the natural numbers. | Lean: `evmToShares_eq`, `evmToAssets_eq` | **Proven (Lean)**. This step was an unchecked arithmetic argument before. |
| R | The conversions revert exactly when an argument exceeds `MAX_AMOUNT`; in particular they never revert, overflow or divide by zero in range. | `check_toShares_revertsExactlyOutsideRange`, `check_toAssets_revertsExactlyOutsideRange` | Proven (Halmos) |

L1, L3, C and L5 together: **in the supported range, `ShareMath.toShares` and `ShareMath.toAssets`
return the exact formulas.** Everything in 5.2 is a Lean theorem about those formulas.

### 5.2 Properties of the exact formulas, full range

All rows: **Proven (Halmos + Lean)**, bridge = 5.1. The Lean theorems hold for all natural
numbers; they apply to the library whenever every conversion involved is called with arguments
in the supported range (for the multi-step properties this includes the intermediate totals
`A + a` and `S + s`). In `ReferenceShareVault` the caps on total assets (2^112 - 1) and on the
share supply (2^127 - 1) keep every conversion in range.

| Property | Lean theorem |
|----------|--------------|
| **Deposit rounding favours the vault**: `s * (A + 1) <= a * (S + V)`, with an error below one share: `a * (S + V) < (s + 1) * (A + 1)`. | `toShares_mul_le`, `lt_toShares_succ_mul` |
| **Redemption rounding favours the vault**: `out * (S + V) <= s * A`, with an error below one asset unit. | `toAssets_mul_le`, `lt_toAssets_succ_mul` |
| **A redemption never exceeds the exact pro-rata claim**: `out * S <= s * A`; and `out <= A` when `s <= S`. | `toAssets_mul_shares_le`, `toAssets_le_totalAssets` |
| **Deposit then redeem never profits**: depositing a and immediately redeeming the minted shares returns at most a, from any prior state. | `deposit_then_redeem_le` |
| **Inflation loss bound**: with `out` the amount returned by depositing a and immediately redeeming, `(a - out - 2) * V < A + 1`, where A is the total assets before the deposit and the subtraction stops at zero. In words: the loss `a - out` is below `(A + 1) / V + 2` asset units. | `deposit_loss_bound` |
| **First-depositor inflation attack never profits**: the attacker deposits a0 into an empty vault, total assets are raised by d (by any means), a victim deposits a, the attacker redeems all its shares and receives at most `a0 + d`. | `inflation_attack_never_profits` (from `sole_holder_redeems_at_most_prior_assets`: the same for any sole holder of s0 shares) |
| **A deposit does not dilute**: for any number h of shares, `toAssets(h, A, S) <= toAssets(h, A + a, S + toShares(a, A, S))`. | `deposit_does_not_dilute` |
| **A redemption does not dilute**: for any h and any `s <= S`, `toAssets(h, A, S) <= toAssets(h, A - toAssets(s, A, S), S - s)`. | `redeem_does_not_dilute` |

### 5.3 Direct checks kept for comparison, bounded

Test contracts `ShareMathSym16Test` and `ShareMathSym32Test`. Bounds: asset amounts below 2^16
(respectively 2^32), share amounts below 2^36 (respectively 2^52). These are the direct Halmos
statements of two properties of 5.2 on the compiled code, without Lean, inside the bounds. They
add no range to 5.2; they are an independent check of the same statements.

| Property | Checks | Status |
|----------|--------|--------|
| Deposit then redeem never profits. | `check_depositThenRedeem_neverProfits` | Proven (Halmos) within the bounds |
| A redemption never exceeds the pro-rata claim. | `check_redeem_neverExceedsProRata` | Proven (Halmos) within the bounds |
| The library constant V is 10^6. | `check_virtualSharesConstant` | Proven (Halmos) |

Direct Halmos statements of the loss bound, the inflation attack and the two no-dilution
properties existed earlier and timed out; they were removed when the Lean proofs replaced them
(see "Changes to statements" below).

## 6. Reference vault (`src/vault/ReferenceShareVault.sol`)

### 6.1 Single operations

Test contract `VaultSymTest`, solver Bitwuzla. Each check is an **inductive step**: the vault is
put in an arbitrary accounting state (symbolic idle assets, external assets, share supply, report
time, share balances of three symbolic accounts, token balances and allowances, block time) that
satisfies `idleAssets <= asset.balanceOf(vault)`, one operation is executed with a symbolic caller
and symbolic arguments, and the exact post-state is asserted. The third account is any address
other than the caller and the receiver, so "its balance is unchanged" covers every other account.

Assumptions: the asset is `MockERC20`, a plain ERC-20 (no fees, no hooks, no rebasing); the
caller is not the vault or the token; the manager is a fixed address. The receiver may be any
address, including the vault. Executions in which the operation reverts are not constrained by
these checks.

| Property | Checks | Status |
|----------|--------|--------|
| Initial state is empty and solvent; `MAX_TOTAL_ASSETS` is 2^112 - 1 and `ShareMath.MAX_AMOUNT` is 2^127 - 1. | `check_initialState` | Proven (Halmos) |
| **Deposit**: mints exactly the previewed shares, never zero; supply and the receiver's balance grow by the same amount; the supply stays at most `MAX_AMOUNT`; idle assets grow by exactly the deposit; exactly that many tokens move from the caller to the vault; total assets stay within the cap; other balances, the external value and the report time are unchanged; solvency is preserved. | `check_deposit_effects` | Proven (Halmos) |
| **Redeem**: pays exactly the previewed assets, at most the idle assets; burns exactly the shares from the caller, who held at least that many; supply shrinks by the same amount; exactly that many tokens move to the receiver; solvency is preserved. | `check_redeem_effects` (receiver other than the vault), `check_redeem_toVault_effects` (receiver is the vault: same accounting, no token moves) | Proven (Halmos) |
| Share transfer moves shares only, and at most the caller's balance. | `check_transfer_effects` | Proven (Halmos) |
| **Report** is manager-only, sets the external value and the report time, respects the cap, and touches nothing else. | `check_report_effects` | Proven (Halmos) |
| **Deploy and recall** are manager-only and value-neutral: total assets are unchanged, tokens move between vault and manager by exactly the amount, which is at most the idle (respectively external) assets. | `check_deploy_effects`, `check_recall_effects` | Proven (Halmos) |
| **Donations do not move the price**: tokens sent directly to the vault change no accounting variable and no preview. | `check_donation_doesNotMovePrice` | Proven (Halmos) |
| Withdrawal never exceeds pro-rata; rounding favours the vault on both paths. | `redeem` pays `ShareMath.toAssets(...)` and `deposit` mints `ShareMath.toShares(...)` (asserted through the previews in the checks above), so section 5.2 applies. | Proven (Halmos + Lean) |

### 6.2 Whole histories

`lean/HyperCoreVerified/Vault.lean` defines a transition system: a state holds idle assets,
external assets, the share supply, the share balance of every account and the tokens held by the
vault; there is one kind of step per operation (deposit, redeem, redeem to the vault itself,
transfer, report, deploy, recall, and a donation of tokens by anyone), with the pre-conditions and
effects that the checks of 6.1 prove for the contract. Deposit and redemption amounts are
arbitrary in the model: these invariants do not depend on the price.

| Property, for every state reachable from the initial state by any finite sequence of steps | Lean theorem | Status |
|----------|--------------|--------|
| **The share supply equals the sum of all share balances.** | `inv_of_reachable` (field `supply_eq_sum`), by `inv_init` and `inv_step` | Proven (Lean) for the model |
| **Solvency**: idle assets are at most the tokens held. | `inv_of_reachable` (`idle_le_held`) | Proven (Lean) for the model |
| Total assets are at most the cap. | `inv_of_reachable` (`total_le_cap`) | Proven (Lean) for the model |
| The share supply is at most `MAX_AMOUNT`, so every later conversion is in the supported range. | `inv_of_reachable` (`supply_le_max`) | Proven (Lean) for the model |
| No account holds more shares than the supply. | `bal_le_supply_of_reachable` | Proven (Lean) for the model |
| All shares together claim at most the total assets. | `all_shares_claim_le_total` | Proven (Lean) for the model |

**What links the model to the contract, and what does not.** The induction over histories is
machine-checked. Each step of the model was written to state the effect that a 6.1 check proves
for the compiled contract, and the mutation checks show that those checks fail when the contract
deviates. The correspondence between a Lean step and a Solidity check is established **by reading
them side by side; no tool checks it**. Three further assumptions are in the model and not in any
check: (a) the list of steps is complete, that is, the contract has no other function that changes
state (true by inspection of the source: `deposit`, `redeem`, `transfer`, `report`, `deploy`,
`recall`); (b) the vault's tokens leave only through the vault's own calls (true for a plain
ERC-20, because the vault never grants an allowance); (c) the asset is a plain ERC-20. The same
invariants are also exercised by invariant fuzzing of the contract itself (below).

### 6.3 Tested only

| Property | Where | Status |
|----------|-------|--------|
| Re-entry from a token hook into any state-changing function is rejected. | `test/unit/VaultReentrancy.t.sol` | Tested |
| Six invariants over random sequences of operations on the contract: idle assets are backed by tokens, surplus equals donations, supply equals the sum of balances, total assets equal net flows plus reported profit and loss, all shares together claim at most total assets, total assets within the cap. | `test/fuzz/VaultInvariant.t.sol` | Tested (64 runs of 64 calls) |
| Behaviour with stale reports, zero supply with value, zero assets with supply, dust redemptions, an asset address without code. | `test/unit/ReferenceShareVault.t.sol` | Tested |

Not covered by any check: the truth of the manager's report; fee-on-transfer, rebasing or
malicious asset tokens beyond the re-entrancy test; liveness (a redemption can be refused when
idle assets are insufficient or the report is stale).

## 7. Real CoreWriter payloads (`test/unit/CoreWriterLogReplay.t.sol`)

Status of everything in this section: **Tested** against a sample of public chain data, and,
in the last two rows, **observed** in one testnet run of this library; not proven. The sample, the per-id counts and the meaning of each column are in the README section
"Evidence from real chain data".

| Property | Where | Result |
|----------|-------|--------|
| Every sampled payload with a documented action id is accepted by the library decoder and re-encodes to the same bytes. | `test_replay_mainnetLogs` (114 payloads, ids 1, 3, 4, 6, 7, 9, 10, 11, 12, 13, 15, 16), `test_replay_testnetLogs` (87 payloads, ids 1, 3, 6, 7, 9, 11, 12, 13, 15, 16, 17) | 201 of 201 |
| A HyperCore record matching the decoded fields exists shortly after the log. | `tools/pair_effects.py`, results in `test/fixtures/corewriter-effects-*.json` (not re-checked by `forge test`: it needs the network) | Found for ids 1, 3, 4, 6, 7, 13 (55 of 58 checked payloads) and for 3 of 12 checked payloads of id 11. Not attempted for ids 9, 10, 12, 15, 16, 17. |
| Ids 2, 5, 8 | | Not in the sample. |
| The payload of the `RawAction` log of each of the 34 transactions of the testnet run of 2026-12-15 equals the output of the library encoder for the parameters recorded for that step. | `test_emittedBytesEqualEncoderOutput` in `test/unit/TestnetRunFixture.t.sol`, fixture `test/fixtures/testnet-run-2026-12-15.json` (all 16 action ids). The account, transaction hashes and block positions are withheld; the fixture bytes are as emitted except that four addresses (sender, recipient, API wallet, builder), the client order ids, one order id and the API wallet name are replaced consistently by placeholders in bytes and parameters (`docs/TESTNET_RUN.md`), so the test checks the substituted payloads. | 34 of 34 |
| An action sent by this library changed HyperCore testnet state as the action describes. | Read-backs before and after each step, `docs/TESTNET_RUN.md` and `docs/testnet-run/` (not re-checked by `forge test`: it needs the network and a funded key) | **Observed, not proven**, for ids 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16, 17, for a few parameter sets each. No observable effect for id 8. For ids 15 and 17 some amounts had no observable effect (`docs/TESTNET_RUN.md`, "Second session"). |
| The decoder of `0x811` accepts responses that the chain really returned (testnet after a supply and after a full withdrawal; one mainnet lender). | `test/unit/BorrowLendUserStateObserved.t.sol`, raw responses in `docs/precompile-probe-0x811-success-2026-12-15.txt` | 3 of 3 |

Limits: the sample covers about 30,500 mainnet blocks and 20,000 testnet blocks of one day; at
most 12 payloads per id were kept and replayed; a strict decoder that accepts real payloads says
nothing about payloads nobody sent; the pairing relies on the public info API and on a time
window, and "no record found" does not mean rejected.

## Mutation checks

`python proofs/mutation_check.py` introduces one defect at a time into the library and runs the
corresponding check, which must then fail. Results are in `mutation-report.txt`; the list of
defects and the findings are discussed in `docs/REVIEW.md`. For a property proven with Lean, the
mutated function must make a **bridge check** fail: the Lean theorem is about the formula, so a
change of the code can only be noticed where code and formula are compared.

## Changes to statements

This section lists every place where the statement that is now proven differs from the statement
that was previously listed as not decided, argued or bounded.

| Property | Before | Now |
|----------|--------|-----|
| No dilution on deposit and on redemption | A Halmos check for one holder with h shares, h at most the supply, amounts below 2^16 (shares below 2^36). Not decided. | Lean, any natural numbers, **any h** (the bound "h at most the supply" is not needed). Redemption keeps the hypothesis `s <= S`. Stronger than before. |
| Inflation loss bound | `loss < (A + 1) / V + 2`, with a rounded-down quotient, as a bounded Halmos check. Not decided. | `(a - out - 2) * V < A + 1` with subtraction that stops at zero. For whole numbers this is the same inequality as `a - out < (A + 1) / V + 2` read with an exact quotient, and it implies `a - out <= (A + 1) / V + 2` with the rounded-down quotient. **The strict inequality with the rounded-down quotient is not claimed.** |
| First-depositor attack | Bounded Halmos check with an explicit attacker deposit into an empty vault. Not decided. | Lean, all natural numbers; also proven in the more general form "a sole holder of any s0 shares". |
| Deposit then redeem; redemption at most pro-rata | Halmos, bounded at 2^32 / 2^52. | Lean, all natural numbers; applies to the code in the supported range through the bridge. The bounded checks are kept. |
| No wrap (step L5) | Written arithmetic argument. | Lean theorems `evmToShares_eq`, `evmToAssets_eq`. |
| Result of `floorWirePx` is valid | Halmos check `isValidWirePx(floorWirePx(p))` and a per-magnitude variant. Not decided. | Stated against the **documented rule in existential form** in Lean (`DocValid`), not against the library function `isValidWirePx`. That `isValidWirePx` agrees with `DocValid` is the separate row "Tick rule in its existential form". Zero input is a separate Halmos check. The composition "the result passes `isValidWirePx`" follows from the two rows by logic across the two tools and is not a single machine-checked statement. |
| Idempotence of `floorWirePx` | Not claimed as proven. | Lean: a valid price is a fixed point, where the magnitude index is that of the price itself. |
| Notional consistency | Halmos check on a product of unknowns. Not decided. | Lean, from four bridge checks. |
| Whole-history vault invariants | "Induction over the proven steps", argued. | Lean induction over a model of the steps; the link from model to contract is by reading (section 6.2). |
| Vault redeem check | Assumed the receiver is not the vault. | The assumption is removed; the case is a second check, `check_redeem_toVault_effects`. |
| Dynamic lengths | Seven name lengths; five response lengths per type. | Every name length up to 128 and every response length up to 256. Still bounded. |

Removed checks: `UnitsOpenSymTest` (7 checks) and `ShareMathOpenSym16Test` (4 checks), all of which
timed out and none of which was ever counted as a proof. Their statements are the rows above.

## Still not proven

| Item | Why |
|------|-----|
| Acceptance by HyperCore of an action encoded by this library | Not a property a tool here can prove; it can only be observed. Nothing was submitted on mainnet. On testnet (2026-12-15, `docs/TESTNET_RUN.md`) an effect was observed for ids 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16 and 17, for a few parameter sets each, and no observable effect for id 8 (it needs a token deployer). For ids 15 and 17 the effect depended on the amount; the rules that fit (a lower bound on a first supply between 1.0 and 2.0 USDC; 100000 `wei` per outcome share) are not stated by the sources. Testnet acceptance is evidence about mainnet, not proof. Besides that there is section 7: real payloads of 13 of the 16 action ids decode and re-encode exactly, and for 7 ids a matching HyperCore effect was found. |
| Action id 14 | Seen on mainnet (9 logs, one sender), absent from the documented table, not implemented. |
| That every real response of precompile `0x811` has the checked layout | Successful responses were observed for two accounts (one on testnet, one on mainnet) and are decoded in a unit test; users without borrow-lend state get an error. That is three responses, not a proof about the precompile. See `docs/SOURCES.md`. |
| Continuous integration | No result of `.github/workflows/ci.yml` is recorded; it has not been confirmed to pass. |
| `lake build` of the Lean project | Not run; the Lean files were compiled in local mode (see "Lean check"). |
| The identity between each Solidity bridge assertion and the Lean definition it mirrors; the correspondence between the Lean vault model and the contract | Established by reading. No tool that ran here connects Solidity source or bytecode to Lean terms. |
| Add-API-wallet names longer than 128 bytes; fixed-size responses longer than 256 bytes; strings and arrays in variable-size responses beyond the stated bounds | Halmos cannot allocate memory of symbolic length, so each length is a separate concrete case; the set of lengths is unbounded. Fuzzed. |
| Variable-size responses that are not valid ABI encodings | Handled by compiler-generated `abi.decode`; no property is claimed. |
| The two conversions marked `@custom:unverified` (negative `evmExtraWeiDecimals`) | Proven to match this library's stated formula; whether HyperCore uses that formula is not documented by a worked example. |
| Re-entrancy protection of the vault | Unit tested with a hooked token; the symbolic checks use a plain token. |
| Behaviour of the vault with a non-standard asset token | Out of scope of every check. |
| The compiler, the solvers, Halmos' model of the EVM, the Lean kernel and mathlib | Trusted. |

## Totals of the recorded run

| Test contract | Solver | Passed | Not decided | Counterexamples | Bound warnings |
|---------------|--------|--------|-------------|-----------------|----------------|
| `CodecSymTest` | cvc5-int | 55 | 0 | 0 | 0 |
| `ReadSymTest` | bitwuzla | 66 | 0 | 0 | 0 |
| `ReadDynamicSymTest` | cvc5-int | 7 | 0 | 0 | 0 |
| `AssetIdsSymTest` | cvc5-int | 5 | 0 | 0 | 0 |
| `UnitsSymTest` | cvc5-int | 33 | 0 | 0 | 0 |
| `ShareMathLemmaSymTest` | cvc5-int | 6 | 0 | 0 | 0 |
| `ShareMathRangeSymTest` | cvc5-int | 3 | 0 | 0 | 0 |
| `ShareMathSym16Test` | cvc5-int | 3 | 0 | 0 | 0 |
| `ShareMathSym32Test` | cvc5-int | 3 | 0 | 0 | 0 |
| `VaultSymTest` | bitwuzla | 9 | 0 | 0 | 0 |
| **Total** | | **190** | **0** | **0** | **0** |

The report is assembled from one invocation of `proofs/run.sh <Contract>` per test contract, made
between 21:10 and 21:42 UTC on 2026-12-14 (2026-12-15 in the local time zone of the machine); each
section of `halmos-report.txt` carries its own command line and timestamp. A single invocation of
`bash proofs/run.sh` runs the same ten commands in sequence.

Runs that are **not** part of the record, reported for completeness:

- With the loop bound at its default of 20, the "every length" checks passed while exploring only
  the first 20 lengths; Halmos printed a bound warning. The recorded run uses 300 for those
  contracts and has no warning.
- `ReadSymTest` was run twice in full with `cvc5-int`. Each time 64 of 66 checks passed and two
  "every length" checks hit the solver timeout on one query (`Position` and `UserVaultEquity` the
  first time, `AccountMarginSummary` and `Bbo` the second); run on their own, the first two
  passed. With Bitwuzla all 66 pass, in two runs out of two. The recorded run uses Bitwuzla for
  this contract.
- An attempt to run every contract with loop bound 300 was stopped after `UnitsSymTest` had run
  for more than eight minutes (it takes about two minutes with bound 20).

`forge test`: 127 tests passed, 0 failed, 0 skipped, in 13 suites (fuzz tests with 1000 runs
each; one invariant suite with 6 invariants, 64 runs of 64 calls; the log replay test over 201
real payloads; the comparison of the 34 payloads of the testnet run; three observed responses
of `0x811`). The count was 123 in 11 suites when the Halmos run was recorded; the tests added
since then are `test/unit/TestnetRunFixture.t.sol` and
`test/unit/BorrowLendUserStateObserved.t.sol`, and nothing under `src/` or `test/symbolic/`
changed, so the Halmos checks were not rerun (the mutation checks were, see below).

Mutation checks, rerun in full on 2026-12-15: 42 distinct defects, every one detected by at least one check (45 runs: 42 killed; 2 solver timeouts of `cvc5-int`, on defects that the same checks kill with Yices; 1 survivor kept on purpose, the defect that the three direct `floorWirePx` checks miss and the bridge check kills). The summary at the end of `proofs/mutation-report.txt` counts both runs and distinct defects. See `docs/REVIEW.md`.

