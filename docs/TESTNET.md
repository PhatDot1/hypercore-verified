# Testnet harness

The harness sends CoreWriter actions with this library on HyperEVM testnet (chain id 998) and
records HyperCore state before and after. Results: [`TESTNET_RUN.md`](TESTNET_RUN.md) (default
dex, 34 transactions), [`BUILDER_DEX.md`](BUILDER_DEX.md) (builder-deployed dexes, 32
transactions) and [`CONTRACT_SENDER.md`](CONTRACT_SENDER.md) (a contract as the account, 36
transactions). Nothing was sent on mainnet.

## Parts

- `script/TestnetSubmit.s.sol`: a Foundry script. `only(uint256)` sends one action by its id;
  `run()` sends all 16 in sequence. It refuses any chain other than 998.
- `tools/testnet_readback.py`: prints the HyperCore state of an account (read precompiles
  through `eth_call`, and the public info API). Read-only. With `HV_READ_DEX` and
  `HV_READ_DEX_INDEX` it also reads a builder-deployed dex.
- `tools/testnet_step.py`: sends one action with a read-back before and after and writes
  `docs/testnet-run/<label>.json`. It refuses any chain other than 998 and does not handle the
  key.
- `tools/testnet_redact.py`: removes transaction hashes, block positions, order ids, nonces and
  times from a record and replaces the addresses and ids listed in a private map file (named by
  `HV_REDACT_MAP`, kept outside the repository) by placeholders. The step driver and
  `tools/build_testnet_fixture.py` apply it. Without a map nothing is substituted and the tools
  report the record as not fully redacted.
- `tools/testnet_contract_step.py`: deploys `src/examples/ExampleCoreAccount.sol` or sends one
  call to a deployed instance, with the contract's own `snapshot` and a read-back before and
  after, and writes the record. It signs with the key of the environment variable, on chain id
  998 only.
- `tools/builder_dex_probe.py`: read-only comparison of the precompiles with the info API for
  markets of builder-deployed dexes, on mainnet or testnet.

## Key

The script and `tools/testnet_contract_step.py` read the private key from the environment
variable `HV_TESTNET_PRIVATE_KEY` and from nowhere else, and do not log it. Keep the key out of the repository. Use an account that
holds testnet funds only.

## What the account needs

The sender is the HyperCore account that acts. It must exist on HyperCore testnet (an account
exists once it has received a deposit or a transfer) and hold:

| For | Needs |
|-----|-------|
| Gas | Testnet HYPE on HyperEVM. |
| Actions 1, 10, 11 (order, cancels) | Testnet USDC as perp margin. The default order rests far from the market. |
| Actions 2, 7, 13 (vault transfer, class transfer, send asset) | Testnet USDC in the perp account; a vault address (`HV_VAULT`). |
| Action 6 (spot send) | USDC in the spot account; a recipient (`HV_RECIPIENT`). |
| Actions 3, 4, 5 (staking) | Testnet HYPE in the HyperCore spot account; a validator address (`HV_VALIDATOR`). |
| Actions 9, 12 | An unused address to register as API wallet (`HV_API_WALLET`); a builder address (`HV_BUILDER`). |
| Action 15 (borrow-lend) | A token that has a reserve on testnet. The default supply is 2.0 USDC; 1.0 USDC into an empty position has no effect. |
| Action 16 (abstraction) | Nothing. It changes the mode of the account. |
| Action 17 (outcome) | An open outcome market (`HV_OUTCOME`, from the info request `outcomeMeta`) and its quote token in the spot balance. The default is one share, 100,000 wei. |
| Action 8 (finalize EVM contract) | A token deployer. From any other account the action has no effect. |
| Builder-deployed markets | USDC in the perp balance of that dex, or account mode `unifiedAccount` (`BUILDER_DEX.md`). |

Each amount and index has a default and an `HV_*` environment override, listed in the script.
The defaults assume 6 decimals for USD amounts and 8 decimals for HYPE and USDC wei on
HyperCore. Dex indexes, token indexes and prices on testnet change; read the metadata first.

## Running

```sh
export HV_TESTNET_PRIVATE_KEY=...          # testnet account only
python tools/testnet_readback.py <account> > before.json
forge script script/TestnetSubmit.s.sol --rpc-url https://rpc.hyperliquid-testnet.xyz/evm \
    --broadcast --slow --sig "only(uint256)" 7
python tools/testnet_readback.py <account> > after.json
```

Action 10 (cancel by order id) needs the order id that HyperCore assigned, which the read-back
shows under `openOrders`; pass it as `HV_CANCEL_OID`.

One step with the driver (the start time in milliseconds limits the history lists of the
read-back):

```sh
HV_CLASS_TRANSFER_USD=50000000 HV_CLASS_TO_PERP=true \
    python tools/testnet_step.py 02-a07-class-transfer-to-perp 7 <account> <since ms> [builder]
```

Directions and variants: `HV_VAULT_IS_DEPOSIT`, `HV_IS_UNDELEGATE`, `HV_CLASS_TO_PERP`,
`HV_LEND_OP`, `HV_OUTCOME_OP`, `HV_ABSTRACTION`, `HV_TIF`, `HV_IS_BUY`, `HV_REDUCE_ONLY`,
`HV_SEND_ASSET_SOURCE_DEX`, `HV_SEND_ASSET_DEST_DEX`, `HV_SEND_ASSET_TOKEN`.

## Reading a result

- A `RawAction` log shows that the bytes were submitted. It does not show acceptance.
- Acceptance is a change of HyperCore state between the two read-backs that matches the action.
- An action that changes nothing was refused or has no effect visible through these reads. For
  orders the info API gives a status (`historicalOrders`); for other actions it gives nothing.
- Testnet acceptance is evidence about mainnet, not proof.
