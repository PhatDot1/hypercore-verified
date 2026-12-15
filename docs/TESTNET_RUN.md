# Testnet run on the default dex

Every documented CoreWriter action, sent with this library on HyperEVM testnet (chain id 998) on
2026-12-15, one action per transaction, with a read-back of HyperCore state before and after.
The session on builder-deployed perp dexes is in [`BUILDER_DEX.md`](BUILDER_DEX.md).

Nothing was sent on mainnet. Testnet acceptance is evidence about mainnet, not proof.

## Results

- 34 transactions, all with EVM status 1. The `RawAction` payload of each equals the encoder
  output for the parameters of the step (`test/unit/TestnetRunFixture.t.sol`).
- All 16 action ids were sent. A HyperCore effect was observed for 15: ids 1, 2, 3, 4, 5, 6, 7,
  9, 10, 11, 12, 13, 15, 16 and 17.
- No effect for id 8 (finalize EVM contract). The sender is not a token deployer.
- "No effect" means that no read changed. The reads do not distinguish a refusal from an effect
  they do not show, and expose no reason.

Rules the steps establish, for the values tried:

| Rule | Steps |
|------|-------|
| USD amounts of actions 2 and 7 have 6 decimals. Wei amounts of actions 3, 4, 5, 6, 13 and 15 have the 8 decimals of HYPE and USDC on HyperCore. | 02 to 04, 09 to 12, 24 |
| Action 15: a supply that leaves the supplied balance below a threshold between 1 and 2 USDC has no effect. 1.0 USDC into an empty position has no effect in mode `disabled` and in mode `unifiedAccount`; 2.0 USDC has one; 1.0 USDC added to 2.0 has one. | 15, 24, 28, 30 |
| Action 15: a withdrawal with `wei` 0 returns the whole balance with interest. | 29 |
| Precompile `0x811` fails for a user without borrow-lend state for the token and returns four words once the user has, or has had, such state. | 15, 24, 29 |
| Action 17: outcome amounts are 100,000 wei per share (outcome 10218). A split of one share debits 1.0 USDC and credits 1.0 of each side. | 26 |
| Action 17: a split of more shares than the USDC balance pays for has no effect. An amount that is not a whole share has no effect. | 19, 25, 27 |
| Action 17: a merge with `wei` 0 merges the maximum. It returned 0.9993 USDC per share. | 31 |
| Action 9: an address that already has a HyperCore balance is not added as API wallet. An unused address is. | 13, 17 |
| Action 6: a spot send to an address without a HyperCore account costs a fee of 1.0 USDC. | 04 |
| Action 1: `Gtc` and `Alo` orders rest with the encoded price, size and client order id; an `Ioc` order fills; a reduce-only `Ioc` sell closes the position. | 05, 06, 32, 34, 35 |

The threshold of action 15, the reason for the 0.0007 USDC difference between split and merge,
and the reason for any "no effect" are not known.

## Steps

Parameters are the `HV_*` environment values of the step; anything not listed is the script
default. Perp index 0 is SOL on testnet (2 size decimals). The account mode is `disabled` from
step 01 to step 22 and `unifiedAccount` from step 23 on. Label 18 is unused.

| Step | Action | Parameters | Before | After | Result |
|------|--------|------------|--------|-------|--------|
| 01 | 16 set abstraction | `HV_ABSTRACTION=0` | userAbstraction: `unifiedAccount` | userAbstraction: `disabled` | effect |
| 02 | 7 USD class transfer | `HV_CLASS_TO_PERP=true`, `HV_CLASS_TRANSFER_USD=50000000` | spot USDC 477.534217; perp account value 0 | ledger `accountClassTransfer` 50.0 toPerp; spot USDC 427.534217; perp account value 50.0 | effect |
| 03 | 13 send asset | `HV_SEND_ASSET_WEI=100000000` | spot USDC 427.534217; perp 50.0 | ledger `send` of 1.0 USDC from the perp dex to spot, destination the account itself; spot USDC 428.534217; perp 49.0 | effect |
| 04 | 6 spot send | `HV_RECIPIENT=0x1000000000000000000000000000000000000002`, `HV_SPOT_SEND_WEI=200000000`, `HV_SPOT_TOKEN=0` | spot USDC 428.534217 | ledger `spotTransfer` of 2.0 USDC to the recipient with a fee of 1.0 USDC; spot USDC 425.534217 | effect |
| 05 | 1 limit order | `HV_CLOID=1`, `HV_LIMIT_PX_WIRE=3000000000`, `HV_PERP=0`, `HV_SZ_WIRE=40000000` | no open orders | open order SOL buy 0.4 at 30.0 with the client order id of the payload | effect |
| 06 | 1 limit order | `HV_CLOID=2`, `HV_LIMIT_PX_WIRE=3100000000`, `HV_PERP=0`, `HV_SZ_WIRE=40000000` | one open order | second open order SOL buy 0.4 at 31.0 | effect |
| 07 | 11 cancel by cloid | `HV_CLOID=1`, `HV_PERP=0` | two open orders | the first order shown as canceled; one open order left | effect |
| 08 | 10 cancel by oid | `HV_CANCEL_OID=1`, `HV_PERP=0` | one open order | the second order shown as canceled; no open orders | effect |
| 09 | 2 vault transfer | `HV_VAULT=0xa15099a30bbf2e68942d6f4c43d70d04faeab0a0`, `HV_VAULT_USD=5000000` | no vault equity; perp 49.0 | ledger `vaultDeposit` 5.0; vault equity 5.0, locked for four days; perp 44.0 | effect |
| 10 | 4 staking deposit | `HV_STAKE_WEI=2000000` | spot HYPE 0.029762; staking balance 0 | ledger `cStakingTransfer` 0.02 HYPE (deposit); undelegated staking balance 0.02; spot HYPE 0.009762 | effect |
| 11 | 3 token delegate | `HV_DELEGATE_WEI=1000000`, `HV_VALIDATOR=0x946bf3135c7d15e4462b510f74b6e304aabb5b21` | delegated 0; undelegated 0.02 | delegation of 0.01 HYPE to the validator; undelegated 0.01 | effect |
| 12 | 5 staking withdraw | `HV_UNSTAKE_WEI=500000` | undelegated 0.01; no pending withdrawal | staking history: withdrawal 0.005 `initiated`; undelegated 0.005; one pending withdrawal of 0.005 (finalized later: 0.005 HYPE back in spot) | effect |
| 13 | 9 add API wallet | `HV_API_WALLET=0x1000000000000000000000000000000000000002`, `HV_API_WALLET_NAME=example` | no API wallets | no API wallets | no effect |
| 14 | 12 approve builder fee | `HV_BUILDER=0x1000000000000000000000000000000000000004`, `HV_BUILDER_FEE_RATE=1` | maxBuilderFee for the builder: 0 | maxBuilderFee for the builder: 1 | effect |
| 15 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=100000000` | spot USDC 425.534217; `0x811` returns an error | unchanged; `0x811` still returns an error | no effect |
| 16 | 8 finalize EVM contract | `HV_FINALIZE_NONCE=0`, `HV_FINALIZE_TOKEN=0` | (nothing specific to read) | nothing changed in the read-back | no effect |
| 17 | 9 add API wallet | `HV_API_WALLET=0x1000000000000000000000000000000000000003`, `HV_API_WALLET_NAME=example` | no API wallets | API wallet `example` listed with the address of the payload and an expiry about 90 days later | effect |
| 19 | 17 outcome operation | `HV_OUTCOME=29114`, `HV_OUTCOME_WEI=100000000` | spot USDC 425.534217, HYPE 0.014762; no other balance | unchanged: no new balance, no ledger entry | no effect |
| 20 | 3 token delegate | `HV_DELEGATE_WEI=1000000`, `HV_IS_UNDELEGATE=true`, `HV_VALIDATOR=0x946bf3135c7d15e4462b510f74b6e304aabb5b21` | delegated 0.01; undelegated 0.005 | staking history: undelegation of 0.01 from the validator; delegated 0; undelegated 0.015 | effect |
| 21 | 5 staking withdraw | `HV_UNSTAKE_WEI=1500000` | undelegated 0.015; no pending withdrawal | staking history: withdrawal 0.015 `initiated`; undelegated 0; one pending withdrawal (finalized about five minutes later: 0.015 HYPE back in spot) | effect |
| 22 | 7 USD class transfer | `HV_CLASS_TO_PERP=false`, `HV_CLASS_TRANSFER_USD=44000000` | spot USDC 425.534217; perp 44.0 | ledger `accountClassTransfer` 44.0 toPerp false; spot USDC 469.534217; perp 0 | effect |
| 23 | 16 set abstraction | `HV_ABSTRACTION=1` | userAbstraction: `disabled` | userAbstraction: `unifiedAccount` | effect |
| 24 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=200000000` | no borrow-lend state; spot USDC 469.534217; `0x811` returns an error | ledger `borrowLend` supply 2.0; `borrowLendUserState` supply 2.0; spot USDC 467.534217; `0x811` answers with supply basis 200000000 | effect |
| 25 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_WEI=100000000` | spot USDC 467.534217; no outcome balance | unchanged | no effect |
| 26 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_WEI=100000` | spot USDC 467.534217; no outcome balance | spot balances `+102180` 1.0 and `+102181` 1.0; spot USDC 466.534217 | effect |
| 27 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_WEI=100` | `+102180` 1.0, `+102181` 1.0; spot USDC 466.534217 | unchanged | no effect |
| 28 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=100000000` | supply 2.0; spot USDC 466.534217 | ledger `borrowLend` supply 1.0; supply 3.0; spot USDC 465.534217 | effect |
| 29 | 15 borrow-lend | `HV_LEND_OP=1`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=0` | supply 3.00000026 | ledger `borrowLend` withdraw 3.00000027 (interest 0.00000027); supply 0; spot USDC 468.53421727; `0x811` answers with four zero words | effect |
| 30 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=100000000` | supply 0; spot USDC 468.53421727 | unchanged | no effect |
| 31 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_OP=1`, `HV_OUTCOME_WEI=0` | `+102180` 1.0, `+102181` 1.0; spot USDC 468.53421727 | both outcome balances gone; spot USDC 469.53351727 (0.9993 more) | effect |
| 32 | 1 limit order | `HV_CLOID=3`, `HV_LIMIT_PX_WIRE=3000000000`, `HV_PERP=0`, `HV_SZ_WIRE=40000000`, `HV_TIF=0` | no open orders | open order SOL buy 0.4 at 30.0 with time in force `Alo` and the client order id of the payload | effect |
| 33 | 11 cancel by cloid | `HV_CLOID=3`, `HV_PERP=0` | one open order | that order shown as canceled; no open orders | effect |
| 34 | 1 limit order | `HV_CLOID=4`, `HV_LIMIT_PX_WIRE=5800000000`, `HV_PERP=0`, `HV_SZ_WIRE=20000000`, `HV_TIF=2` | no position | the order, time in force `Ioc`, shown as filled; position SOL 0.2 | effect |
| 35 | 1 limit order | `HV_CLOID=5`, `HV_IS_BUY=false`, `HV_LIMIT_PX_WIRE=5200000000`, `HV_PERP=0`, `HV_REDUCE_ONLY=true`, `HV_SZ_WIRE=20000000`, `HV_TIF=2` | position SOL 0.2 | the order, sell, `Ioc`, reduceOnly true, shown as filled; no position | effect |

The after read-back of step 12 is incomplete; the staking history and the staking summary of
that step are the evidence.

## Not exercised

- Action 2 as a withdrawal. The deposit of step 09 is locked until 2026-12-19.
- Action 8 with effect. It needs a token deployer.
- Action 16 for `PortfolioMargin`. Action 17 as `MergeQuestion` or `NegateOutcome`, and on any
  other outcome. Action 15 with a non-zero withdrawal amount, with another token, and as a
  borrow.
- Action 1: an `Ioc` order that does not fill, a reduce-only order without a position, spot
  markets. Builder-deployed markets are in `BUILDER_DEX.md`.
- More than a few parameter sets per action.

## Withheld and substituted

- **Withheld:** the account address, the transaction hashes, block numbers and positions,
  HyperCore ledger hashes, order ids, nonces and exact times. In `docs/testnet-run/` these
  fields read `withheld`, as do the raw outputs of the three precompiles whose response holds a
  timestamp or a block number.
- **Substituted, consistently, in parameters, read-backs and payload bytes:** the sending
  account by `0x1000000000000000000000000000000000000001`; the spot-send recipient, the API
  wallet and the builder by `0x1000...0002`, `0x1000...0003` and `0x1000...0004`; the five
  client order ids by 1 to 5; the order id of the cancel-by-oid payload by 1; the API wallet
  name by `example`, a name of the same length.
- **As emitted:** every other byte of every payload.
- The byte check compares the substituted payloads with the encoder output for the substituted
  arguments. The encoders treat an address or an id as opaque bytes, so this equality holds
  exactly when the equality for the real values holds. The transactions cannot be looked up
  from this repository.
- CoreWriter logs on testnet are public. The date, the order of the actions and the amounts are
  published here; a scan of the logs of that day finds a sender with the same sequence.

## Method

- `script/TestnetSubmit.s.sol`, entry point `only(uint256)`, one action id per run.
- `tools/testnet_step.py` checks that the RPC reports chain id 998, takes a read-back with
  `tools/testnet_readback.py`, runs the script, reads the receipt and the `RawAction` log,
  waits, takes a second read-back and writes `docs/testnet-run/<step>.json`, redacted by
  `tools/testnet_redact.py`.
- Read-back: the read precompiles through `eth_call` and the public info API.
- Endpoints: `https://rpc.hyperliquid-testnet.xyz/evm`,
  `https://api.hyperliquid-testnet.xyz/info`.
- Account before the run: spot USDC 477.534217, spot HYPE 0.039762, no perp balance, no orders,
  no staking, no vault equity, mode `unifiedAccount`. 0.01 HYPE was moved to HyperEVM for gas
  with a signed exchange action.

## Account after the run

`docs/testnet-run/99-final-readback.json`:

| Item | State |
|------|-------|
| Account mode | `unifiedAccount` |
| Open orders, perp positions, perp balance | None |
| Staking, borrow-lend, outcome balances | None |
| Spot USDC | 469.52677627: lower by 5.0 in the vault, 2.0 sent and 1.0 fee in step 04, 0.0007 between split and merge, about 0.0067 for the round trip of steps 34 and 35, plus 0.00000027 interest |
| Spot HYPE | 0.029762 |
| Vault | About 5.0 USDC in vault `0xa15099a30bbf2e68942d6f4c43d70d04faeab0a0`, locked until 2026-12-19 |
| Approvals | API wallet `example` for an unused address, valid about 90 days; builder fee rate 1 for one builder address |

## Reproducing

`docs/TESTNET.md` describes the harness. The byte check needs no key:

```sh
forge test --match-contract TestnetRunFixtureTest
```
