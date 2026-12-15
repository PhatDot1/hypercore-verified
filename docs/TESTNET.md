# Testnet submission harness

**Status: run once, on testnet, on 2026-12-15**, one action per transaction with
`only(uint256)`; `run()` (all actions in one run) has not been used. The results, action by
action, are in [`TESTNET_RUN.md`](TESTNET_RUN.md): an effect on HyperCore testnet was observed for
15 of the 16 action ids, and none for id 8; for ids 15 and 17 the effect depends on the amount, as
recorded there. Nothing was sent on mainnet. This file
describes what the harness does and what a run does and does not show.

The account of the recorded run, its transaction hashes and its block positions are withheld.
The payload bytes published in `test/fixtures/testnet-run-2026-12-15.json` are as emitted except
for the substituted addresses and ids listed in `TESTNET_RUN.md`. To check the library against
the chain yourself, run `script/TestnetSubmit.s.sol` with an account of your own.

## What it is

- `script/TestnetSubmit.s.sol`: a Foundry script that sends each of the 16 documented CoreWriter
  actions once, with dust sizes, from one account on HyperEVM testnet (chain id 998). It refuses
  to run on any other chain.
- `tools/testnet_readback.py`: a read-only tool that prints the HyperCore state of an account
  (read precompiles through `eth_call`, and the public info API). Run it before and after the
  script and compare the two outputs.
- `tools/testnet_step.py`: the driver used for the recorded run. It sends one action, with a
  read-back before and after, and writes the evidence to `docs/testnet-run/<label>.json`. It
  refuses any chain other than 998 and does not handle the key (the script reads it from the
  environment).
- `tools/testnet_redact.py`: removes transaction hashes, block positions, order ids, nonces and
  times from a step record, and replaces addresses and ids listed in a private map file (named
  by the environment variable `HV_REDACT_MAP`, kept outside the repository) by placeholders.
  The driver applies it before writing a record, and `tools/build_testnet_fixture.py` applies it
  when it builds the fixture. Without a map nothing is substituted and the tools report the
  record as not fully redacted.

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
| Action 15 (borrow-lend) | A token that has a reserve on testnet. In the recorded run a first supply of 1.0 USDC had no observable effect and 2.0 USDC had one; the script default is 2.0. |
| Action 16 (abstraction) | Nothing; note that it changes the mode of the account. |
| Action 17 (outcome) | An open outcome market (`HV_OUTCOME`, from the info request `outcomeMeta`) and its quote token in the spot balance. In the recorded run 100000 `wei` was one share; the script default is one share. |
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

One step with the driver (the account and a start time in milliseconds select what the read-back
lists):

```sh
HV_CLASS_TRANSFER_USD=50000000 HV_CLASS_TO_PERP=true \
    python tools/testnet_step.py 02-a07-class-transfer-to-perp 7 <account> <since ms> [builder]
```

Directions and variants are chosen with `HV_VAULT_IS_DEPOSIT`, `HV_IS_UNDELEGATE`,
`HV_CLASS_TO_PERP`, `HV_LEND_OP`, `HV_OUTCOME_OP`, `HV_ABSTRACTION`, `HV_TIF`,
`HV_IS_BUY`, `HV_REDUCE_ONLY`, `HV_SEND_ASSET_SOURCE_DEX` and `HV_SEND_ASSET_DEST_DEX`; all are
listed in the script.

## What a run shows

- A `RawAction` log per call shows that the bytes were submitted. It does not show acceptance.
- Acceptance is shown only by a change of HyperCore state between the two read-backs that matches
  the action (an open order, a ledger entry, a changed balance, a delegation, an approved
  builder fee, and so on).
- An action that leaves no visible change was either rejected or has no effect visible through
  these reads; the harness cannot tell the two apart.
- Testnet acceptance is evidence about mainnet, not proof.
