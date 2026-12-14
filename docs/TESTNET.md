# Testnet submission harness

**Status: written, never run.** No transaction has been sent with this harness or with any other
part of this repository. This file describes what the harness does and what running it would and
would not show.

## What it is

- `script/TestnetSubmit.s.sol`: a Foundry script that sends each of the 16 documented CoreWriter
  actions once, with dust sizes, from one account on HyperEVM testnet (chain id 998). It refuses
  to run on any other chain.
- `tools/testnet_readback.py`: a read-only tool that prints the HyperCore state of an account
  (read precompiles through `eth_call`, and the public info API). Run it before and after the
  script and compare the two outputs.

## Key handling

The script reads the private key from the environment variable `HV_TESTNET_PRIVATE_KEY` and from
nowhere else. It does not log it. Do not store the key in a file inside the repository. Use an
account that holds testnet funds only.

## What the account needs

The sender is the HyperCore account that acts, so it must exist on HyperCore testnet (an account
exists once it has received a deposit or a transfer on HyperCore) and hold:

| For | Needs |
|-----|-------|
| Gas on HyperEVM testnet | Testnet HYPE on the EVM side. |
| Actions 1, 10, 11 (order, cancels) | Testnet USDC as perp margin; the order rests at a price far from the market and is cancelled. |
| Actions 2, 7, 13 (vault transfer, class transfer, send asset) | Testnet USDC in the perp account; a vault address (`HV_VAULT`). |
| Action 6 (spot send) | USDC in the spot account (action 7 moves some there); a recipient (`HV_RECIPIENT`). |
| Actions 3, 4, 5 (staking) | Testnet HYPE in the HyperCore spot account; a validator address (`HV_VALIDATOR`). |
| Action 9, 12 | An address to register as API wallet (`HV_API_WALLET`); a builder address (`HV_BUILDER`). |
| Action 15 (borrow-lend supply) | A token that has a reserve on testnet. |
| Action 16 (abstraction) | Nothing; note that it changes the mode of the account. |
| Action 17 (outcome) | An open outcome market and its quote token. |
| Action 8 (finalize EVM contract) | Only a token deployer can do this. From any other account the action is expected to be rejected; it is sent to exercise the encoding only. |

All amounts and indices have defaults and an `HV_*` environment override, listed in the script.
The defaults assume 6 decimals for USD amounts and 8 decimals for HYPE and USDC wei on
HyperCore. Check them against the testnet metadata before running.

## Running

```sh
python tools/testnet_readback.py <account> > before.json
forge script script/TestnetSubmit.s.sol --rpc-url https://rpc.hyperliquid-testnet.xyz/evm \
    --broadcast --slow --sig "run()"
python tools/testnet_readback.py <account> > after.json
```

`--sig "only(uint256)" <id>` sends one action. Action 10 (cancel by order id) needs the order id
that HyperCore assigned, which appears in the read-back output (`openOrders`); set
`HV_CANCEL_OID` and send it in a second run.

## What a run would show

- A `RawAction` log per call shows that the bytes were submitted. It does not show acceptance.
- Acceptance is shown only by a change of HyperCore state between the two read-backs that matches
  the action (an open order, a ledger entry, a changed balance, a delegation, an approved
  builder fee, and so on).
- An action that leaves no visible change was either rejected or has no effect visible through
  these reads; the harness cannot tell the two apart.
- Testnet behaviour is evidence about mainnet, not proof of it.
