# hypercore-verified

A Solidity library for HyperEVM contracts that use HyperCore: encoders for the CoreWriter
actions, wrappers and decoders for the read precompiles, unit conversions, asset ids, and a
written set of rules for builder-deployed perp dexes and for contracts as senders, with the
testnet records they rest on.

> **Status.** Not audited. Written against the Hyperliquid documentation as read on 2026-12-15.
> On testnet a HyperCore effect was observed for 15 of the 16 documented action ids, sent from an
> externally owned account and, for a subset, from a deployed contract. On mainnet the library
> itself has not been deployed; for 12 of the 16 action ids its encodings equal payloads that
> other accounts send there (114 sampled payloads). Testnet acceptance is evidence about
> mainnet, not proof.

## What is in the library

| File | Purpose |
|------|---------|
| `src/CoreActionCodec.sol` | Encoder and strict decoder for each of the 16 documented CoreWriter actions (ids 1 to 13 and 15 to 17), and the USDC transfer between perp dexes built on action 13. |
| `src/CoreActionSender.sol` | One function per action that encodes it and calls the CoreWriter system contract; `limitOrderChecked` validates price and size against the tick and lot rules first. |
| `src/CoreRead.sol` | Wrappers for the 21 documented read precompiles (`0x800` to `0x814`) with the documented structs, handling of a failed or malformed response, reads by asset id for default and builder-deployed perps, and raw reads with a gas limit and a response bound. |
| `src/CoreUnits.sol` | Conversions between lots, raw precompile prices and wire-format prices and sizes (10^8 scaling); the price tick rule with rounding down and up; EVM wei to HyperCore wei. |
| `src/CoreAssetIds.sol` | Asset ids (spot, builder-deployed perps, outcomes), the perp index that the read precompiles take, and token system addresses including HYPE. |
| `src/examples/ExampleCoreTrader.sol` | Example: an order at the oracle price on a default or builder-deployed perp. |
| `src/examples/ExampleCoreAccount.sol` | Example: an owner-gated contract that acts as its own HyperCore account (transfers, orders, cancels, account mode, reads, sweep). An earlier build of it sent the testnet transactions of [`docs/CONTRACT_SENDER.md`](docs/CONTRACT_SENDER.md). |
| `src/vault/ShareMath.sol`, `src/vault/ReferenceShareVault.sol` | A reference example of share accounting over a manager-reported external value. Not a production design (see Scope). |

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

Solidity `0.8.28` (pinned pragma). The repository is built with EVM version `cancun`,
optimizer 200 runs.

## Example

A contract that buys a perp at the oracle price plus a margin. The text below is compiled and
tested as part of `test/unit/ReadmeExample.t.sol`; `tools/check_readme_example.py` compares the
two.

```solidity
import {CoreActionCodec} from "hypercore-verified/CoreActionCodec.sol";
import {CoreActionSender} from "hypercore-verified/CoreActionSender.sol";
import {CoreRead} from "hypercore-verified/CoreRead.sol";
import {CoreUnits} from "hypercore-verified/CoreUnits.sol";

/// Buys a perp at the oracle price plus a margin, as its own HyperCore account.
contract MinimalPerpBuyer {
    address public immutable owner = msg.sender;

    /// @param asset Asset id as used in orders: the index for a default-dex perp,
    ///        100000 + dex * 10000 + index for a builder-deployed perp.
    /// @param lots Size in units of 10^-szDecimals.
    function buy(uint32 asset, uint64 lots, uint16 slippageBps) external returns (uint64 limitPx) {
        require(msg.sender == owner, "not owner");
        // An action from an address that is not yet a HyperCore account has no effect.
        require(CoreRead.coreUserExists(address(this)), "no HyperCore account");

        // The reads take the perp index; the ...OfAsset forms derive it from the asset id.
        uint8 szDecimals = CoreRead.perpAssetInfoOfAsset(asset).szDecimals;
        uint64 oracle = CoreUnits.perpPxToWire(CoreRead.oraclePxOfAsset(asset), szDecimals);

        // Wire prices are human prices times 10^8. Round down onto the tick grid.
        uint256 px = uint256(oracle) * (10_000 + slippageBps) / 10_000;
        require(px <= type(uint64).max, "price out of range");
        limitPx = CoreUnits.floorWirePx(uint64(px), szDecimals, false);

        // Reverts unless price and size satisfy the tick and lot rules. The order is only
        // submitted: HyperCore processes it after the block and may still reject it.
        CoreActionSender.limitOrderChecked({
            szDecimals: szDecimals,
            isSpot: false,
            asset: asset,
            isBuy: true,
            limitPx: limitPx,
            sz: CoreUnits.lotsToWireSz(lots, szDecimals),
            reduceOnly: false,
            tif: CoreActionCodec.Tif.Ioc,
            cloid: CoreActionCodec.NO_CLOID
        });
    }
}
```

A read that does not revert, with a gas limit and a bound on the response size:

```solidity
(bool ok, bytes memory response) =
    CoreRead.rawReadBounded(CoreRead.ORACLE_PX, abi.encode(perpIndex), 20_000, 32);
(bool valid, uint64 px) = CoreRead.decodeUint64(ok, response);
```

## Rules for callers

Sources and evidence: [`docs/SOURCES.md`](docs/SOURCES.md),
[`docs/CONTRACT_SENDER.md`](docs/CONTRACT_SENDER.md).

- An action sent through CoreWriter is only submitted. HyperCore processes it after the EVM
  block and may reject it. The EVM transaction succeeds either way.
- The HyperCore account that acts is the contract that calls CoreWriter. The sender functions
  are `internal`, so that account is the contract that uses the library.
- An action sent before the contract's address has received anything on HyperCore has no
  effect (observed on testnet). `CoreRead.coreUserExists` tells.
- A read in the transaction that sends an action returns the state from before the action. A
  read in a later transaction returned the new state (observed on testnet).
- Order prices and sizes are wire values (human value times 10^8). Prices from the read
  precompiles are scaled by `10^(6 - szDecimals)` (perps). `CoreUnits` converts.
- A read precompile called with an invalid argument fails and consumes the gas forwarded to
  it. The `tryX` readers avoid the revert and forward the remaining gas; `rawRead` and
  `rawReadBounded` take a gas limit.
- A forked HyperEVM node returns empty data from the read precompiles
  (`docs/fork-probe-2026-12-15.txt`). HyperCore state is read on a live network.

## Builder-deployed perp dexes

[`docs/BUILDER_DEX.md`](docs/BUILDER_DEX.md) lists 31 rules with the evidence level of each
(documentation, mainnet read, testnet read, testnet transaction from an externally owned
account, testnet transaction from a contract). Those that decide whether a contract works:

- Orders take the asset id `100000 + dex * 10000 + n`. The perp reads (`position2`, `markPx`,
  `oraclePx`, `perpAssetInfo`) take that number less 100000; called with the asset id they fail
  or return another market (mainnet and testnet reads). `CoreRead.positionOfAsset`,
  `markPxOfAsset`, `oraclePxOfAsset` and `perpAssetInfoOfAsset` convert.
- Each dex has its own margin balance. Outside `unifiedAccount` mode an order needs collateral
  in the balance of that dex, otherwise it is refused with `perpMarginRejected`. For a dex with
  USDC collateral, `CoreActionSender.dexUsdcTransfer` moves it there. In `unifiedAccount` mode,
  which a contract sets with action 16, the spot USDC balance backs the order (observed on
  testnet).
- A dex can name a collateral token other than USDC; it then takes margin in that token, moved
  with action 13 and the token index (observed on testnet, one dex).
- A USDC transfer whose wei amount is not a multiple of 100 had no effect and left no record
  (observed on testnet). `dexUsdcTransfer` takes 6-decimal units.
- On a `noCross` or `strictIsolated` market a CoreWriter order opened an isolated position at
  the maximum leverage of the market, 3 to 5 % from liquidation at entry in the cases tried
  (observed on testnet). CoreWriter has no action that sets leverage.
- Refusals do not reach the EVM. Order refusals are readable off-chain as an order status
  (`perpMarginRejected`, `oracleRejected`, `openInterestIncreaseRejected`); refused transfers
  left no trace.

## Contracts as senders

[`docs/CONTRACT_SENDER.md`](docs/CONTRACT_SENDER.md) records a testnet session of 2026-12-16
in which a deployed contract was the sender: 36 steps, 25 rules. In that session HyperCore
treated the contract as it treats an externally owned account: account creation by a first
transfer, mode `default` at creation, the same refusals. What a contract has to do itself:

- move margin to a builder dex with action 13, or set `unifiedAccount` mode with action 16;
- read its positions with the perp index, and the margin of a dex with
  `accountMarginSummary(dex, self)`;
- accept the leverage HyperCore assigns: there is no CoreWriter action for leverage.

Deployment: the fast blocks had a gas limit of 3,000,000 on both networks; the example account
(7,460 bytes) deployed in one. A larger contract needs the deployer to enable large blocks
through the exchange API first (`docs/CONTRACT_SENDER.md`, rules C23 to C25).

## Evidence from chain data

Nothing was sent on mainnet.

### Payloads sent by other accounts

CoreWriter emits `RawAction(address,bytes)` for each action. `tools/fetch_corewriter_logs.py`
samples these logs over read-only RPC. `test/unit/CoreWriterLogReplay.t.sol` decodes each
sampled payload that has a documented action id with the library decoder, encodes it again and
requires equal bytes. The sample is stored in `test/fixtures/`.

Sample of 2026-12-14 (UTC): mainnet blocks 53,881,637 to 53,912,136 (5,348 logs seen; 123
payloads from 46 senders in the fixture, at most 12 per action id); testnet blocks 72,245,857
to 72,265,856 (584 logs seen; 87 payloads from 21 senders).

| Action id | Logs seen (mainnet / testnet) | Payloads replayed (mainnet / testnet) | HyperCore record paired with a log |
|-----------|-------------------------------|----------------------------------------|-------------------------------------|
| 1 limit order | 1048 / 99 | 11 / 12 | 6 of 6 and 6 of 6 examined (matching order in the sender's order history) |
| 2 vault transfer | 0 / 0 | 0 / 0 | Not in the sample |
| 3 token delegate | 3 / 328 | 3 / 12 | 3 of 3 and 6 of 6 (staking history entry) |
| 4 staking deposit | 2 / 0 | 2 / 0 | 2 of 2 (staking history entry) |
| 5 staking withdraw | 0 / 0 | 0 / 0 | Not in the sample |
| 6 spot send | 1173 / 37 | 11 / 12 | 6 of 6 and 5 of 6 (ledger entry with the same destination, token and amount) |
| 7 USD class transfer | 98 / 5 | 11 / 5 | 6 of 6 and 4 of 5 (ledger entry with the same amount and direction) |
| 8 finalize EVM contract | 0 / 0 | 0 / 0 | Not in the sample |
| 9 add API wallet | 36 / 4 | 12 / 4 | Not examined |
| 10 cancel by oid | 4 / 0 | 4 / 0 | Not examined |
| 11 cancel by cloid | 31 / 11 | 12 / 11 | 1 of 6 and 2 of 6 (an order with that client id shown as canceled at that time) |
| 12 approve builder fee | 14 / 10 | 12 / 10 | Not examined |
| 13 send asset | 2456 / 81 | 12 / 12 | 6 of 6 and 5 of 6 (ledger entry with the same destination, token and amount) |
| 15 borrow-lend | 426 / 3 | 12 / 3 | Not examined |
| 16 set abstraction | 48 / 4 | 12 / 4 | Not examined |
| 17 outcome operation | 0 / 2 | 0 / 2 | Not examined |

The 114 mainnet and 87 testnet payloads with a documented action id decode and encode again to
the same bytes (201 of 201; the test asserts the counts). The sample has 12 of the 16 ids on
mainnet and 13 over both networks.

- A log shows that an account sent those bytes, not that HyperCore acted on them.
- Pairing: `tools/pair_effects.py` looks, through the public info API, for a HyperCore record of
  the same sender that matches the decoded fields and is dated within 120 seconds after the EVM
  block of the log. Up to six payloads per id and network were examined
  (`test/fixtures/corewriter-effects-*.json`). "No record found" is not evidence of rejection.
- Nine mainnet logs from one sender carry action id 14, which is not documented: three words
  after the header. The library does not implement it.

### Testnet sessions of this library

`tools/testnet_readback.py` reads HyperCore state before and after each step. The payload of
the `RawAction` log of each transaction equals the encoder output for the parameters of the
step, after the substitutions listed in `docs/TESTNET_RUN.md` (95 payloads:
`test/unit/TestnetRunFixture.t.sol` 34, `test/unit/TestnetBuilderDexFixture.t.sol` 32,
`test/unit/TestnetContractFixture.t.sol` 29).

Session of 2026-12-15, default dex, externally owned sender
([`docs/TESTNET_RUN.md`](docs/TESTNET_RUN.md)):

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

Session of 2026-12-15, builder dexes, externally owned sender
([`docs/BUILDER_DEX.md`](docs/BUILDER_DEX.md)): margin transfers between spot, the default dex
and three builder dexes; resting order and cancel; a position opened and closed reduce-only on a
`strictIsolated`, a `noCross` and a cross-margin market; the same in `unifiedAccount` mode
without transfers; refusals for missing margin, for a price outside the oracle band and for an
open-interest cap.

Session of 2026-12-16, contract as sender
([`docs/CONTRACT_SENDER.md`](docs/CONTRACT_SENDER.md)): actions 1, 6, 7, 11, 13 and 16 sent by
the contract; fill and reduce-only close on a default-dex perp and on a `strictIsolated`
builder market; margin transfer, resting order and cancel on a dex with non-USDC collateral; a
spot fill; reads by the contract in the same and in a later transaction.

Precompile `0x811` answers for a user that has borrow-lend state for the token and fails
otherwise. Three observed responses are decoded in
`test/unit/BorrowLendUserStateObserved.t.sol`.

## Tests

```sh
git clone --recurse-submodules <this repository>
forge build
forge test                         # 214 tests in 27 suites
forge snapshot --check --no-match-test "testFuzz_|invariant_"
python tools/check_readme_example.py
```

Unit tests mock the precompiles and CoreWriter (no fork). Fuzz tests run 1000 cases. Four
invariant suites run random sequences of vault operations with one or several actors (22
invariants, 64 runs of 64 calls). `.gas-snapshot` records the gas of the tests that are not
fuzz or invariant tests.

`.github/workflows/ci.yml` defines jobs for `forge fmt --check`, `forge build`, `forge test`,
the gas snapshot, the README example, `proofs/run.sh` and `lean/scripts/check.sh`.

## Formal checks

- Halmos 0.3.3 (symbolic execution) was run on the test contracts of `test/symbolic/`, compiled
  with solc 0.8.28, EVM version cancun, optimizer 200 runs: 204 checks passed, 0 not passed (counterexample, timeout or error). The vault checks
  run on a test harness (`VaultHarness` with `MockERC20`).
- Lean 4.36.0 with mathlib v4.36.0 was run on a hand-written model of the share arithmetic, the
  tick rule and the vault steps: 30 theorems, axioms `propext`, `Classical.choice`,
  `Quot.sound`.
- Mutation checks: 99 defects introduced one at a time into `src/`, 99 detected by a named check or test (103 runs).

What each check states, on which object and over which domain:
[`proofs/PROPERTIES.md`](proofs/PROPERTIES.md). Records:
[`proofs/halmos-report.txt`](proofs/halmos-report.txt),
[`proofs/lean-report.txt`](proofs/lean-report.txt),
[`proofs/mutation-report.txt`](proofs/mutation-report.txt). The checks do not cover bytecode
built with other compiler settings, the correspondence between the Lean model and the Solidity
code (established by reading), or the behaviour of HyperCore.

To repeat them:

```sh
uv tool install halmos==0.3.3      # or: pip install halmos==0.3.3
bash proofs/run.sh                 # writes proofs/halmos-report.txt
python proofs/mutation_check.py    # modifies and restores files under src/
bash lean/scripts/check.sh         # lake build (fetches mathlib v4.36.0), then the checks
```

`proofs/run.sh` uses the `cvc5-int` configuration of Halmos and Bitwuzla; Halmos downloads both
on first use when `HALMOS_ALLOW_DOWNLOAD=1`, which the script sets. On Windows without a C
compiler, the Halmos dependency `safe-pysha3` has no binary wheel; `tools/windows-sha3-shim` is
a pure-Python stand-in:

```sh
echo "safe-pysha3 @ file:///ABSOLUTE/PATH/TO/tools/windows-sha3-shim" > overrides.txt
uv tool install halmos==0.3.3 --overrides overrides.txt
```

The recorded Lean report was produced in the local mode of the script
(`HV_MATHLIB_FROM=<project>`), which compiles each file against an existing mathlib build of the
same toolchain and tag.

## Scope

**Not covered.**

- Not audited. [`docs/REVIEW.md`](docs/REVIEW.md) is the author's own review.
- The library itself has not been deployed on mainnet. Acceptance by HyperCore is observed on
  testnet, for the values tried: an effect for 15 of the 16 action ids, none for id 8 (it needs a
  token deployer). On mainnet the evidence is that payloads other accounts send for 12 of the
  16 ids equal the encoder output.
- Builder-deployed dexes: testnet transactions on four markets of three dexes on one day from
  an externally owned account, and on one `strictIsolated` market and one dex with non-USDC
  collateral from a contract; mainnet evidence is read-only. Liquidation, portfolio margin, dex
  abstraction, sub-accounts and a fill on a dex with non-USDC collateral were not exercised.
- The vault is a reference example, not a production design. The manager is trusted: it reports
  the external value and receives deployed assets. Deposits and redemptions execute at the last
  reported value in the transaction that requests them, so an account that deposits before a
  report of a gain shares that gain and an account that redeems before a report of a loss
  avoids it; there is no request queue. Redemptions are paid from idle assets only and are
  refused, like deposits, while a report is stale. Tokens that credit less than the amount sent
  are rejected on deposit; rebasing tokens are not supported. It is not a complete ERC-20 or
  ERC-4626 implementation.
- The first-depositor statement is a Lean theorem about the model formulas for one scenario: a
  sole holder of the whole supply, any change of total assets, one deposit by another account,
  then redemption of the holder's shares. The holder receives at most the total assets from
  before that deposit. Other sequences are covered by fuzz and invariant tests only.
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

**Not published.** The identifiers of the testnet accounts used (addresses, transaction hashes,
block positions). The published payload bytes are as emitted except for the substitutions
listed in `docs/TESTNET_RUN.md` (placeholder addresses, client order ids, one order id, one
name). The sessions can be repeated with any account (`docs/TESTNET.md`).

## Related work

[hyper-evm-lib](https://github.com/hyperliquid-dev/hyper-evm-lib) is a broader toolkit (action
and precompile wrappers, bridging helpers, a token registry and a local HyperCore simulator for
Foundry tests). `@native-markets/hyperevm-tools` is a library based on the reference files.
This repository is narrower. No code was copied from either (`docs/SOURCES.md`).

## Repository layout

```
src/                     library, examples, reference vault
test/unit/               unit tests (precompiles mocked with vm.etch / vm.mockCall, no fork)
test/fuzz/               fuzz tests of the codec and the share arithmetic, invariant tests of the vault
test/symbolic/           Halmos checks (functions named check_*)
test/fixtures/           sampled CoreWriter logs, their paired records, payloads of the testnet sessions
lean/                    Lean 4 model and theorems (share arithmetic, tick rule, notional, vault steps)
proofs/                  run scripts, Halmos, Lean and mutation records, properties table
docs/SOURCES.md          sources, with URL and date
docs/BUILDER_DEX.md      builder-deployed perp dexes: rules and evidence
docs/CONTRACT_SENDER.md  a contract as sender: rules and evidence
docs/TESTNET.md          the testnet tooling
docs/TESTNET_RUN.md      the testnet session on the default dex; records in docs/testnet-run/
docs/REVIEW.md           the author's review
SECURITY.md              how to report a problem
script/                  testnet submission script (chain id 998 only)
tools/                   read-only fetch, pairing, probe and read-back tools; testnet step drivers;
                         redaction; README example check; Windows install shim for Halmos
```

## License and citation

MIT, see `LICENSE`. Copyright (c) 2026 Patrick S J Loughran. Citation metadata is in
`CITATION.cff`.
