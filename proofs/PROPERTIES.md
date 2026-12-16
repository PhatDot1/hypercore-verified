# Properties

What was checked, with which tool, on which object and over which domain. The results are those
of one run of each tool, recorded in `halmos-report.txt`, `lean-report.txt` and
`mutation-report.txt`. Each record names the commit it ran on, the same for the three; `src/`, `test/` and `lean/` are
unchanged since that commit.

## Labels

| Label | Tool | Object | What a row with this label states |
|-------|------|--------|-----------------------------------|
| **Checked (Halmos)** | Halmos 0.3.3, symbolic execution | The bytecode of a test contract in `test/symbolic/`, compiled with solc 0.8.28, EVM version cancun, optimizer 200 runs, without the IR pipeline. The library functions are `internal`, so their code is part of the test contract. `VaultSymTest` calls `VaultHarness` (the vault with added state setters) and `MockERC20`. | Each assertion of the named `check_*` function was executed for the stated inputs and each solver query returned "no counterexample" within the timeout. Other compiler settings and the deployed bytecode of an integrating contract are not covered. |
| **Lean theorem (model)** | Lean 4.36.0 with mathlib v4.36.0 | Definitions written by hand in `lean/`: the share formulas and the tick rule over the natural numbers, and a transition system for the vault. | The named theorem is accepted by Lean. How the definitions correspond to the Solidity code is stated with each group of rows; no tool connects the two. |
| **Tested** | Foundry | The contracts under `src/` through unit, fuzz (1000 runs) and invariant tests (64 runs of 64 calls). | The named tests pass. |
| **Observed** | Chain reads and testnet transactions | HyperCore testnet or mainnet on the stated date. | Seen in the recorded sessions or probes for the values tried. |

A row carries the weakest label that applies to the whole statement. Where one statement rests
on two tools, each part is a row of its own.

## Run

| Item | Value |
|------|-------|
| Halmos | 0.3.3; `bash proofs/run.sh`, ten test contracts in sequence, one Halmos invocation each. Header of `halmos-report.txt`: date, commit, compiler settings, solver binaries with SHA-256; each section names its own date and commit. |
| Solvers | cvc5 1.2.1 through the Halmos solver name `cvc5-int` (bit-vectors translated to integers) for eight contracts; Bitwuzla 0.8.1 for `VaultSymTest` and `ReadSymTest`. The checks with division or remainder are run with `cvc5-int`; the vault checks, which involve storage mappings keyed by symbolic addresses, with Bitwuzla. |
| Solver timeout | 240 s per assertion, locally and in CI. |
| Loop bound | 20 (`halmos.toml`); 300 for `CodecSymTest`, `ReadSymTest` and `ReadDynamicSymTest`, whose "every length" checks compare a symbolic length with up to 257 concrete lengths. The only loop with a symbolic condition in the library, `CoreUnits._fiveFigureUnit`, runs at most 15 times for a `uint64`. Halmos prints a warning when the bound cuts a path; `proofs/run.sh` copies such warnings into the report. |
| Lean | `HV_MATHLIB_FROM=<project with mathlib v4.36.0 built> bash lean/scripts/check.sh` (local mode: each file compiled with `lean` against an existing mathlib build of the same toolchain and tag). The script fails on `sorry`, `admit`, `native_decide`, an `axiom` declaration, an axiom other than `propext`, `Classical.choice`, `Quot.sound`, or a difference between the names of the declared public theorems and the names audited. |
| Machine | Windows 11; Halmos installed with the `safe-pysha3` stand-in of `tools/windows-sha3-shim`. |

Totals are at the end of this file.

## 1. CoreWriter action codec (`src/CoreActionCodec.sol`)

Test contract `CodecSymTest`. Field values range over their Solidity types unless stated.

| Property | Check or test | Domain | Label |
|----------|---------------|--------|-------|
| Layout. The encoding of each of the 16 actions has the documented length, starts with `0x01` and the 3-byte big-endian action id (literals taken from the documentation table), and holds each field in its own 32-byte word in the documented order. | `check_<action>_layout_roundTrip` (15 fixed-size actions), `check_header_layout` | All field values the encoder accepts. | Checked (Halmos) |
| Round trip. `decode(encode(x)) == x`. | same checks | same | Checked (Halmos) |
| Canonical decoding. If a decoder accepts a byte string, encoding the decoded fields again gives the same byte string. | `check_<action>_decode_isCanonical` | Byte strings of the length of that action, symbolic content. Other lengths are rejected by a length comparison (unit and fuzz tests, `CodecStrictness.t.sol`). | Checked (Halmos) |
| Code values: time in force 1/2/3, finalize variant 1/2/3, borrow-lend 0/1, abstraction 1/2/3, spot dex `uint32` max. | `check_limitOrder_tifCodes`, `check_finalizeEvmContract_variantCodes`, `check_borrowLend_opCodes`, `check_setAbstraction_codes`, `check_sendAsset_spotDexConstant` | Concrete. | Checked (Halmos) |
| Outcome operation: the typed encoders set the unused fields to zero and agree with the generic encoder; the decoder rejects a non-zero unused field. | `check_outcomeOperation_layout_roundTrip`, `check_outcomeOperation_typedEncoders`, `check_outcomeOperation_decode_isCanonical` | All field values the encoder accepts. | Checked (Halmos) |
| The encoding of a USD class transfer equals the expression in the documentation's example contract. | `check_usdClassTransfer_matchesDocumentationExample` | All field values. | Checked (Halmos) |
| Add API wallet (dynamic string): layout and round trip. | `check_addApiWallet_layout_roundTrip_everyLengthUpTo128`, `..._len{0,1,31,32,33,64,65}` | Name lengths 0 to 128 bytes, symbolic content. | Checked (Halmos) |
| Add API wallet: canonical decoding. | `check_addApiWallet_decode_isCanonical_everyLengthUpTo128`, `..._100bytes`, `..._len{1,31,32,33,64,65}` | Inputs whose length word is at most 128. | Checked (Halmos) |
| Add API wallet with longer names: round trip; memory after the decoded string is intact. | `testFuzz_addApiWallet_roundTrip`, `testFuzz_addApiWallet_long`, `test_addApiWallet_sizes` (lengths 120 to 1100) | Fuzzed and enumerated lengths. | Tested |
| `peekHeader` inverts `header`. | `check_peekHeader_inverse` | Action ids below 2^24. | Checked (Halmos) |
| Cancel by cloid: the encoder and the decoder reject cloid 0. | `check_cancelByCloid_layout_roundTrip` (asserts a non-zero cloid on the accepted path), `test_cancelByCloid_zeroReverts` | All field values. | Checked (Halmos); the revert itself Tested |
| USDC transfer between perp dexes: `encodeDexUsdcTransfer(account, src, dst, usd)` is action 13 with destination `account`, no sub-account, token 0 and amount `usd * 100`; it reverts when and only when `src == dst`, `usd == 0` or `usd * 100` exceeds 64 bits. | `check_dexUsdcTransfer` | All field values. | Checked (Halmos) |
| Each decoder accepts the encoding of its own action only (16 by 16 sample matrix); trailing bytes, truncation, a dirty high bit in any word, a wrong version byte and a little-endian id are rejected; a single flipped bit is rejected or decodes to fields that encode to the flipped bytes; the encoders agree with `abi.encodePacked(uint8(1), uint24(id), abi.encode(fields))`. | `test/unit/CodecStrictness.t.sol` (12 tests), `test/fuzz/CodecBoundaryFuzz.t.sol` (8 tests at type boundaries), `test/unit/CoreActionCodec.t.sol` (29 tests, known-answer encodings) | Samples and fuzzed inputs. | Tested |
| The sender functions pass the codec bytes to the CoreWriter address. `limitOrderChecked` reverts for a price that fails `isValidWirePx`, a zero size and a size off the lot grid, and otherwise sends the order. | `test/unit/CoreActionSender.t.sol`, `test/unit/CheckedSendAndBoundedRead.t.sol` | A mock at the CoreWriter address. | Tested |

Not covered here: that HyperCore accepts these bytes. Section 7 lists what was observed.

## 2. Read precompile decoders (`src/CoreRead.sol`)

Test contracts `ReadSymTest` (fixed-size responses) and `ReadDynamicSymTest` (variable-size
responses). The success flag and each response byte are symbolic. N is the documented size of
a response type.

| Property | Check or test | Domain | Label |
|----------|---------------|--------|-------|
| The decoder does not revert. `ok` is true when and only when the call succeeded, the response is N bytes long and each field fits its documented type. When `ok`, each returned field equals the corresponding word; otherwise the returned value is zero. | `check_decode<Type>_everyLengthUpTo256` and `check_decode<Type>_len<L>` for `Position`, `SpotBalance`, `UserVaultEquity`, `DelegatorSummary`, `Bbo`, `AccountMarginSummary`, `BorrowLendUserState`, `BorrowLendReserveState`, `OutcomeStatus`, `Uint64`, `Bool` | Response lengths 0 to 256 bytes (the length is a symbolic argument and the check branches on each value), and the lengths 0, N - 32, N - 1, N, N + 32 separately. | Checked (Halmos) |
| The same decoders on longer and arbitrary responses. | `testFuzz_decoders_neverRevert`, `testFuzz_fixedDecoders_exactLength` | Fuzzed. | Tested |
| The 21 address constants are `0x800` to `0x814` in the documented order. | `check_precompileAddresses` | Concrete. | Checked (Halmos) |
| `documentedGasCost` is `2000 + 65 * (input + output)`. | `check_documentedGasCost` | Lengths below 2^32. | Checked (Halmos) |
| Variable-size readers (`delegations`, `perpAssetInfo`, `spotInfo`, `tokenInfo`, `tokenSupply`): a failed call, or a response shorter than 64 bytes, makes the reader revert with `PrecompileReadFailed(precompile)`. | `check_dynamicReaders_revertOnFailedCall`, `check_dynamicReaders_revertOnShortResponse` | A stub at the precompile address; response lengths 0 to 63 bytes. | Checked (Halmos) |
| Variable-size readers: when the response is the ABI encoding of a value, the reader returns that value. | `check_perpAssetInfo_returnsEncodedValue`, `check_spotInfo_returnsEncodedValue` (names of 0 to 40 bytes), `check_tokenInfo_returnsEncodedValue` (name of 0 to 33 bytes, 0 to 3 spot markets), `check_tokenSupply_returnsEncodedValue` (0 to 4 balances), `check_delegations_returnsEncodedValue` (0 to 4 delegations) | Responses produced by `abi.encode` within those bounds. A response of 64 bytes or more that is not a valid encoding goes to the compiler-generated `abi.decode`; one such case is unit tested. | Checked (Halmos) |
| `x` and `tryX` send the documented argument encoding to the documented address, revert or return `false` on a failed call, and decode responses recorded from mainnet. `positionOfAsset`, `markPxOfAsset`, `oraclePxOfAsset` and `perpAssetInfoOfAsset` call the precompile with the perp index. `rawReadBounded` returns a response of at most the bound and reports a longer one as failed, without writing over later memory. | `test/unit/CoreRead.t.sol` (29 tests), `test/unit/CheckedSendAndBoundedRead.t.sol` | Mocked precompiles; no fork. | Tested |

## 3. Asset ids (`src/CoreAssetIds.sol`)

Test contract `AssetIdsSymTest`. Inputs range over their Solidity types.

| Property | Check or test | Label |
|----------|---------------|-------|
| Spot asset id is `10000 + index` and stays in `[10000, 100000)`. | `check_spotAssetId` | Checked (Halmos) |
| Builder perp id is `100000 + dex * 10000 + index`, in `[110000, 10^8)`, injective; the function reverts when and only when `dex == 0`, `index >= 10000` or the id would reach 10^8. | `check_builderPerpAssetId`, `check_builderPerpAssetId_revertsExactly` | Checked (Halmos) |
| Outcome asset id is `10^8 + 10 * outcome + side`, side 0 or 1, injective. | `check_outcomeAssetId` | Checked (Halmos) |
| `builderPerpIndex(dex, n)` is `dex * 10000 + n`, the asset id less 100000. | `check_builderPerpIndex` | Checked (Halmos) |
| `perpIndexOfAssetId` returns the id below 10000 and `id - 100000` in `[110000, 10^8)`, and reverts for the other ids; it is injective where it returns. `assetIdOfPerpIndex` is its inverse. `perpDexOfAssetId` returns dex 0 for a default-dex id and the dex and index of a builder id. | `check_perpIndexOfAssetId`, `check_perpIndexOfAssetId_injective`, `check_assetIdOfPerpIndex`, `check_perpDexOfAssetId` | Checked (Halmos) |
| Token system address is `0x20` followed by zeros and the big-endian index; `tokenIndexOfSystemAddress` is its inverse. The two-argument forms map the given HYPE token index to `0x2222…2222` and back, and agree with the one-argument forms for other tokens. | `check_tokenSystemAddress_layout`, `check_tokenIndexOfSystemAddress_inverse`, `check_tokenSystemAddress_withHype` | Checked (Halmos) |
| The asset id space splits into default perps, spot, the unused range 100000 to 109999, builder perps and outcomes; boundary values of each formula. | `test/unit/UnitsIdsBoundaries.t.sol`, `test/unit/CoreAssetIds.t.sol` | Tested |
| The read precompiles `0x800`, `0x806`, `0x807`, `0x80a`, `0x813` take the perp index and `0x80e` takes the asset id. HYPE has token index 150 on mainnet and 1105 on testnet. | `docs/BUILDER_DEX.md` rules 1 to 5; spot metadata read on 2026-12-16 | Observed |

## 4. Unit conversions (`src/CoreUnits.sol`)

Test contract `UnitsSymTest`. Inputs range over their Solidity types (`uint64` amounts and
prices, `uint8` decimals, `int8` extra decimals, `uint256` EVM amounts). The specification side
uses a literal table of powers of ten.

| Property | Check or test | Label |
|----------|---------------|-------|
| `pow10(n)` equals the table for n <= 18 and reverts for n > 31. | `check_pow10_matchesTable`, `check_pow10_revertsAbove31`; 19 <= n <= 31 unit tested | Checked (Halmos) |
| Lots to wire size: `wire == lots * 10^(8 - szDecimals)` in 256-bit arithmetic; reverts when and only when `szDecimals > 8` or the result exceeds `uint64`. | `check_lotsToWireSz_exact`, `check_lotsToWireSz_revertsOnlyWhenUnrepresentable` | Checked (Halmos) |
| Size round trip; wire to lots rounds down by less than one lot; the exact variant accepts multiples only; `floorWireSz` rounds down within one lot and is idempotent. | `check_lotsToWireSz_roundTrip`, `check_wireSzToLotsDown_isFloor`, `check_wireSzToLotsExact_onlyAcceptsMultiples`, `check_floorWireSz_properties` | Checked (Halmos) |
| Raw perp price to wire: `wire * 10^(6 - szDecimals) == raw * 10^8`; reverts when and only when unrepresentable. Spot: the same with 8 in place of 6. | `check_perpPxToWire_exact`, `check_perpPxToWire_revertsOnlyWhenUnrepresentable`, `check_spotPxToWire_exact`, `check_spotPxToWire_revertsOnlyWhenUnrepresentable` | Checked (Halmos) |
| Price round trips; wire to raw rounds down or up by less than one raw unit; up equals down on multiples. | `check_perpPx_roundTrip`, `check_spotPx_roundTrip`, `check_wireToPerpPx_rounding`, `check_wireToSpotPx_rounding` | Checked (Halmos) |
| Tick rule per magnitude: for a price with 5 + k digits (k = 0 to 15, which covers the non-zero `uint64` values), `isValidWirePx` is true when and only when the price is a multiple of the decimal-place unit and is an integer price or a multiple of 10^k. Zero is not valid. | `check_isValidWirePx_matchesRulePerMagnitude`, `check_isValidWirePx_rejectsZero` | Checked (Halmos) |
| `isValidWirePx` agrees with a reference that counts decimal places and significant digits. | `testFuzz_isValid_matchesReference` | Tested |
| `floorWirePx` does not revert for valid decimals, rounds down by less than one increment, returns zero only below the increment, and returns unchanged a price that passes `isValidWirePx`. For a price with 5 + k digits the increment is 10^8 when 10^k >= 10^8 and otherwise the larger of 10^k and the decimal-place unit, and the result is `p - p % increment`. Zero maps to zero. | `check_floorWirePx_neverRevertsForValidDecimals`, `check_floorWirePx_roundsDownWithinIncrement`, `check_floorWirePx_fixesPricesThatPassIsValid`, `check_floorWirePx_matchesFormulaPerMagnitude`, `check_floorWirePx_zero` | Checked (Halmos) |
| For the model functions `floorPx` and `increment`, defined in `lean/HyperCoreVerified/Tick.lean` by the per-magnitude formula of the previous row: the result of `floorPx` is zero or satisfies the documented rule in the form "positive, a multiple of the decimal-place unit, and an integer price or m * 10^j with m < 10^5" (`DocValid`); a `DocValid` price is returned unchanged; the per-magnitude rule is equivalent to `DocValid`; each non-zero price below 2^64 has a magnitude k <= 15. | `floorPx_zero_or_docValid`, `floorPx_eq_self_of_docValid`, `floorPx_le`, `atMostFiveFigures_iff`, `ruleAt_iff_docValid`, `exists_magnitude` | Lean theorem (model) |
| The result of `floorWirePx` is zero or valid by the digit-counting reference, and is the greatest valid price not above the input on four windows of 6000 consecutive prices. | `testFuzz_floor_validByReference`, `test_floor_isGreatestValidBelow_smallExhaustive` | Tested |
| `ceilWirePx`: for a price with 5 + k digits the result is the price itself when it is a multiple of the increment and otherwise `p - p % increment + increment`; it is at least the input and exceeds it by less than one increment; it reverts for zero, and when and only when the rounded value exceeds `uint64` otherwise. | `check_ceilWirePx_matchesFormulaPerMagnitude`, `check_ceilWirePx_zeroReverts` | Checked (Halmos) |
| The result of `ceilWirePx` is valid by the digit-counting reference, and is the least valid price not below the input on four windows of 6000 consecutive prices. | `testFuzz_ceil_validByReference`, `test_ceil_isLeastValidAbove_smallExhaustive` | Tested |
| EVM to Core wei (extra decimals 0 to 18): `evm == core * scale + dust` with `dust < scale`; negative extra decimals: `core == evm * scale`; reverts when and only when the extra decimals are outside `[-2, 18]` or the result exceeds `uint64`. | `check_evmToCoreWei_decomposition`, `check_evmToCoreWei_negativeExtra_exact`, `check_evmToCoreWei_revertsOnlyWhenUnrepresentable`, `check_weiConversions_rejectOutOfRangeExtra` | Checked (Halmos). Whether HyperCore uses this formula for negative extra decimals is not documented by a worked example (`@custom:unverified`). |
| Core to EVM wei: `evm == core * scale` (extra >= 0); decomposition with remainder (extra < 0); Core to EVM to Core returns the original; EVM to Core to EVM does not increase the amount and loses the dust. | `check_coreToEvmWei_exact`, `check_coreToEvmWei_negativeExtra_decomposition`, `check_coreEvmCore_roundTrip`, `check_evmCoreEvm_neverIncreases` | Checked (Halmos) |
| Notional, for the model over the natural numbers (`lean/HyperCoreVerified/Units.lean`): with `wireSz = lots * 10^(8 - d)` and `wirePx * 10^(6 - d) = rawPx * 10^8`, `floor(wirePx * wireSz / 10^8) = lots * rawPx * 100`, and the spot analogue without the factor 100; products of two values below 2^64 do not wrap in 256 bits. | `perp_notional_consistent`, `spot_notional_consistent`, `mul_mod_word_of_lt_two_pow_64` | Lean theorem (model) |
| `wireNotionalDown(perpPxToWire(rawPx), lotsToWireSz(lots)) == perpNotional(lots, rawPx) * 100`, and the spot analogue. | `testFuzz_notional_consistentWithWire` | Tested |
| Boundary values of each conversion; the documentation examples of the tick and lot size page. | `test/unit/UnitsIdsBoundaries.t.sol`, `test/unit/CoreUnits.t.sol` | Tested |

Correspondence between `Units.lean` and the library: `check_wireNotionalDown_isQuotientOfProduct`
and `check_rawNotional_isProduct` compare the compiled functions with the expressions the model
uses. They restate the implementation and are not listed as properties. The hypotheses of the
notional theorems are the statements of `check_lotsToWireSz_exact`, `check_perpPxToWire_exact`
and `check_spotPxToWire_exact`. That the Lean definitions and the Solidity assertions are the
same formulas is established by reading.

## 5. Share arithmetic (`src/vault/ShareMath.sol`)

Notation: A total assets, S total shares, V = 10^6 virtual shares, a deposited assets, s shares.
`toShares(a, A, S) = floor(a * (S + V) / (A + 1))`, `toAssets(s, A, S) = floor(s * A / (S + V))`.
Supported range: each argument at most `MAX_AMOUNT` = 2^127 - 1.

### 5.1 Compiled functions

Test contracts `ShareMathLemmaSymTest`, `ShareMathRangeSymTest`, `ShareMathSym16Test`,
`ShareMathSym32Test`.

| Property | Check or test | Domain | Label |
|----------|---------------|--------|-------|
| `mulDivDown(x, y, d) * d <= p`, where p is `x * y` modulo 2^256. | `check_mulDivDown_quotientTimesDivisorAtMostProduct` | All 256-bit x, y; d != 0. | Checked (Halmos) |
| The conversions revert when and only when an argument exceeds `MAX_AMOUNT`. | `check_toShares_revertsExactlyOutsideRange`, `check_toAssets_revertsExactlyOutsideRange` | All 256-bit arguments. | Checked (Halmos) |
| V is 10^6 and `MAX_AMOUNT` is 2^127 - 1. | `check_virtualSharesConstant`, `check_maxAmountConstant` | Concrete. | Checked (Halmos) |
| Floor characterisation in 256-bit checked arithmetic: `s * (A + 1) <= a * (S + V) < (s + 1) * (A + 1)` and `out * (S + V) <= x * A < (out + 1) * (S + V)`. | `testFuzz_conversions_areFloors`, `testFuzz_toShares_roundsDown` | Fuzzed over the supported range. Halmos did not decide this statement within the timeout at 16-bit operands with cvc5-int, Bitwuzla or Yices; it is not claimed as checked. | Tested |
| Depositing and immediately redeeming the minted shares returns at most the deposit. A redemption pays at most `s * A / S` and at most A when `s <= S`. | `check_depositThenRedeem_neverProfits`, `check_redeem_neverExceedsProRata` | Assets below 2^16 and shares below 2^36; assets below 2^32 and shares below 2^52. | Checked (Halmos) |
| The same two statements, the inflation scenario, and no dilution on deposit and on redemption. | `test/fuzz/ShareMathFuzz.t.sol` (7 tests) | Fuzzed over the range of the vault (assets up to 2^112, shares up to 2^127 - 1). | Tested |

### 5.2 Model formulas

`lean/HyperCoreVerified/ShareMath.lean` defines `toShares` and `toAssets` over the natural
numbers by the two formulas above. The theorems hold for all natural numbers unless a range is
stated.

| Property | Theorem | Label |
|----------|---------|-------|
| Deposit rounding: `s * (A + 1) <= a * (S + V) < (s + 1) * (A + 1)`. | `toShares_mul_le`, `lt_toShares_succ_mul` | Lean theorem (model) |
| Redemption rounding: `out * (S + V) <= s * A < (out + 1) * (S + V)`. | `toAssets_mul_le`, `lt_toAssets_succ_mul` | Lean theorem (model) |
| A redemption is at most the pro-rata claim: `out * S <= s * A`; and `out <= A` when `s <= S`. | `toAssets_mul_shares_le`, `toAssets_le_totalAssets` | Lean theorem (model) |
| Depositing a and redeeming the minted shares at once returns at most a, from any prior totals. | `deposit_then_redeem_le` | Lean theorem (model) |
| Loss bound: with `out` the amount returned by that round trip, `(a - out - 2) * V < A + 1` (truncated subtraction), hence `a - out <= (A + 1) / V + 2`. | `deposit_loss_bound` | Lean theorem (model) |
| Sole holder: if one account holds the whole supply s0, the totals then change by any deposit of another account at the formula's price, and the holder redeems s0, the holder receives at most the total assets from before that deposit. Corollary for the scenario "deposit a0 into an empty vault, raise total assets by d, a second account deposits a, the first redeems its shares": the first account receives at most `a0 + d`. | `sole_holder_redeems_at_most_prior_assets`, `inflation_attack_never_profits` | Lean theorem (model) |
| A deposit does not lower the claim of h shares: `toAssets(h, A, S) <= toAssets(h, A + a, S + toShares(a, A, S))`. A redemption of `s <= S` does not lower it either. | `deposit_does_not_dilute`, `redeem_does_not_dilute` | Lean theorem (model) |
| In the supported range the 256-bit expressions "product modulo 2^256, then quotient" equal the model formulas. | `evmToShares_eq`, `evmToAssets_eq` | Lean theorem (model) |

Correspondence between the model and the library. `check_mulDivDown_isQuotientOfProduct`,
`check_toShares_isMulDivDown` and `check_toAssets_isMulDivDown` compare the compiled functions
with the expressions `evmMulDivDown`, `evmToShares` and `evmToAssets` of the model, and
`check_factorsAreBelow128Bits` and `check_evmQuotient_remainderBelowDivisor` are two statements
about 256-bit arithmetic that involve no library code. These five checks restate the
implementation or plain arithmetic; they pass, they are counted in the totals, and they are not
listed as properties. That the expressions in the Solidity assertions and in the Lean
definitions are the same is established by reading. The theorems apply to a sequence of calls
only while each conversion in it has arguments in the supported range; in the vault the caps on
total assets (2^112 - 1) and on the supply (2^127 - 1) are meant to ensure this (section 6).

## 6. Reference vault (`src/vault/ReferenceShareVault.sol`)

The vault is a reference example. Deposits and redemptions execute at the last reported value
in the transaction that requests them: a deposit before a report of a gain shares the gain, and
a redemption before a report of a loss avoids the loss (`test_depositBeforeGainReport_sharesTheGain`,
`test_redeemBeforeLossReport_avoidsTheLoss`). None of the properties below excludes this.

### 6.1 Single operations

Test contract `VaultSymTest`, on `VaultHarness` and `MockERC20`, solver Bitwuzla. Each check
puts the vault in an arbitrary accounting state (symbolic idle assets, external assets, share
supply, report time, share balances of three symbolic accounts, token balances and allowances,
block time) with `idleAssets <= asset.balanceOf(vault)`, executes one operation with a symbolic
caller and symbolic arguments, and asserts the post-state. The third account is any address
other than the caller and the receiver. Assumptions: the asset is `MockERC20` (no fees, hooks or
rebasing); the caller is not the vault or the token; the manager is a fixed address. Unless a
row says otherwise, executions in which the operation reverts are not constrained.

| Property | Check | Label |
|----------|-------|-------|
| Initial state is empty; `MAX_TOTAL_ASSETS` is 2^112 - 1 and `ShareMath.MAX_AMOUNT` is 2^127 - 1. | `check_initialState` | Checked (Halmos) |
| Deposit: the shares minted equal `previewDeposit(assets)` and `ShareMath.toShares(assets, idle + external, supply)`, and are not zero; the report is not stale; the receiver is not the vault; supply and the receiver's balance grow by the shares; the supply stays at most `MAX_AMOUNT`; idle assets grow by `assets`; that many tokens move from the caller to the vault; total assets stay within the cap; other balances, the external value and the report time are unchanged; `idleAssets <= balance` still holds. | `check_deposit_effects` | Checked (Halmos) |
| Redeem: the payment equals `previewRedeem(shares)` and `ShareMath.toAssets(shares, idle + external, supply)`, is not zero and is at most the idle assets; the report is not stale; the receiver is not the vault; the shares are burned from the caller, who held at least that many; that many tokens move to the receiver; `idleAssets <= balance` still holds. | `check_redeem_effects` | Checked (Halmos) |
| Staleness: with external assets non-zero and `block.timestamp - lastReportAt > maxReportAge`, deposit and redeem revert; a `StaleReport` error occurs only in that case. | `check_deposit_staleness`, `check_redeem_staleness` | Checked (Halmos) |
| A deposit to, a redemption to and a share transfer to the vault's own address revert. | `check_receiverIsVault_reverts` | Checked (Halmos) |
| `depositMin` and `redeemMin` return the previewed amount, which is at least the stated minimum. | `check_depositMin_respectsMinimum`, `check_redeemMin_respectsMinimum` | Checked (Halmos) |
| Share transfer moves shares only, at most the caller's balance, and not to the vault. | `check_transfer_effects` | Checked (Halmos) |
| Report: manager only; sets the external value and the report time; total assets stay within the cap; nothing else changes. | `check_report_effects` | Checked (Halmos) |
| Deploy and recall: manager only; total assets unchanged; tokens move between vault and manager by the amount, which is at most the idle (respectively external) assets. Deploy sets the report time to the block time when external assets were zero before the call and leaves it otherwise; recall leaves it. | `check_deploy_effects`, `check_recall_effects` | Checked (Halmos) |
| Tokens sent directly to the vault change no accounting variable and no preview. | `check_donation_doesNotMovePrice` | Checked (Halmos) |

### 6.2 Histories of the model

`lean/HyperCoreVerified/Vault.lean` defines a transition system: a state holds idle assets,
external assets, the share supply, the share balance of each account and the tokens held by the
vault; there is one kind of step per operation (deposit, redeem, redeem to the vault itself,
transfer, report, deploy, recall, and a donation of tokens by anyone). Deposit and redemption
amounts are arbitrary in the model, so its statements do not depend on the price. The model
allows more than the contract: redemption to the vault itself and a redemption that pays zero
are steps of the model and revert in the contract.

| Property, for each state reachable from the initial state of the model | Theorem | Label |
|----------|---------|-------|
| The share supply equals the sum of the share balances. | `inv_of_reachable` (`supply_eq_sum`), from `inv_init`, `inv_step` | Lean theorem (model) |
| Idle assets are at most the tokens held. | `inv_of_reachable` (`idle_le_held`) | Lean theorem (model) |
| Total assets are at most the cap; the supply is at most `MAX_AMOUNT`. | `inv_of_reachable` (`total_le_cap`, `supply_le_max`) | Lean theorem (model) |
| No account holds more shares than the supply. | `bal_le_supply_of_reachable` | Lean theorem (model) |
| For any state of the model, reachable or not: redeeming the whole supply by the formula pays at most the total assets. | `all_shares_claim_le_total` | Lean theorem (model) |

Correspondence between the model and the contract. The steps of the model were written from
the effects that the checks of 6.1 assert for the harness. That correspondence is established
by reading; no tool checks it. The model further assumes that the list of steps is complete
(the state-changing functions of the contract are `deposit`, `depositMin`, `redeem`,
`redeemMin`, `transfer`, `report`, `deploy`, `recall`), that tokens leave the vault only
through its own calls, and that the asset is a plain ERC-20.

### 6.3 Tests

| Property | Test | Label |
|----------|------|-------|
| Re-entry from a token hook into a state-changing function is rejected. | `test/unit/VaultReentrancy.t.sol` (4 tests) | Tested |
| Over random sequences of operations by one handler: idle assets are backed by tokens, surplus equals donations, supply equals the sum of balances, total assets equal net flows plus reported profit and loss, the whole supply claims at most total assets, total assets within the cap. | `test/fuzz/VaultInvariant.t.sol` (6 invariants) | Tested |
| With four actors and no loss report: the share price does not fall; a deposit followed by a redemption of the minted shares does not return more than the deposit. | `test/fuzz/VaultPriceInvariant.t.sol` (2 invariants) | Tested |
| With several actors, without and with reported profit and loss: no value is created, total assets satisfy the flow identity, the sum of the claims is at most total assets, supply is the sum of balances; without profit and loss no actor and no group gains more than rounding dust; each actor with a non-zero claim can exit. | `test/fuzz/VaultMultiActor.t.sol` (7 invariants, run in two configurations) | Tested |
| Splitting a deposit or a redemption into parts does not beat doing it at once; two parties do not gain jointly. | `testFuzz_splitNeverBeatsWhole`, `testFuzz_splitDepositNeverBeatsWhole`, `testFuzz_twoPartyNoGain` | Tested |
| A redemption that would pay zero, the vault as receiver, amounts above the cap, a report age of zero or above 30 days and a token that credits less than the amount revert with their typed errors; the minimum-amount functions revert below the minimum; a stale report blocks deposits and redemptions; deploy restarts the report clock only from zero external assets. | `test/unit/VaultDesign.t.sol` (14 tests) | Tested |
| Token call results: no return data and the word 1 are accepted; a failed call (with and without return data), another word and return data shorter than a word are rejected, for transfers in and out. | `test/unit/VaultAssetCalls.t.sol` (8 tests) | Tested |
| Zero supply with value, zero assets with supply, first deposit, limits of idle assets, an asset address without code. | `test/unit/ReferenceShareVault.t.sol` (18 tests) | Tested |

Not covered by any check or test: the truth of the manager's report and the return of deployed
assets; rebasing tokens; tokens that change balances outside transfers; who bears a gain or a
loss reported between a deposit and a redemption (see the head of this section); liveness
(redemptions are refused while idle assets are insufficient or the report is stale).

## 7. Chain evidence

| Statement | Where | Result | Label |
|-----------|-------|--------|-------|
| Sampled `RawAction` payloads with a documented action id are accepted by the library decoder and encode again to the same bytes. | `test_replay_mainnetLogs` (114 payloads, ids 1, 3, 4, 6, 7, 9, 10, 11, 12, 13, 15, 16), `test_replay_testnetLogs` (87 payloads, ids 1, 3, 6, 7, 9, 11, 12, 13, 15, 16, 17); the tests assert these counts | 201 of 201 in the fixtures. 9 further mainnet payloads carry action id 14, which is not documented and not decoded. No payload of another form is in the fixtures. | Tested |
| A HyperCore record matching the decoded fields exists within 120 s after the log. | `tools/pair_effects.py`, results in `test/fixtures/corewriter-effects-*.json` (needs the network; not part of `forge test`) | Found for ids 1, 3, 4, 6, 7, 13 (55 of 58 payloads examined) and for 3 of 12 payloads of id 11. Not attempted for ids 9, 10, 12, 15, 16, 17. Ids 2, 5, 8 are not in the sample. | Observed |
| The payload of the `RawAction` log of each transaction of the three testnet sessions equals the encoder output for the parameters recorded for that step. | `test/unit/TestnetRunFixture.t.sol` (34 payloads, 2026-12-15, 16 action ids), `test/unit/TestnetBuilderDexFixture.t.sol` (32 payloads, 2026-12-15), `test/unit/TestnetContractFixture.t.sol` (29 payloads, 2026-12-16, sent by a contract). Addresses, client order ids, one order id and one name are replaced by placeholders in bytes and parameters alike, so the tests compare the substituted payloads. | 95 of 95 | Tested |
| An action sent with this library changed HyperCore testnet state as the action describes. | Read-backs before and after each step: `docs/TESTNET_RUN.md`, `docs/BUILDER_DEX.md`, `docs/CONTRACT_SENDER.md`, records in `docs/testnet-run/` | Ids 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16, 17, for a few parameter sets each. No effect for id 8 (the sender is not a token deployer). For ids 15 and 17 some amounts had no effect. | Observed |
| Builder dexes: transfers between spot, the default dex and builder dexes; orders on cross-eligible, `noCross` and `strictIsolated` markets; unified account mode; refusals for margin, oracle distance and open-interest cap. | `docs/BUILDER_DEX.md`, records `b01` to `b32` | Four markets on three testnet dexes, one day, externally owned sender. | Observed |
| The same with a deployed contract as sender, and: reads by the contract in the same and in a later transaction; a dex with non-USDC collateral (margin transfer, resting order, cancel); account mode set by the contract. | `docs/CONTRACT_SENDER.md`, records `c01` to `c37` | One contract, one day. | Observed |
| The decoder of `0x811` accepts three responses returned by the chain. | `test/unit/BorrowLendUserStateObserved.t.sol` | 3 of 3 | Tested |

The log sample covers about 30,500 mainnet blocks and 20,000 testnet blocks of 2026-12-14
(UTC), at most 12 payloads per id and network. The pairing relies on the public info API and a
time window; "no record found" does not mean rejected. Testnet acceptance is evidence about
mainnet, not proof.

## Mutation checks

`python proofs/mutation_check.py` introduces one defect at a time into `src/`, runs the named
Halmos check or Foundry tests, and restores the file. Results: `mutation-report.txt`.

103 runs: 100 killed, 2 inconclusive (solver timeout), 1 survived. 99 distinct defects, 99 killed by at least one run, 0 not killed by any run.

- The two inconclusive runs are timeouts of cvc5 in integer mode (60 s per assertion in the
  mutation runs) on "quotient rounds up" and "deposit without the virtual asset in the divisor".
  The same check with Yices kills each of the two defects.
- The surviving run is intended. A `floorWirePx` that returns its input passes the three checks
  that state rounding down, fixed points and absence of reverts, because none of them states
  that the result is valid. `check_floorWirePx_matchesFormulaPerMagnitude` kills it.
- 24 of the runs use Foundry tests instead of a Halmos check.

## Not covered

| Item | State |
|------|-------|
| Acceptance by HyperCore of an action encoded by this library | Observed on testnet for the ids and values of section 7. Nothing was sent on mainnet. |
| Bytecode other than the test contracts at the recorded compiler settings | Not checked. The pragma of the library is pinned to 0.8.28; a project that compiles it with other optimizer or pipeline settings obtains different bytecode. |
| The correspondence between each Solidity assertion and the Lean definition it is meant to match, and between the Lean vault model and the contract | By reading. |
| The floor characterisation of `toShares` and `toAssets` on the compiled functions; validity of the result of `ceilWirePx` | Tested, and Lean theorems for the model formulas (floor); not decided by Halmos within the timeout. |
| Add-API-wallet names longer than 128 bytes; fixed-size responses longer than 256 bytes; strings and arrays in variable-size responses beyond the stated bounds; variable-size responses that are not valid ABI encodings | Fuzzed or unit tested. |
| Re-entrancy protection of the vault; token call results; non-standard tokens | Tested with the mocks named in 6.3. The symbolic checks use a plain token. |
| Action id 14 | Present on mainnet (9 logs, one sender), absent from the documented table, not implemented. |
| That each response of `0x811` has the layout decoded | Three observed responses are decoded in a unit test. |
| Liquidation, portfolio margin, dex abstraction, sub-accounts, a fill on a dex with non-USDC collateral | Not exercised (`docs/CONTRACT_SENDER.md`, "Scope"). |
| The compiler, the solvers, Halmos' model of the EVM, the Lean kernel and mathlib | Trusted. |
| Continuous integration | `.github/workflows/ci.yml` defines the jobs. No CI result is recorded in this repository for this version. |

## Totals

| Test contract | Subject | Solver | Passed | Not passed |
|---|---|---|---|---|
| `CodecSymTest` | action codec | cvc5-int | 56 | 0 |
| `ReadSymTest` | fixed-size read decoders | bitwuzla | 66 | 0 |
| `ReadDynamicSymTest` | variable-size readers | cvc5-int | 7 | 0 |
| `AssetIdsSymTest` | asset ids | cvc5-int | 12 | 0 |
| `UnitsSymTest` | unit conversions | cvc5-int | 35 | 0 |
| `ShareMathLemmaSymTest` | share arithmetic, correspondence and 256-bit arithmetic | cvc5-int | 6 | 0 |
| `ShareMathRangeSymTest` | share arithmetic, range | cvc5-int | 3 | 0 |
| `ShareMathSym16Test` | share arithmetic, 16-bit assets | cvc5-int | 3 | 0 |
| `ShareMathSym32Test` | share arithmetic, 32-bit assets | cvc5-int | 3 | 0 |
| `VaultSymTest` | vault harness, single operations | bitwuzla | 13 | 0 |
| Total | | | 204 | 0 |

"Not passed" counts counterexamples, timeouts and errors. The totals include the seven
correspondence and arithmetic checks that are not listed as properties (sections 4 and 5).

Lean: 30 public theorems in four files; the names declared and the names audited with
`#print axioms` are the same set; axioms used are a subset of `propext`, `Classical.choice`,
`Quot.sound` (`lean-report.txt`).

`forge test`: 214 tests passed, 0 failed, in 27 suites (fuzz tests with 1000 runs; 22 invariants in four suites, 64
runs of 64 calls). `.gas-snapshot` records the gas of the 163 tests that are not
fuzz or invariant tests.
