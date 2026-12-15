# hypercore-verified

A Solidity library for HyperEVM contracts that interact with HyperCore. Its properties are
machine-checked: by symbolic execution of the compiled bytecode
([Halmos](https://github.com/a16z/halmos)) and, for the arithmetic that SMT solvers do not
decide, by proofs in [Lean 4](https://lean-lang.org) with mathlib.

> **Status.** Not audited. Never used on mainnet. Written against the Hyperliquid documentation
> as read on 2026-12-15. On testnet a HyperCore effect was observed for 15 of the 16 action ids
> ([`docs/TESTNET_RUN.md`](docs/TESTNET_RUN.md)) and a full round trip on builder-deployed perp
> dexes was run ([`docs/BUILDER_DEX.md`](docs/BUILDER_DEX.md)). Testnet acceptance is evidence
> about mainnet, not proof. "Proven" means that a named Halmos check or a named Lean theorem ran
> and passed with the tools recorded in [`proofs/PROPERTIES.md`](proofs/PROPERTIES.md).

## What is in the library

| File | Purpose |
|------|---------|
| `src/CoreActionCodec.sol` | Typed encoder and strict decoder for each of the 16 documented CoreWriter actions (ids 1 to 13 and 15 to 17), and the USDC transfer between perp dexes built on action 13. |
| `src/CoreActionSender.sol` | One function per action that encodes it and calls the CoreWriter system contract. |
| `src/CoreRead.sol` | Wrappers for the 21 documented read precompiles (`0x800` to `0x814`) with the documented structs, explicit handling of a failed or malformed response, and reads by asset id for default and builder-deployed perps. |
| `src/CoreUnits.sol` | Conversions between lots, raw precompile prices, wire-format prices and sizes (10^8 scaling), the price tick rule, and EVM wei to HyperCore wei. |
| `src/CoreAssetIds.sol` | Asset ids (spot, builder-deployed perps, outcomes), the perp index that the read precompiles take, and token system addresses. |
| `src/vault/ShareMath.sol`, `src/vault/ReferenceShareVault.sol` | A minimal reference share vault (ERC-4626-style accounting over a manager-reported external value) with machine-checked accounting. A reference, not a product. |
| `src/examples/ExampleCoreTrader.sol` | An example that uses the libraries together, compiled and tested with the repository. |

The library has no runtime dependencies. `forge-std` and `halmos-cheatcodes` are used by the
tests only.

## Install

```sh
forge install PhatDot1/hypercore-verified
```

`remappings.txt`:

```
hypercore-verified/=lib/hypercore-verified/src/
```

Solidity `^0.8.20`. The repository is built with solc 0.8.28, EVM version `cancun`.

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

Rules for callers ([`docs/SOURCES.md`](docs/SOURCES.md)):

- An action sent through CoreWriter is only submitted. HyperCore processes it after the EVM
  block and may reject it. The EVM transaction succeeds either way.
- The HyperCore account that acts is the contract that calls CoreWriter. The sender functions
  are `internal`, so that account is the contract that uses the library.
- Order prices and sizes are wire values (human value times 10^8). Prices from the read
  precompiles are scaled by `10^(6 - szDecimals)` (perps). `CoreUnits` converts.
- A read precompile called with an invalid argument fails and consumes the gas forwarded to it.
  `CoreRead.tryX` avoids the revert, not the gas loss. `rawRead` takes a gas limit.
- Read precompiles return HyperCore state as of the start of the EVM block.
- A forked HyperEVM node returns empty data from the read precompiles
  (`docs/fork-probe-2026-12-15.txt`). HyperCore state can only be read on a live network.

## Builder-deployed perp dexes

[`docs/BUILDER_DEX.md`](docs/BUILDER_DEX.md) lists 31 rules with the evidence for each. The ones
that decide whether a contract works at all:

- Orders take the asset id `100000 + dex * 10000 + n`. The perp reads (`position2`, `markPx`,
  `oraclePx`, `perpAssetInfo`) take that number less 100000. Called with the asset id they fail
  or return another market. `CoreRead.positionOfAsset`, `markPxOfAsset` and `oraclePxOfAsset`
  convert (mainnet and testnet reads).
- Each dex has its own margin balance. Outside `unifiedAccount` mode an order needs USDC in the
  balance of that dex, moved there with `CoreActionSender.dexUsdcTransfer`; otherwise the order
  is refused with `perpMarginRejected`. In `unifiedAccount` mode, which a contract sets with
  action 16, the spot USDC balance backs the order (testnet).
- A USDC transfer whose wei amount is not a multiple of 100 has no effect and leaves no record
  (testnet). `dexUsdcTransfer` takes 6-decimal units and cannot produce such an amount (proven).
- On a `noCross` or `strictIsolated` market a CoreWriter order opens an isolated position at the
  maximum leverage of the market, 3 to 5 % from liquidation at entry in the cases tried
  (testnet). CoreWriter has no action that sets leverage.
- Refusals never reach the EVM. Order refusals are readable off-chain as an order status
  (`perpMarginRejected`, `oracleRejected`, `openInterestIncreaseRejected`); refused transfers
  leave no trace.

## What is verified

The full table, with tool, solver, bounds and outcome per property, is
[`proofs/PROPERTIES.md`](proofs/PROPERTIES.md). Raw result lines:
[`proofs/halmos-report.txt`](proofs/halmos-report.txt),
[`proofs/lean-report.txt`](proofs/lean-report.txt).

| Area | Proven | Not proven |
|------|--------|------------|
| Action codec | Halmos: byte layout, round trip and canonical decoding of all 16 actions; code values. Dynamic string of action 9 for every name length from 0 to 128 bytes. The USDC transfer between dexes is a self-transfer of `usd * 100` wei of token 0. | Longer names (fuzzed). Acceptance by HyperCore: observed on testnet for 15 of the 16 ids, for the values tried; nothing was sent on mainnet. |
| Read decoders | Halmos: never revert; accept exactly well-formed responses; field-by-field decoding, for every response length from 0 to 256 bytes; address constants. Variable-size readers: revert on a failed call and on every response shorter than 64 bytes; return the encoded value for well-formed responses with bounded string and array lengths. | Longer responses (fuzzed). Variable-size responses that are not valid ABI encodings (left to `abi.decode`). Whether real responses always have the layout that was checked: for `0x811` three responses are decoded in a unit test. |
| Asset ids | Halmos: formulas, ranges, injectivity, system address round trip; the perp index is the asset id less 100000 for builder perps, with an exact inverse, and is refused for spot and outcome ids. | That the read precompiles take the perp index: observed on both networks. |
| Unit conversions | Halmos: sizes, perp and spot prices, EVM and Core wei: exactness, no truncation or overflow, revert exactly when unrepresentable, rounding direction and error below one unit. Halmos + Lean: `isValidWirePx` equals the documented tick rule in its existential form; the result of `floorWirePx` is zero or a valid price; `floorWirePx` is idempotent; raw and wire notionals agree exactly. | Whether HyperCore uses the library's formula for negative `evmExtraWeiDecimals`. |
| Share arithmetic | Halmos + Lean, over the full supported range: rounding favours the vault on deposit and on redemption with an error below one unit; redemption at most pro-rata; deposit then redeem never profits; inflation loss bound; first-depositor attack never profits; no dilution on deposit or on redemption. Halmos: reverts exactly outside the range. | |
| Reference vault | Halmos: exact effect of deposit, redeem, transfer, report, deploy and recall on every accounting variable from an arbitrary solvent state; solvency preserved; donations do not move the price (plain ERC-20 mock). Lean, for a model of those steps: supply equals the sum of balances, solvency, caps, in every reachable state. | Re-entrancy (unit tested with a hooked token). The link between the Lean model and the contract is by reading, not by a tool. |

Recorded run:

- Halmos 0.3.3: **196 checks passed, 0 counterexamples, 0 timeouts** (`proofs/run.sh`, one
  invocation per test contract).
- Lean 4.36.0 with mathlib v4.36.0: **30 theorems, no `sorry`, axioms limited to `propext`,
  `Classical.choice`, `Quot.sound`** (`lean/scripts/check.sh`).
- Mutation checks: **51 injected defects, each detected by at least one check**
  (54 runs; `proofs/mutation-report.txt`).
- `forge test`: **133 tests passed, 0 failed**, including the replay of 201 sampled
  CoreWriter payloads and the comparison of the 66 payloads of the testnet runs with the
  encoder output.

Three kinds of evidence are kept apart:

- **Halmos, passed**: symbolic execution of the compiled bytecode over all inputs in the stated
  domain; every assertion query answered "no counterexample".
- **Lean, checked**: the theorem is accepted by the Lean kernel; `lean/scripts/check.sh` rejects
  `sorry`, `admit`, `native_decide` and new axioms.
- **Tested**: Foundry unit, fuzz and invariant tests.

Properties marked "Halmos + Lean" are a chain:

1. A Halmos bridge check proves on the bytecode that a library function returns a stated formula
   in EVM word arithmetic, for every input in the supported range. Bridge checks:
   `check_mulDivDown_isQuotientOfProduct`, `check_toShares_isMulDivDown`,
   `check_toAssets_isMulDivDown`, `check_virtualSharesConstant`, `check_maxAmountConstant`
   (share arithmetic); `check_isValidWirePx_matchesRulePerMagnitude`,
   `check_isValidWirePx_rejectsZero`, `check_floorWirePx_matchesFormulaPerMagnitude`,
   `check_floorWirePx_zero` (tick rule); `check_wireNotionalDown_isQuotientOfProduct`,
   `check_rawNotional_isProduct`, `check_lotsToWireSz_exact`, `check_perpPxToWire_exact`,
   `check_spotPxToWire_exact` (notional).
2. A Lean theorem proves that the EVM-word formula equals the exact formula over the natural
   numbers in the supported range, and that the exact formula has the property.
3. The formula in the Solidity assertion and the Lean definition are the same formula. This is
   established by reading the two texts; no tool checks it.

## Evidence from chain data

Nothing was sent on mainnet.

### Payloads sent by other accounts

CoreWriter emits `RawAction(address,bytes)` for every action. `tools/fetch_corewriter_logs.py`
samples these logs over read-only RPC. `test/unit/CoreWriterLogReplay.t.sol` decodes each
sampled payload with the library decoder, encodes it again and requires equal bytes. The sample
is stored in `test/fixtures/`.

Sample of 2026-12-15: mainnet blocks 53,881,637 to 53,912,136 (5,348 logs seen; 123 payloads
from 46 senders in the fixture, at most 12 per action id); testnet blocks 72,245,857 to
72,265,856 (584 logs seen; 87 payloads from 21 senders).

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

All 114 mainnet and 87 testnet payloads with a documented action id round-trip.

- A log shows that an account sent those bytes, not that HyperCore acted on them.
- "Yes" in the last column: `tools/pair_effects.py` found, through the public info API, a
  HyperCore record of the same sender that matches the decoded fields and is dated within 120
  seconds after the EVM block of the log. Up to six payloads per id and network were checked
  (`test/fixtures/corewriter-effects-*.json`). For ids 1, 3, 4, 6, 7 and 13, and for 11 in the
  cases found, the layout this library decodes is the layout HyperCore acted on.
- "No record found" is not evidence of rejection.
- Nine mainnet logs from one sender carry action id 14, which is not documented: three words
  after the header. The library does not implement it.

### Testnet runs of this library

`script/TestnetSubmit.s.sol` sends one action per transaction on chain id 998.
`tools/testnet_readback.py` reads HyperCore state before and after. The payload of every
transaction equals the encoder output for the parameters of the step
(`test/unit/TestnetRunFixture.t.sol`, 34 transactions;
`test/unit/TestnetBuilderDexFixture.t.sol`, 32 transactions).

Run of 2026-12-15, default dex ([`docs/TESTNET_RUN.md`](docs/TESTNET_RUN.md)):

| Action id | Result on HyperCore testnet |
|-----------|-----------------------------|
| 1 limit order | Effect: resting `Gtc` and `Alo` buys with the encoded price, size and client order id; an `Ioc` buy that filled; a reduce-only `Ioc` sell that closed the position. |
| 2 vault transfer | Effect (deposit): ledger entry and vault equity of 5.0 USDC. |
| 3 token delegate | Effect: delegation and undelegation of 0.01 HYPE. |
| 4 staking deposit | Effect: 0.02 HYPE moved from spot to staking. |
| 5 staking withdraw | Effect, twice: withdrawal initiated and finalized. |
| 6 spot send | Effect: ledger entry of 2.0 USDC to the recipient. |
| 7 USD class transfer | Effect in both directions. |
| 8 finalize EVM contract | No effect. The sender is not a token deployer. |
| 9 add API wallet | Effect with an unused address. No effect with an address that has a HyperCore balance. |
| 10 cancel by oid | Effect: order cancelled. |
| 11 cancel by cloid | Effect: order cancelled. |
| 12 approve builder fee | Effect: maximum builder fee 0 to 1. |
| 13 send asset | Effect: 1.0 USDC from the perp dex to spot. |
| 15 borrow-lend | Effect: supply of 2.0 USDC, a further 1.0, withdrawal of the maximum. No effect for a supply of 1.0 USDC into an empty position. |
| 16 set abstraction | Effect: mode `disabled` and back to `unifiedAccount`. |
| 17 outcome operation | Effect: split of one share (100,000 wei) and merge of the maximum. No effect for 100,000,000 wei (more than the balance) and for 100 wei (not a whole share). |

Builder-dex session of 2026-12-15 ([`docs/BUILDER_DEX.md`](docs/BUILDER_DEX.md)): margin
transfers between spot, the default dex and three builder dexes; resting order and cancel; a
position opened and closed reduce-only on a `strictIsolated`, a `noCross` and a cross-margin
market; the same in `unifiedAccount` mode without transfers; refusals for missing margin, for a
price outside the oracle band and for an open-interest cap.

Precompile `0x811` answers for a user that has borrow-lend state for the token and fails
otherwise. Three observed responses are decoded in
`test/unit/BorrowLendUserStateObserved.t.sol`.

## Reproducing

```sh
git clone --recurse-submodules <this repository>
forge build
forge test                         # 133 tests in 14 suites
```

Halmos 0.3.3:

```sh
uv tool install halmos==0.3.3      # or: pip install halmos==0.3.3
bash proofs/run.sh                 # every check passes
python proofs/mutation_check.py    # modifies and restores files under src/
```

`proofs/run.sh` uses the `cvc5-int` configuration of Halmos for the arithmetic checks and
Bitwuzla for the vault and the read decoders. Halmos downloads both on first use when
`HALMOS_ALLOW_DOWNLOAD=1`, which the script sets.

On Windows without a C compiler, the Halmos dependency `safe-pysha3` has no binary wheel.
`tools/windows-sha3-shim` is a pure-Python stand-in:

```sh
echo "safe-pysha3 @ file:///ABSOLUTE/PATH/TO/tools/windows-sha3-shim" > overrides.txt
uv tool install halmos==0.3.3 --overrides overrides.txt
```

Lean (toolchain and mathlib tag are pinned in `lean/lean-toolchain` and `lean/lakefile.toml`):

```sh
bash lean/scripts/check.sh         # lake build (fetches mathlib v4.36.0), then the checks
```

The script builds the four Lean files, fails on `sorry`, `admit`, `native_decide` or an `axiom`
declaration, and prints `#print axioms` for every public theorem, failing on any axiom other
than `propext`, `Classical.choice` and `Quot.sound`. The recorded Lean report was produced in
the script's local mode (`HV_MATHLIB_FROM=<project>`), which compiles each file against an
existing mathlib build of the same tag.

`.github/workflows/ci.yml` runs `forge fmt --check`, `forge build`, `forge test`,
`proofs/run.sh` and `lean/scripts/check.sh` on every push. It passed for release v0.1.0.

## Scope

**Not covered.**

- Not audited. No independent party has reviewed this code.
- Never used on mainnet. Acceptance by HyperCore is observed on testnet only, for the values
  tried: an effect for 15 of the 16 action ids, none for id 8 (it needs a token deployer).
  Sampled mainnet payloads of other accounts cover 13 of the 16 ids and show a paired effect
  for 7.
- Builder-deployed dexes: testnet transactions on four markets of three dexes on one day;
  mainnet evidence is read-only. Collateral other than USDC, portfolio margin and sub-accounts
  are not exercised.
- Halmos results concern the compiled bytecode under Halmos' model of the EVM, with the solver,
  timeout and bounds stated per property. Lean results concern formulas over the natural
  numbers and a transition-system model of the vault. The identity of the formula on both
  sides of a bridge, and the correspondence between the vault model and the contract, are
  established by reading. Nothing covers the compiler, gas, or HyperCore itself.
- Dynamic data is proven up to stated lengths: names up to 128 bytes, fixed-size responses up
  to 256 bytes, bounded strings and arrays in variable-size responses. Re-entrancy protection
  of the vault is tested, not proven.
- The vault is a reference. The manager is trusted: it reports the external value and receives
  deployed assets. Redemptions are paid from idle assets only. Fee-on-transfer and rebasing
  tokens are not supported. It is not a complete ERC-20 or ERC-4626 implementation. Deposits
  and redemptions round against the user by less than one unit; a dust redemption can pay zero.
- The interface can change. Action 14 exists on chain, is not documented and is not
  implemented.

**Unknown.**

- Why an action had no effect: the reads expose a reason for refused orders only.
- The threshold below which a first borrow-lend supply has no effect (between 1 and 2 USDC),
  the oracle band and the price used in the open-interest cap test
  (`docs/BUILDER_DEX.md`, "Scope").
- The scale of USD-denominated fields (`usd`, `ntl`, `withdrawable`, `accountValue`) and of
  `Position.szi`, `SpotBalance.total`, `Bbo.bid` and `ask`: the sources give types, not units,
  and the library encodes none.
- Items marked `@custom:unverified` in the source:

| Item | Why |
|------|-----|
| `CoreUnits.evmToCoreWei` for negative `evmExtraWeiDecimals` | The documentation defines the field and its range and gives one worked example with a positive value. The multiplication for negative values follows from the definition; there is no worked example. |
| `CoreUnits.coreToEvmWei` for negative `evmExtraWeiDecimals` | The documentation does not state what HyperCore does with an amount that is not a whole number of EVM units. The function rounds down and reports the remainder. |

**Withheld.** The testnet accounts, their transaction hashes and block positions. The published
payload bytes are as emitted except for the substitutions listed in `docs/TESTNET_RUN.md`
(placeholder addresses, client order ids, one order id, one name). The runs can be repeated
with any account using `script/TestnetSubmit.s.sol` (`docs/TESTNET.md`).

## Prior art

[hyper-evm-lib](https://github.com/hyperliquid-dev/hyper-evm-lib) is a broader toolkit (action
and precompile wrappers, bridging helpers, a token registry and a local HyperCore simulator for
Foundry tests). `@native-markets/hyperevm-tools` is a library based on the reference files. This
repository is narrower and adds machine-checked statements. No code was copied from either
(`docs/SOURCES.md`).

## Repository layout

```
src/                  library, reference vault, example
test/unit/            unit tests (precompiles mocked with vm.etch / vm.mockCall, no fork)
test/fuzz/            fuzz tests of the share arithmetic, invariant tests of the vault
test/symbolic/        Halmos checks (functions named check_*)
test/fixtures/        sampled CoreWriter logs, their paired effects, payloads of the testnet runs
lean/                 Lean 4 proofs (share arithmetic, tick rule, notional, vault invariants)
proofs/               run scripts, Halmos and Lean reports, properties table, mutation report
docs/SOURCES.md       every source, with URL and date
docs/BUILDER_DEX.md   builder-deployed perp dexes: rules and evidence
docs/TESTNET.md       the testnet harness
docs/TESTNET_RUN.md   the testnet run on the default dex; records in docs/testnet-run/
docs/REVIEW.md        what was checked, and how
script/               testnet submission script (chain id 998 only)
tools/                read-only fetch, pairing, probe and read-back tools; testnet step driver;
                      redaction; Windows install shim for Halmos
```

## License and citation

MIT, see `LICENSE`. Copyright (c) 2026 Patrick S J Loughran. Citation metadata is in
`CITATION.cff`.
