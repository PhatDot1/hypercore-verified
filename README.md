# hypercore-verified

A small Solidity library for HyperEVM contracts that interact with HyperCore, in which the
important properties are checked by symbolic execution ([Halmos](https://github.com/a16z/halmos))
and not only by fuzzing.

> **Status.** This code has **not been audited**. It was written against the public Hyperliquid
> documentation as read on 2026-12-15 and has never been used to send a transaction to a live
> chain. "Proven" in this repository always means: a named Halmos check was run and passed on the
> date and with the solver, timeout and bounds recorded in [`proofs/PROPERTIES.md`](proofs/PROPERTIES.md).
> Several properties are **not** proven; they are listed in the same file and in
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
forge install REPOSITORY_OWNER/hypercore-verified
```

`REPOSITORY_OWNER` is a placeholder: this repository has not been published at the time of
writing. Add a remapping to `remappings.txt`:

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
[`proofs/halmos-report.txt`](proofs/halmos-report.txt). Summary of the recorded run:

| Area | Proven with Halmos (recorded run) | Not proven |
|------|-----------------------------------|------------|
| Action codec | Byte layout, round trip and canonical decoding of all 16 actions; code values (53 checks). Dynamic string of action 9 for name lengths 0, 1, 31, 32, 33, 64, 65. | Other name lengths (fuzzed). Acceptance by HyperCore (never tested). |
| Read decoders | Never revert; accept exactly well-formed responses; field-by-field decoding, at five response lengths per type; address constants (55 checks). | Other response lengths (fuzzed). Dynamic responses (unit tested). |
| Asset ids | Formulas, ranges, injectivity, system address round trip (5 checks). | |
| Unit conversions | Sizes, perp and spot prices, EVM and Core wei: exactness, no truncation or overflow, revert exactly when unrepresentable, rounding direction and error below one unit; `isValidWirePx` equals the documented tick rule stated per magnitude (29 checks). | That the result of `floorWirePx` is a valid price (fuzzed; the solver does not decide it). Notional consistency (fuzzed). |
| Share arithmetic | Rounding favours the vault on deposit and on redemption, error below one unit, redemption at most pro-rata, over the full supported range (6 lemma checks plus one arithmetic step that is argued, not solved). Reverts exactly outside the range (3 checks). Deposit then redeem never profits, for assets below 2^32 and shares below 2^52 (bounded). | Inflation loss bound, first-depositor attack unprofitable, no dilution: 4 checks time out; fuzzed. |
| Reference vault | Exact effect of deposit, redeem, transfer, report, deploy and recall on every accounting variable from an arbitrary solvent state; solvency preserved; donations do not move the price (8 inductive-step checks, plain ERC-20 mock). | Re-entrancy (unit tested with a hooked token). Whole-history invariants (invariant fuzzing; induction over the proven steps is an argument). |

Recorded run (Halmos 0.3.3, 2026-12-15): **165 checks passed, 0 counterexamples** in the required
set; **11 further checks were run and not decided** (solver timeout) and are not counted as
proofs. Mutation checks: 25 defects introduced, 23 detected, 1 detected only with a second
solver, **1 not detected** (it exposed the `floorWirePx` gap listed above).

Three kinds of evidence are kept apart throughout:

- **Halmos, passed**: symbolic execution of the compiled bytecode over all inputs in the stated
  domain, every assertion query answered "no counterexample" by the solver.
- **Halmos, not decided**: the check exists and was run, the solver hit its timeout. These are not
  proofs and are not counted as such. They are in the `*Open*` test contracts.
- **Fuzzed / unit tested only**: Foundry tests (`forge test`), including invariant tests of the
  vault.

Every headline property also has a mutation check: a deliberate defect is introduced in the
library and the corresponding Halmos check must then fail. Results are in
[`proofs/mutation-report.txt`](proofs/mutation-report.txt) and the method is described in
[`docs/REVIEW.md`](docs/REVIEW.md).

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
Ran 10 test suites: 121 tests passed, 0 failed, 0 skipped (121 total tests)
```

Halmos 0.3.3:

```sh
uv tool install halmos==0.3.3      # or: pip install halmos==0.3.3
bash proofs/run.sh                 # required set: every check is expected to pass
bash proofs/run.sh --open          # the checks that are not decided (expected: timeouts)
python proofs/mutation_check.py    # mutation checks (modifies and restores files under src/)
```

`proofs/run.sh` uses the `cvc5-int` solver configuration of Halmos for the arithmetic checks
(Halmos downloads the cvc5 binary on first use when `HALMOS_ALLOW_DOWNLOAD=1`, which the script
sets) and Yices, the Halmos default, for the vault contract. The solver for each test contract is
stated in the script and in the report.

On Windows without a C compiler, `halmos` fails to install because its dependency `safe-pysha3`
has no binary wheel. `tools/windows-sha3-shim` is a pure-Python stand-in that was used for the
recorded run:

```sh
echo "safe-pysha3 @ file:///ABSOLUTE/PATH/TO/tools/windows-sha3-shim" > overrides.txt
uv tool install halmos==0.3.3 --overrides overrides.txt
```

The continuous-integration workflow in `.github/workflows/ci.yml` runs `forge fmt --check`,
`forge build`, `forge test` and `proofs/run.sh`. It has **not been executed**: the repository has
no remote. The recorded results come from a local Windows machine.

## Items that could not be confirmed

Marked `@custom:unverified` in the source:

| Item | Why |
|------|-----|
| `CoreUnits.evmToCoreWei` for negative `evmExtraWeiDecimals` | The documentation defines the field and its range and gives one worked example with a positive value. The multiplication for negative values follows from the definition; there is no worked example. |
| `CoreUnits.coreToEvmWei` for negative `evmExtraWeiDecimals` | The documentation does not state what HyperCore does with an amount that is not a whole number of EVM units. The function rounds down and reports the remainder. |

Confirmed from the documentation but not observed in operation:

- No action was ever submitted to HyperCore. "Confirmed" for an action means its encoding matches
  the documented table, not that HyperCore was seen to accept it.
- All 21 precompile addresses answered a read-only call on mainnet. For `0x811`
  (`borrowLendUserState`) the probed arguments returned an error, so its response layout is taken
  from the reference file only.
- Testnet was not probed.

The library deliberately encodes no scale for USD-denominated fields (`usd`, `ntl`,
`withdrawable`, `accountValue`, and so on) or for `Position.szi`, `SpotBalance.total` and
`Bbo.bid`/`ask`: the sources give their types and not their units.

## Limitations

- **Not audited.** No independent party has reviewed this code.
- **The interface can change.** HyperCore has added actions and precompiles over time. The library
  reflects the documentation on 2026-12-15. Action 14 does not exist in the documented table and
  is not implemented.
- **Proofs are about the compiled EVM bytecode under Halmos' model of the EVM**, with the solver,
  timeout and bounds stated per property. They do not cover HyperCore's behaviour, the compiler, or
  gas.
- **Not everything is proven.** In particular, for the reference vault the inflation loss bound,
  the unprofitability of the first-depositor attack and the no-dilution properties are fuzzed and
  were checked by an external brute-force computation, but the solver did not decide them.
  `isValidWirePx` is proven against a per-magnitude statement of the tick rule; that the result of
  `floorWirePx` is a valid price is only fuzzed, and a mutation check confirmed that the proven
  `floorWirePx` properties alone would not detect a `floorWirePx` that does nothing. See
  `proofs/PROPERTIES.md` and `docs/REVIEW.md`.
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
proofs/              run scripts, Halmos report, properties table, mutation report
docs/SOURCES.md      every source, with URL and date
docs/REVIEW.md       review findings and the changes they led to
tools/               Windows install shim for Halmos
```

## License and citation

MIT, see `LICENSE`. Citation metadata is in `CITATION.cff` (the author fields are placeholders).
