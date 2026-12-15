# hypercore-verified

A small Solidity library for HyperEVM contracts that interact with HyperCore, in which the
important properties are machine-checked and not only fuzzed: by symbolic execution of the
compiled bytecode ([Halmos](https://github.com/a16z/halmos)) and, for the arithmetic that SMT
solvers do not decide, by proofs in [Lean 4](https://lean-lang.org) with mathlib.

> **Status.** This code has **not been audited**. It was written against the public Hyperliquid
> documentation as read on 2026-12-15. It has never been used on mainnet. On testnet, each of the
> 16 actions was sent once or more on 2026-12-15: a HyperCore effect was observed for 15 action
> ids and none for id 8 ([`docs/TESTNET_RUN.md`](docs/TESTNET_RUN.md)). Testnet
> acceptance is evidence about mainnet, not proof. "Proven" in this repository always means that a named Halmos check or a named Lean
> theorem was run and passed on the date and with the tools recorded in
> [`proofs/PROPERTIES.md`](proofs/PROPERTIES.md). Where a proof is a chain of the two tools, the
> joint between them is stated. What is **not** proven is listed in the same file and in
> [Limitations](#limitations).

## What is in the library

| File | Purpose |
|------|---------|
| `src/CoreActionCodec.sol` | Typed encoder and strict decoder for each of the 16 documented CoreWriter actions (ids 1 to 13 and 15 to 17), in the documented byte layout. |
| `src/CoreActionSender.sol` | One function per action that encodes it and calls the CoreWriter system contract. |
| `src/CoreRead.sol` | Wrappers for the 21 documented read precompiles (`0x800` to `0x814`) with the documented structs, and explicit handling of a failed or malformed response. |
| `src/CoreUnits.sol` | Conversions between lots, raw precompile prices, wire-format prices and sizes (10^8 scaling), the price tick rule, and EVM wei to HyperCore wei. |
| `src/CoreAssetIds.sol` | Asset id arithmetic (spot, builder-deployed perps, outcomes) and token system addresses. |
| `src/vault/ShareMath.sol`, `src/vault/ReferenceShareVault.sol` | A minimal reference share vault (ERC-4626-style accounting over a manager-reported external value) used to demonstrate machine-checked accounting. It is a reference, not a product. |
| `src/examples/ExampleCoreTrader.sol` | A short example that uses the libraries together. It is compiled and tested with the rest of the repository. |

The library has no runtime dependencies. `forge-std` and `halmos-cheatcodes` are used by the tests
only.

## Install

```sh
forge install PhatDot1/hypercore-verified
```

Then add a remapping to `remappings.txt`:

```
hypercore-verified/=lib/hypercore-verified/src/
```

Solidity `^0.8.20`. The repository itself is built with solc 0.8.28, EVM version `cancun`.

## Usage

The snippets below are taken from `src/examples/ExampleCoreTrader.sol`, which is compiled by
`forge build` and exercised by `test/unit/ExampleCoreTrader.t.sol` against mocked precompiles.

Placing an order at the oracle price:

```solidity
import {CoreActionCodec} from "hypercore-verified/CoreActionCodec.sol";
import {CoreActionSender} from "hypercore-verified/CoreActionSender.sol";
import {CoreRead} from "hypercore-verified/CoreRead.sol";
import {CoreUnits} from "hypercore-verified/CoreUnits.sol";

// CoreWriter actions from an account that does not exist on HyperCore are dropped.
if (!CoreRead.coreUserExists(address(this))) revert AccountNotOnCore();

uint8 szDecimals = CoreRead.perpAssetInfo(perp).szDecimals;

// Raw precompile price (scaled by 10^(6 - szDecimals)) -> wire format (scaled by 10^8).
uint64 oracleWire = CoreUnits.perpPxToWire(CoreRead.oraclePx(perp), szDecimals);
uint256 withSlippage = (uint256(oracleWire) * (10_000 + slippageBps)) / 10_000;
if (withSlippage > type(uint64).max) revert PriceUnavailable();

// Round down to a price HyperCore accepts (5 significant figures, decimal limit).
limitPx = CoreUnits.floorWirePx(uint64(withSlippage), szDecimals, false);
if (limitPx == 0) revert PriceUnavailable();

CoreActionSender.limitOrder({
    asset: perp,
    isBuy: true,
    limitPx: limitPx,
    sz: CoreUnits.lotsToWireSz(lots, szDecimals),
    reduceOnly: false,
    tif: CoreActionCodec.Tif.Ioc,
    cloid: CoreActionCodec.NO_CLOID
});
```

Reading without reverting, with a gas limit:

```solidity
(bool success, bytes memory response) = CoreRead.rawRead(CoreRead.ORACLE_PX, abi.encode(perp), 20_000);
return CoreRead.decodeUint64(success, response);
```

Things a caller must know (all from the documentation, see [`docs/SOURCES.md`](docs/SOURCES.md)):

- An action sent through CoreWriter is only **submitted**. HyperCore processes it after the EVM
  block and may reject it. Nothing in the EVM transaction shows whether it succeeded.
- The HyperCore account that acts is the **contract that calls CoreWriter**. The sender functions
  are `internal`, so that account is the contract that uses the library.
- Order prices and sizes in a limit order are wire values (human value times 10^8). Prices
  returned by the read precompiles use a different scaling. `CoreUnits` converts between them;
  passing a raw precompile price to `limitOrder` is wrong by a power of ten.
- A read precompile called with an invalid argument fails **and consumes the gas forwarded to
  it**. `CoreRead.tryX` avoids the revert, not the gas loss. Use `rawRead` with a gas limit when
  the caller must continue after a failure.
- Read precompiles return HyperCore state as of the start of the EVM block.

## What is verified

The full table, with the tool, solver, bounds and outcome of each property, is
[`proofs/PROPERTIES.md`](proofs/PROPERTIES.md). The raw result lines are in
[`proofs/halmos-report.txt`](proofs/halmos-report.txt) and
[`proofs/lean-report.txt`](proofs/lean-report.txt). Summary of the recorded run:

| Area | Proven | Not proven |
|------|--------|------------|
| Action codec | Halmos: byte layout, round trip and canonical decoding of all 16 actions; code values. Dynamic string of action 9 for every name length from 0 to 128 bytes. | Longer names (fuzzed). Acceptance by HyperCore: not a proof matter; observed on testnet for 15 of the 16 ids, for the values tried (see `docs/TESTNET_RUN.md`), never tested on mainnet. |
| Read decoders | Halmos: never revert; accept exactly well-formed responses; field-by-field decoding, for every response length from 0 to 256 bytes; address constants. Variable-size readers: revert on a failed call and on every response shorter than 64 bytes; return the encoded value for well-formed responses with bounded string and array lengths. | Longer responses (fuzzed). Variable-size responses that are not valid ABI encodings (left to `abi.decode`). Whether real responses always have the layout that was checked: for `0x811` three real responses were decoded (unit test), no more. |
| Asset ids | Halmos: formulas, ranges, injectivity, system address round trip. | |
| Unit conversions | Halmos: sizes, perp and spot prices, EVM and Core wei: exactness, no truncation or overflow, revert exactly when unrepresentable, rounding direction and error below one unit. Halmos + Lean: `isValidWirePx` equals the documented tick rule in its existential form; the result of `floorWirePx` is zero or a valid price; `floorWirePx` is idempotent; raw and wire notionals agree exactly. | Whether HyperCore uses the library's formula for negative `evmExtraWeiDecimals`. |
| Share arithmetic | Halmos + Lean, over the full supported range: rounding favours the vault on deposit and on redemption with an error below one unit; redemption at most pro-rata; deposit then redeem never profits; inflation loss bound; first-depositor attack never profits; no dilution on deposit or on redemption. Halmos: reverts exactly outside the range. | |
| Reference vault | Halmos: exact effect of deposit, redeem, transfer, report, deploy and recall on every accounting variable from an arbitrary solvent state; solvency preserved; donations do not move the price (plain ERC-20 mock). Lean, for a model of those steps: supply equals the sum of balances, solvency, caps, in every reachable state. | Re-entrancy (unit tested with a hooked token). The link between the Lean model and the contract is by reading, not by a tool. |

Recorded run, 2026-12-15:

- Halmos 0.3.3: **190 checks passed, 0 counterexamples, 0 timeouts** in the recorded run (`proofs/run.sh`,
  one invocation per test contract; runs that are not part of the record, including two with
  solver timeouts under a different solver, are described at the end of `proofs/PROPERTIES.md`).
- Lean 4.36.0 with mathlib v4.36.0: **30 theorems, no `sorry`, axioms limited to `propext`,
  `Classical.choice`, `Quot.sound`** (`lean/scripts/check.sh`, local build mode; `lake build` was
  not run, see below).
- Mutation checks, rerun in full on 2026-12-15: 42 distinct defects, every one detected by at least one check (45 runs: 42 killed; 2 solver timeouts of `cvc5-int`, on defects that the same checks kill with Yices; 1 survivor kept on purpose, the defect that the three direct `floorWirePx` checks miss and the bridge check kills). The summary at the end of `proofs/mutation-report.txt` counts both runs and distinct defects. See `docs/REVIEW.md`.
- `forge test`: 127 tests passed, 0 failed, including the replay of 201 real CoreWriter payloads
  and the comparison of the 34 payloads of the testnet run with the encoder output (see "Evidence
  from real chain data").

How the two tools combine, for the properties marked "Halmos + Lean":

1. A Halmos **bridge check** proves on the compiled bytecode that a library function returns a
   stated formula in EVM word arithmetic, for every input in the supported range. Bridge checks:
   `check_mulDivDown_isQuotientOfProduct`, `check_toShares_isMulDivDown`,
   `check_toAssets_isMulDivDown`, `check_virtualSharesConstant`, `check_maxAmountConstant`
   (share arithmetic); `check_isValidWirePx_matchesRulePerMagnitude`,
   `check_isValidWirePx_rejectsZero`, `check_floorWirePx_matchesFormulaPerMagnitude`,
   `check_floorWirePx_zero` (tick rule); `check_wireNotionalDown_isQuotientOfProduct`,
   `check_rawNotional_isProduct`, `check_lotsToWireSz_exact`, `check_perpPxToWire_exact`,
   `check_spotPxToWire_exact` (notional).
2. A Lean theorem proves that the EVM-word formula equals the exact formula over the natural
   numbers in the supported range (nothing wraps), and that the exact formula has the property.
3. The joint: the formula in the Solidity assertion and the Lean definition are the same formula.
   **This is established by reading the two texts; no tool checks it.** Mutation checks confirm
   that each bridge check fails when the library function is changed.

Three kinds of evidence are kept apart throughout:

- **Halmos, passed**: symbolic execution of the compiled bytecode over all inputs in the stated
  domain, every assertion query answered "no counterexample" by the solver.
- **Lean, checked**: the theorem is accepted by the Lean kernel; `lean/scripts/check.sh` rejects
  `sorry`, `admit`, `native_decide` and new axioms.
- **Fuzzed / unit tested only**: Foundry tests (`forge test`), including invariant tests of the
  vault.

Every headline property also has a mutation check: a deliberate defect is introduced in the
library and the corresponding Halmos check must then fail. Results are in
[`proofs/mutation-report.txt`](proofs/mutation-report.txt) and the method is described in
[`docs/REVIEW.md`](docs/REVIEW.md).

## Evidence from real chain data

There are two kinds: payloads that other accounts sent (this section, read-only, mainnet and
testnet), and a run of this library on testnet ("Testnet run" below). Nothing was sent on
mainnet.

The codec was tested against payloads that other accounts really sent.

The CoreWriter contract emits a `RawAction(address,bytes)` log for every action sent through it.
`tools/fetch_corewriter_logs.py` sampled these logs over read-only RPC (`eth_getLogs`), and
`test/unit/CoreWriterLogReplay.t.sol` decodes each sampled payload with the library decoder,
encodes the result again with the library encoder, and requires the bytes to be equal. The sample
is stored in `test/fixtures/` with block numbers and transaction hashes, so the test runs offline
as part of `forge test`.

Sample of 2026-12-15: mainnet blocks 53,881,637 to 53,912,136 (5,348 CoreWriter logs seen; 123
payloads from 46 senders in the fixture, at most 12 per action id); testnet blocks 72,245,857 to
72,265,856 (584 logs seen; 87 payloads from 21 senders in the fixture). The fixture is a subset
of the logs seen, not all of them.

| Action id | Logs seen (mainnet / testnet) | Payloads replayed, all byte-identical (mainnet / testnet) | HyperCore effect paired with a log |
|-----------|-------------------------------|------------------------------------------------------------|-------------------------------------|
| 1 limit order | 1048 / 99 | 11 / 12 | Yes: 6 of 6 and 6 of 6 checked (matching order in the sender's order history) |
| 2 vault transfer | 0 / 0 | 0 / 0 | **Never seen in the sample** |
| 3 token delegate | 3 / 328 | 3 / 12 | Yes: 3 of 3 and 6 of 6 (staking history entry) |
| 4 staking deposit | 2 / 0 | 2 / 0 | Yes: 2 of 2 (staking history entry) |
| 5 staking withdraw | 0 / 0 | 0 / 0 | **Never seen in the sample** |
| 6 spot send | 1173 / 37 | 11 / 12 | Yes: 6 of 6 and 5 of 6 (ledger entry with the same destination, token and amount) |
| 7 USD class transfer | 98 / 5 | 11 / 5 | Yes: 6 of 6 and 4 of 5 (ledger entry with the same amount and direction) |
| 8 finalize EVM contract | 0 / 0 | 0 / 0 | **Never seen in the sample** |
| 9 add API wallet | 36 / 4 | 12 / 4 | Not checked: emitted only |
| 10 cancel by oid | 4 / 0 | 4 / 0 | Not checked: emitted only |
| 11 cancel by cloid | 31 / 11 | 12 / 11 | Partly: 1 of 6 and 2 of 6 (an order with that client id shown as canceled at that time); no record found for the others |
| 12 approve builder fee | 14 / 10 | 12 / 10 | Not checked: emitted only |
| 13 send asset | 2456 / 81 | 12 / 12 | Yes: 6 of 6 and 5 of 6 (ledger entry with the same destination, token and amount) |
| 15 borrow-lend | 426 / 3 | 12 / 3 | Not checked: emitted only |
| 16 set abstraction | 48 / 4 | 12 / 4 | Not checked: emitted only |
| 17 outcome operation | 0 / 2 | 0 / 2 | Not checked: emitted only |

All 114 mainnet and 87 testnet payloads with a documented action id round-tripped. How to read
the last column:

- **A log alone is not acceptance.** It shows that an account sent those bytes to CoreWriter, not
  that HyperCore acted on them.
- "Yes" means that `tools/pair_effects.py` found, through the public info API, a HyperCore record
  of the same sender that matches the decoded fields (amount, destination, token, direction,
  price, size or client order id) and is dated within 120 seconds after the EVM block of the log.
  Up to six payloads per id and network were checked; the results with the matching record are
  in `test/fixtures/corewriter-effects-*.json`. This is evidence that **the byte layout this
  library decodes is the layout HyperCore acted on** for ids 1, 3, 4, 6, 7 and 13, and for 11 in
  the cases found. It is not a submission by this library.
- "No record found" is not evidence of rejection: the record may be outside what the API returns.
- For ids 9, 10, 12, 15, 16 and 17 the sampled logs give only "emitted by a real sender, decodes
  and re-encodes exactly". For ids 2, 5 and 8 the sample has nothing. The testnet run below adds
  to this.

**Action id 14.** Nine mainnet logs in the sample, all from one sender, carry action id 14, which
is not in the documented table. Each has three 32-byte words after the header. The library does
not implement it and the test counts these payloads separately. Their meaning is not known from
the sources used here.

### Why a local fork does not settle this

A forked EVM has no HyperCore behind it. This was checked and not assumed: an `anvil` (1.8.1) fork
of HyperEVM mainnet returned **empty data** for calls to the read precompiles `0x807`, `0x809`,
`0x80a` and `0x810`, while the live RPC returned real values for the same calls at the same time;
the CoreWriter bytecode at `0x3333...3333` is present on the fork, so a forked call to it emits
the log and nothing else happens (`docs/fork-probe-2026-12-15.txt`). A fork can therefore test the
EVM side only: that the call reaches CoreWriter with the intended bytes. It cannot show what
HyperCore does with them.

### Testnet run (2026-12-15)

`script/TestnetSubmit.s.sol` sends one action per transaction from one testnet account (chain id
998) and `tools/testnet_readback.py` reads the HyperCore state before and after. The key is taken
from the environment variable `HV_TESTNET_PRIVATE_KEY` only. On 2026-12-15 it was run action by
action; the full record is [`docs/TESTNET_RUN.md`](docs/TESTNET_RUN.md) and
`docs/testnet-run/`. What was observed:

| Action id | Result on HyperCore testnet |
|-----------|-----------------------------|
| 1 limit order | Effect observed: resting `Gtc` and `Alo` buys with the encoded price, size and client order id; an `Ioc` buy that filled; a reduce-only `Ioc` sell that closed the position. |
| 2 vault transfer | Effect observed (deposit only): ledger entry and vault equity of 5.0 USDC. |
| 3 token delegate | Effect observed: delegation, and later undelegation, of 0.01 HYPE. |
| 4 staking deposit | Effect observed: 0.02 HYPE moved from spot to staking. |
| 5 staking withdraw | Effect observed, twice: withdrawal initiated and later finalized. |
| 6 spot send | Effect observed: ledger entry of 2.0 USDC to the recipient. |
| 7 USD class transfer | Effect observed in both directions. |
| 8 finalize EVM contract | **No observable effect** (sent from an account that is not a token deployer; expected). |
| 9 add API wallet | No observable effect with an address that already had a HyperCore balance; effect observed with an unused address (wallet listed). |
| 10 cancel by oid | Effect observed: the order was cancelled. |
| 11 cancel by cloid | Effect observed: the order was cancelled. |
| 12 approve builder fee | Effect observed: maximum builder fee changed from 0 to 1. |
| 13 send asset | Effect observed: 1.0 USDC from the perp dex to spot. |
| 15 borrow-lend | Effect observed: supply of 2.0 USDC, a further 1.0, and withdrawal of the maximum. **No observable effect** for a supply of 1.0 USDC into an empty position, in two account modes; this fits a lower bound on the resulting balance that the sources do not state. |
| 16 set abstraction | Effect observed: mode changed to `disabled` and back to `unifiedAccount`. |
| 17 outcome operation | Effect observed: split of one share (`wei` 100000) and merge of the maximum. **No observable effect** for `wei` 100000000 (1000 shares in that unit, more than the balance) and for `wei` 100 (not a whole share). One attempt failed before sending. |

All 34 transactions carry a `RawAction` log whose payload equals the encoder output for the
recorded parameters (`test/unit/TestnetRunFixture.t.sol`, offline, part of `forge test`).

The account, the transaction hashes and the block positions of this run are withheld. The
payload bytes in the fixture are as emitted except for these substitutions, made consistently
in the parameters and in the bytes: the sending account, the spot-send recipient, the API
wallet and the builder address are replaced by the placeholders `0x1000...0001` to
`0x1000...0004`, the five client order ids by 1 to 5, the order id of the cancel-by-oid
payload by 1, and the API wallet name by a neutral name of the same length. The test therefore checks the substituted payloads; the transactions cannot be
looked up from this repository. Anyone can repeat the run with an account of their own using
`script/TestnetSubmit.s.sol` (`docs/TESTNET.md`).

The run also produced the first successful responses of precompile `0x811` seen for this
library: it answers once the user has borrow-lend state for the token, and the decoder accepts
the observed responses (`test/unit/BorrowLendUserStateObserved.t.sol`).

Limits of this evidence: a few parameter sets per action, on testnet, on one day. The amount
rules found for actions 15 and 17 are what the observations fit, not documented rules. "No
observable effect" does not distinguish a rejection from an effect that the reads do not show;
the reads used here expose no rejection reason. **Testnet acceptance is evidence about mainnet,
not proof.**

## Reproducing

```sh
git clone --recurse-submodules <this repository>
forge build
forge test
```

Recorded result of `forge test` on the machine used for the report (timings removed; the suite
compiles with state-mutability lint warnings in test files only):

```
Ran 4 tests for test/unit/ExampleCoreTrader.t.sol:ExampleCoreTraderTest
Suite result: ok. 4 passed; 0 failed; 0 skipped
Ran 18 tests for test/unit/ReferenceShareVault.t.sol:ReferenceShareVaultTest
Suite result: ok. 18 passed; 0 failed; 0 skipped
Ran 4 tests for test/unit/VaultReentrancy.t.sol:VaultReentrancyTest
Suite result: ok. 4 passed; 0 failed; 0 skipped
Ran 4 tests for test/unit/CoreActionSender.t.sol:CoreActionSenderTest
Suite result: ok. 4 passed; 0 failed; 0 skipped
Ran 28 tests for test/unit/CoreRead.t.sol:CoreReadTest
Suite result: ok. 28 passed; 0 failed; 0 skipped
Ran 6 tests for test/unit/CoreAssetIds.t.sol:CoreAssetIdsTest
Suite result: ok. 6 passed; 0 failed; 0 skipped
Ran 28 tests for test/unit/CoreActionCodec.t.sol:CoreActionCodecTest
Suite result: ok. 28 passed; 0 failed; 0 skipped
Ran 6 tests for test/fuzz/ShareMathFuzz.t.sol:ShareMathFuzzTest
Suite result: ok. 6 passed; 0 failed; 0 skipped
Ran 22 tests for test/unit/CoreUnits.t.sol:CoreUnitsTest
Suite result: ok. 22 passed; 0 failed; 0 skipped
Ran 1 test for test/fuzz/VaultInvariant.t.sol:VaultInvariantTest
Suite result: ok. 1 passed; 0 failed; 0 skipped
Ran 2 tests for test/unit/CoreWriterLogReplay.t.sol:CoreWriterLogReplayTest
Suite result: ok. 2 passed; 0 failed; 0 skipped
Ran 1 test for test/unit/TestnetRunFixture.t.sol:TestnetRunFixtureTest
Suite result: ok. 1 passed; 0 failed; 0 skipped
Ran 3 tests for test/unit/BorrowLendUserStateObserved.t.sol:BorrowLendUserStateObservedTest
Suite result: ok. 3 passed; 0 failed; 0 skipped
Ran 13 test suites: 127 tests passed, 0 failed, 0 skipped (127 total tests)
```

Halmos 0.3.3:

```sh
uv tool install halmos==0.3.3      # or: pip install halmos==0.3.3
bash proofs/run.sh                 # every check is expected to pass
python proofs/mutation_check.py    # mutation checks (modifies and restores files under src/)
```

`proofs/run.sh` uses the `cvc5-int` solver configuration of Halmos for the arithmetic checks and
Bitwuzla for the vault contract and the read decoders (Halmos downloads both binaries on first use when
`HALMOS_ALLOW_DOWNLOAD=1`, which the script sets). The solver for each test contract is stated in
the script and in the report.

On Windows without a C compiler, `halmos` fails to install because its dependency `safe-pysha3`
has no binary wheel. `tools/windows-sha3-shim` is a pure-Python stand-in that was used for the
recorded run:

```sh
echo "safe-pysha3 @ file:///ABSOLUTE/PATH/TO/tools/windows-sha3-shim" > overrides.txt
uv tool install halmos==0.3.3 --overrides overrides.txt
```

Lean (toolchain and mathlib tag are pinned in `lean/lean-toolchain` and `lean/lakefile.toml`):

```sh
bash lean/scripts/check.sh         # lake build (fetches mathlib v4.36.0), then the checks
```

The script builds the four Lean files, fails if `sorry`, `admit`, `native_decide` or an `axiom`
declaration occurs in them, and prints `#print axioms` for every public theorem, failing if any
depends on an axiom other than `propext`, `Classical.choice` and `Quot.sound`. **The recorded
result was not produced by `lake build`.** It was produced in the script's local mode,
`HV_MATHLIB_FROM=<project> bash lean/scripts/check.sh`, which compiles each file with `lean`
directly against an existing mathlib build of the same tag in another project on the same
machine, because the machine lacked the disk space to build mathlib a second time. The `lake`
route has not been exercised.

The continuous-integration workflow in `.github/workflows/ci.yml` runs `forge fmt --check`,
`forge build`, `forge test`, `proofs/run.sh` and `lean/scripts/check.sh`. No result of it is recorded here: **it has not been
confirmed to pass**. The recorded results come from a local Windows machine.

## Items that could not be confirmed

Marked `@custom:unverified` in the source:

| Item | Why |
|------|-----|
| `CoreUnits.evmToCoreWei` for negative `evmExtraWeiDecimals` | The documentation defines the field and its range and gives one worked example with a positive value. The multiplication for negative values follows from the definition; there is no worked example. |
| `CoreUnits.coreToEvmWei` for negative `evmExtraWeiDecimals` | The documentation does not state what HyperCore does with an amount that is not a whole number of EVM units. The function rounds down and reports the remainder. |

Confirmed from the documentation but not observed in operation:

- No action was ever submitted to HyperCore **mainnet** with this library. On testnet, an effect
  was observed for ids 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16 and 17, and none for id 8
  (`docs/TESTNET_RUN.md`). Apart from that, "confirmed" for an action means its encoding
  matches the documented table and, for 13 of the 16 ids, payloads that other accounts sent on
  chain; for 7 ids a matching HyperCore effect of such a payload was found (see "Evidence from
  real chain data"). Ids 2, 5 and 8 were not seen in the sampled logs. For id 8 there is
  therefore no evidence of acceptance of any kind.
- All 21 precompile addresses answered a read-only call on mainnet. `0x811`
  (`borrowLendUserState`) answered the first probes with an error: 30 argument encodings on
  mainnet and 13 on testnet, for users without borrow-lend state. It answers with the four
  words of the reference file for a user that has such state: seen on testnet for the account
  of the testnet run after its first supply, and on mainnet for a lender found in the sampled
  logs (`docs/precompile-probe-0x811-success-2026-12-15.txt`).
- Testnet was probed read-only on 2026-12-15: CoreWriter bytecode is present and `0x800` to
  `0x814` respond, except `0x802` and `0x811` for the first probed arguments (both answered
  later for the account of the testnet run). Details are in
  `docs/SOURCES.md`.

The library deliberately encodes no scale for USD-denominated fields (`usd`, `ntl`,
`withdrawable`, `accountValue`, and so on) or for `Position.szi`, `SpotBalance.total` and
`Bbo.bid`/`ask`: the sources give their types and not their units.

## Limitations

- **Not audited.** No independent party has reviewed this code.
- **The interface can change.** HyperCore has added actions and precompiles over time. The library
  reflects the documentation on 2026-12-15. Action 14 does not exist in the documented table and
  is not implemented.
- **What the proofs are about.** Halmos results concern the compiled EVM bytecode under Halmos'
  model of the EVM, with the solver, timeout and bounds stated per property. Lean results concern
  formulas over the natural numbers and a transition-system model of the vault. The Halmos bridge
  checks connect code to formula; the identity of the formula on both sides, and the
  correspondence between the vault model and the contract, are established by reading. Nothing
  covers HyperCore's behaviour, the compiler, or gas.
- **Not everything is proven.** Acceptance by HyperCore is observed, not proven, and on testnet
  only: an effect for 15 of the 16 action ids, for the values tried, and none for id 8. No action was ever submitted on mainnet with this library; the evidence from sampled chain
  data covers 13 of 16 action ids and shows an effect for 7. Dynamic data is proven up to stated lengths only (names up to 128
  bytes, fixed-size responses up to 256 bytes, bounded strings and arrays in variable-size
  responses). Re-entrancy protection is tested, not proven. The CI workflow has not been confirmed to pass and `lake build` has
  never run. The full list is the section "Still not proven" of `proofs/PROPERTIES.md`.
- **The vault is a reference.** The manager is fully trusted: it reports the external value and
  receives deployed assets. The proofs concern the accounting given a report, not the truth of the
  report. Redemptions are paid from idle assets only. Fee-on-transfer and rebasing tokens are not
  supported. It is not a complete ERC-20 or ERC-4626 implementation. Value attributed to the
  virtual shares cannot be withdrawn by anyone. The threat review is in `docs/REVIEW.md`.
- **Rounding.** Deposits and redemptions round against the user by less than one share or one
  asset unit per conversion. A redemption of a dust amount of shares can pay zero.
- **Gas.** Decoders and range checks favour strictness over gas cost. No gas measurements are
  claimed.

## Prior art

[hyper-evm-lib](https://github.com/hyperliquid-dev/hyper-evm-lib) is a broader toolkit (action and
precompile wrappers, bridging helpers, a token registry and a local HyperCore simulator for
Foundry tests). `@native-markets/hyperevm-tools` is a library based on the reference files. This
repository is narrower and adds machine-checked statements; it has no simulator, registry or
bridging helpers. No code was copied from either. Details and the commit that was read are in
`docs/SOURCES.md`.

## Repository layout

```
src/                 library, reference vault, example
test/unit/           unit and fuzz tests (precompiles mocked with vm.etch / vm.mockCall, no fork)
test/fuzz/           fuzz tests of the share arithmetic, invariant tests of the vault
test/symbolic/       Halmos checks (functions named check_*)
lean/                Lean 4 proofs (share arithmetic, tick rule, notional, vault invariants)
proofs/              run scripts, Halmos and Lean reports, properties table, mutation report
docs/SOURCES.md      every source, with URL and date
docs/REVIEW.md       review findings and the changes they led to
docs/TESTNET.md      the testnet harness and what it needs
docs/TESTNET_RUN.md  the testnet run of 2026-12-15, action by action; records in docs/testnet-run/
test/fixtures/       sampled CoreWriter logs (public chain data), their paired effects, payloads of the testnet run
script/              testnet submission script (run on testnet only, see docs/TESTNET_RUN.md)
tools/               Windows install shim for Halmos; read-only fetch, pairing and read-back tools; testnet step driver
```

## License and citation

MIT, see `LICENSE`. Copyright (c) 2026 Patrick S J Loughran. Citation metadata is in
`CITATION.cff`.
