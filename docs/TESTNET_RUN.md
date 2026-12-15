# Testnet run of 2026-12-15

This file records what happened when the actions of this library were sent through CoreWriter on
HyperEVM **testnet** (chain id 998) on 2026-12-15, one transaction per action, and what HyperCore
testnet showed before and after each one.

**Testnet acceptance is evidence about mainnet, not proof.** Nothing was sent on mainnet.

The account, the transaction hashes and the block positions are withheld, and a few values are
substituted in the published payloads; see "What is withheld and what was substituted".

## Summary

There were two sessions on the same day. The first (steps 01 to 23) sent every action once or
more. The second (steps 24 to 35) looked for the reason why actions 15 and 17 had shown no
effect, and added order variants.

- 34 transactions were sent, all with EVM status 1, and every one carries a `RawAction` log from
  CoreWriter whose payload equals the output of the library encoder for the recorded parameters
  (checked offline by `test/unit/TestnetRunFixture.t.sol`, see "Emitted bytes").
- All 16 documented action ids were sent at least once.
- **Effect observed on HyperCore for 15 action ids**: 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15,
  16, 17.
- **No observable effect for 1 action id**: 8 (finalize EVM contract), sent from an account that
  is not a token deployer. For it the run shows that the bytes were emitted and nothing more.
- Actions 9, 15 and 17 each had attempts without an observable effect and attempts with one. For
  15 and 17 the difference is the amount, see "Second session".
- One step (18) failed before anything was sent.
- No step can be labelled "rejected by HyperCore": the read-backs used here do not expose a
  rejection or its reason for an action sent through CoreWriter. "No observable effect" covers
  both a rejection and an effect that these reads do not show.

## What is withheld and what was substituted

The account that sent these transactions is not published.

- **Withheld:** the account address, the 34 transaction hashes, block numbers and positions,
  HyperCore ledger hashes, order ids, nonces and exact times (the date and the order of the
  steps are kept). In `docs/testnet-run/` these fields read `withheld`, as do the raw outputs
  of the three precompiles whose response contains a timestamp or a block number.
- **Substituted, consistently, in parameters, read-backs and payload bytes:** the sending
  account by `0x1000000000000000000000000000000000000001`; the spot-send recipient, the API
  wallet and the builder by `0x1000...0002`, `0x1000...0003` and `0x1000...0004`; the five
  client order ids by 1 to 5; the order id in the cancel-by-oid payload by 1; the API wallet
  name by `example`, a name of the same length. The script defaults for the client order id and
  the API wallet name were changed to the same neutral values.
- **As emitted:** every other byte of every payload (action ids, amounts, prices, sizes, asset
  and outcome ids, flags, the vault and validator addresses).
- **Consequence for the byte check.** `test/unit/TestnetRunFixture.t.sol` compares the
  substituted payloads with the encoder output for the substituted arguments. The encoders are
  deterministic and treat an address or an id as opaque bytes, so this equality holds exactly
  when the equality for the real values held; the real one was checked before the substitution
  and is no longer reproducible from this repository. A reader cannot verify the transactions
  on a block explorer from what is published here.
- **Not a guarantee of anonymity.** CoreWriter logs on testnet are public. The date, the order
  of the actions and the amounts are published here, so someone who scans the logs of that day
  can find a sender with the same sequence.
- **Reproducing.** Anyone can repeat the run with an account of their own:
  `script/TestnetSubmit.s.sol` and `tools/testnet_step.py` (see `docs/TESTNET.md`). The redaction
  is done by `tools/testnet_redact.py`, which `tools/build_testnet_fixture.py` and the step
  driver apply.

## Method

- Script: `script/TestnetSubmit.s.sol`, entry point `only(uint256)`, one action id per run.
  `run()` (all actions in one run) was not used.
- Driver: `tools/testnet_step.py`. For each step it checks that the RPC reports chain id 998,
  takes a read-back with `tools/testnet_readback.py`, runs the script, reads the receipt and the
  `RawAction` log, waits, takes a second read-back, and writes
  `docs/testnet-run/<step>.json`. Those files hold the before and after read-backs, redacted as
  described above; the table below is a summary of them.
- Read-back: the read precompiles through `eth_call` and the public info API of testnet.
- Endpoints: `https://rpc.hyperliquid-testnet.xyz/evm`, `https://api.hyperliquid-testnet.xyz/info`.
- Account: a testnet account funded for this run (address withheld; it appears as
  `0x1000000000000000000000000000000000000001`). Before the run: spot USDC 477.534217, spot HYPE 0.039762, no perp balance, no orders, no
  staking, no vault equity, account mode `unifiedAccount`.
- Gas: 0.01 HYPE was moved from the HyperCore spot balance to HyperEVM with an ordinary signed
  exchange action (not through this library) before the first step.
- Units checked against testnet metadata before sending: USD amounts have 6 decimals; USDC
  (token 0) and HYPE (token 1105 on testnet) have 8 wei decimals on HyperCore; perp index 0 is SOL
  with 2 size decimals; the minimum order value is 10 USD.

## Results of the first session

The parameters are the `HV_*` environment values of the step, with the substitutions described
above; anything not listed was the script default. "Sent" is whether a transaction was sent. "Log" is whether the receipt contains the `RawAction` log of CoreWriter.

| Step | Action | Parameters | Sent | Log | Before | After | Verdict |
|------|--------|------------|------|-----|--------|-------|---------|
| 01 | 16 set abstraction | `HV_ABSTRACTION=0` | yes | yes | userAbstraction: `unifiedAccount` | userAbstraction: `disabled` | **Effect observed** |
| 02 | 7 USD class transfer | `HV_CLASS_TO_PERP=true`, `HV_CLASS_TRANSFER_USD=50000000` | yes | yes | spot USDC 477.534217; perp account value 0 | ledger `accountClassTransfer` 50.0 toPerp; spot USDC 427.534217; perp account value 50.0 | **Effect observed** |
| 03 | 13 send asset | `HV_SEND_ASSET_WEI=100000000` | yes | yes | spot USDC 427.534217; perp 50.0 | ledger `send` of 1.0 USDC from the perp dex to spot, destination the account itself; spot USDC 428.534217; perp 49.0 | **Effect observed** |
| 04 | 6 spot send | `HV_RECIPIENT=0x1000000000000000000000000000000000000002`, `HV_SPOT_SEND_WEI=200000000`, `HV_SPOT_TOKEN=0` | yes | yes | spot USDC 428.534217 | ledger `spotTransfer` of 2.0 USDC to the recipient with a fee of 1.0 USDC; spot USDC 425.534217 | **Effect observed** |
| 05 | 1 limit order | `HV_CLOID=1`, `HV_LIMIT_PX_WIRE=3000000000`, `HV_PERP=0`, `HV_SZ_WIRE=40000000` | yes | yes | no open orders | open order SOL buy 0.4 at 30.0 with the client order id of the payload | **Effect observed** |
| 06 | 1 limit order | `HV_CLOID=2`, `HV_LIMIT_PX_WIRE=3100000000`, `HV_PERP=0`, `HV_SZ_WIRE=40000000` | yes | yes | one open order | second open order SOL buy 0.4 at 31.0 | **Effect observed** |
| 07 | 11 cancel by cloid | `HV_CLOID=1`, `HV_PERP=0` | yes | yes | two open orders | the first order shown as canceled; one open order left | **Effect observed** |
| 08 | 10 cancel by oid | `HV_CANCEL_OID=1`, `HV_PERP=0` | yes | yes | one open order | the second order shown as canceled; no open orders | **Effect observed** |
| 09 | 2 vault transfer | `HV_VAULT=0xa15099a30bbf2e68942d6f4c43d70d04faeab0a0`, `HV_VAULT_USD=5000000` | yes | yes | no vault equity; perp 49.0 | ledger `vaultDeposit` 5.0; vault equity 5.0, locked for four days; perp 44.0 | **Effect observed** |
| 10 | 4 staking deposit | `HV_STAKE_WEI=2000000` | yes | yes | spot HYPE 0.029762; staking balance 0 | ledger `cStakingTransfer` 0.02 HYPE (deposit); undelegated staking balance 0.02; spot HYPE 0.009762 | **Effect observed** |
| 11 | 3 token delegate | `HV_DELEGATE_WEI=1000000`, `HV_VALIDATOR=0x946bf3135c7d15e4462b510f74b6e304aabb5b21` | yes | yes | delegated 0; undelegated 0.02 | delegation of 0.01 HYPE to the validator; undelegated 0.01 | **Effect observed** |
| 12 | 5 staking withdraw | `HV_UNSTAKE_WEI=500000` | yes | yes | undelegated 0.01; no pending withdrawal | staking history: withdrawal 0.005 `initiated`; undelegated 0.005; one pending withdrawal of 0.005 (finalized later: 0.005 HYPE back in spot) | **Effect observed** |
| 13 | 9 add API wallet | `HV_API_WALLET=0x1000000000000000000000000000000000000002`, `HV_API_WALLET_NAME=example` | yes | yes | no API wallets | no API wallets | **No observable effect** |
| 14 | 12 approve builder fee | `HV_BUILDER=0x1000000000000000000000000000000000000004`, `HV_BUILDER_FEE_RATE=1` | yes | yes | maxBuilderFee for the builder: 0 | maxBuilderFee for the builder: 1 | **Effect observed** |
| 15 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=100000000` | yes | yes | spot USDC 425.534217; `0x811` returns an error | unchanged; `0x811` still returns an error | **No observable effect** |
| 16 | 8 finalize EVM contract | `HV_FINALIZE_NONCE=0`, `HV_FINALIZE_TOKEN=0` | yes | yes | (nothing specific to read) | nothing changed in the read-back | **No observable effect** |
| 17 | 9 add API wallet | `HV_API_WALLET=0x1000000000000000000000000000000000000003`, `HV_API_WALLET_NAME=example` | yes | yes | no API wallets | API wallet `example` listed with the address of the payload and an expiry about 90 days later | **Effect observed** |
| 18 | 17 outcome operation | `HV_OUTCOME=29066`, `HV_OUTCOME_WEI=100000000` | no | no | - | - | **Failed: not sent** |
| 19 | 17 outcome operation | `HV_OUTCOME=29114`, `HV_OUTCOME_WEI=100000000` | yes | yes | spot USDC 425.534217, HYPE 0.014762; no other balance | unchanged: no new balance, no ledger entry | **No observable effect** |
| 20 | 3 token delegate | `HV_DELEGATE_WEI=1000000`, `HV_IS_UNDELEGATE=true`, `HV_VALIDATOR=0x946bf3135c7d15e4462b510f74b6e304aabb5b21` | yes | yes | delegated 0.01; undelegated 0.005 | staking history: undelegation of 0.01 from the validator; delegated 0; undelegated 0.015 | **Effect observed** |
| 21 | 5 staking withdraw | `HV_UNSTAKE_WEI=1500000` | yes | yes | undelegated 0.015; no pending withdrawal | staking history: withdrawal 0.015 `initiated`; undelegated 0; one pending withdrawal (finalized about five minutes later: 0.015 HYPE back in spot) | **Effect observed** |
| 22 | 7 USD class transfer | `HV_CLASS_TO_PERP=false`, `HV_CLASS_TRANSFER_USD=44000000` | yes | yes | spot USDC 425.534217; perp 44.0 | ledger `accountClassTransfer` 44.0 toPerp false; spot USDC 469.534217; perp 0 | **Effect observed** |
| 23 | 16 set abstraction | `HV_ABSTRACTION=1` | yes | yes | userAbstraction: `disabled` | userAbstraction: `unifiedAccount` | **Effect observed** |

Notes on single steps:

- **Step 04.** The fee of 1.0 USDC was charged by HyperCore, presumably because the recipient
  had no HyperCore account before (the reason is an inference; the ledger entry shows the fee
  only).
- **Steps 05 to 08.** The orders rested at 30.0 and 31.0 with SOL near 55 and were cancelled
  unfilled, one by client order id and one by the order id that HyperCore assigned.
- **Step 12.** A few fields of the "after" read-back of this step hold network errors instead of
  values (the connection dropped during the read). The staking history entry and the staking
  summary were read and are the evidence used.
- **Step 13 and step 17 (action 9).** The first attempt named an address that already had a
  HyperCore balance (the recipient of step 04); nothing changed. The second attempt named an
  unused address and the wallet was listed. That an address with a HyperCore account is not
  accepted as API wallet is an inference from these two attempts, not something a read-back
  states.
- **Step 15 (action 15, supply of 1 USDC).** No balance changed and precompile `0x811` still
  returned an error for the account. The account was in mode `disabled` at the time. The second
  session shows that the mode is not the reason: the same amount had no effect in mode
  `unifiedAccount` either (step 30), while 2 USDC had one (step 24).
- **Step 16 (action 8).** Sent from an account that is not the deployer of the token, with nonce
  0. Only a deployer can finalize, so no effect was expected, and none was seen. This step
  exercises the encoding only.
- **Step 18 (action 17).** The script failed five times before broadcasting (the machine had lost
  its network connection: DNS error). No transaction exists. The outcome named in that step
  expired in the meantime.
- **Step 19 (action 17, split of outcome 29114, amount 100000000).** The transaction and its log
  exist. Spot balances were unchanged and no ledger entry appeared. The second session shows
  that 100000000 is 1000 shares in the unit that had an effect (step 26), which would have cost
  more USDC than the account held.

## Second session: actions 15 and 17, order variants

### What was read before sending anything

- Documentation (`docs/SOURCES.md`, D2): action 15 is `(operation, token, wei)`, and "if `wei` is
  0 then maximally apply the operation"; action 17 is `(operation, question, outcome, wei)`,
  "`wei` must be a multiple of size", and for the merge operations 0 means the maximal amount.
  The pages read give no unit for `wei` of an outcome, no minimum for either action and no
  account-mode condition.
- Which reads expose the state. Borrow-lend: info request `borrowLendUserState`, ledger entries
  of type `borrowLend` in `userNonFundingLedgerUpdates`, and precompile `0x811`. Outcomes: the
  two sides appear as spot balances named `+<10 * outcome + side>` in `spotClearinghouseState`
  (seen on accounts that trade outcome markets); no ledger entry type for split or merge was
  found. The first session did not read `borrowLendUserState`; it did read the spot balances
  and the ledger.
- Payloads of other senders in `test/fixtures/corewriter-logs-testnet.json`: one testnet sender
  sent a supply of 91000000 of token 0 and, in later blocks, supplies of 200000000. Its ledger
  has no entry for the first and `borrowLend` supply 2.0 entries at the times of the later ones.
  The same sender sent splits of outcome 10218 with amount 100000.

### Steps

| Step | Action | Parameters | Sent | Log | Before | After | Verdict |
|------|--------|------------|------|-----|--------|-------|---------|
| 24 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=200000000` | yes | yes | no borrow-lend state; spot USDC 469.534217; `0x811` returns an error | ledger `borrowLend` supply 2.0; `borrowLendUserState` supply 2.0; spot USDC 467.534217; `0x811` answers with supply basis 200000000 | **Effect observed** |
| 25 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_WEI=100000000` | yes | yes | spot USDC 467.534217; no outcome balance | unchanged | **No observable effect** |
| 26 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_WEI=100000` | yes | yes | spot USDC 467.534217; no outcome balance | spot balances `+102180` 1.0 and `+102181` 1.0; spot USDC 466.534217 | **Effect observed** |
| 27 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_WEI=100` | yes | yes | `+102180` 1.0, `+102181` 1.0; spot USDC 466.534217 | unchanged | **No observable effect** |
| 28 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=100000000` | yes | yes | supply 2.0; spot USDC 466.534217 | ledger `borrowLend` supply 1.0; supply 3.0; spot USDC 465.534217 | **Effect observed** |
| 29 | 15 borrow-lend | `HV_LEND_OP=1`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=0` | yes | yes | supply 3.00000026 | ledger `borrowLend` withdraw 3.00000027 (interest 0.00000027); supply 0; spot USDC 468.53421727; `0x811` answers with four zero words | **Effect observed** |
| 30 | 15 borrow-lend | `HV_LEND_OP=0`, `HV_LEND_TOKEN=0`, `HV_LEND_WEI=100000000` | yes | yes | supply 0; spot USDC 468.53421727 | unchanged | **No observable effect** |
| 31 | 17 outcome operation | `HV_OUTCOME=10218`, `HV_OUTCOME_OP=1`, `HV_OUTCOME_WEI=0` | yes | yes | `+102180` 1.0, `+102181` 1.0; spot USDC 468.53421727 | both outcome balances gone; spot USDC 469.53351727 (0.9993 more) | **Effect observed** |
| 32 | 1 limit order | `HV_CLOID=3`, `HV_LIMIT_PX_WIRE=3000000000`, `HV_PERP=0`, `HV_SZ_WIRE=40000000`, `HV_TIF=0` | yes | yes | no open orders | open order SOL buy 0.4 at 30.0 with time in force `Alo` and the client order id of the payload | **Effect observed** |
| 33 | 11 cancel by cloid | `HV_CLOID=3`, `HV_PERP=0` | yes | yes | one open order | that order shown as canceled; no open orders | **Effect observed** |
| 34 | 1 limit order | `HV_CLOID=4`, `HV_LIMIT_PX_WIRE=5800000000`, `HV_PERP=0`, `HV_SZ_WIRE=20000000`, `HV_TIF=2` | yes | yes | no position | the order, time in force `Ioc`, shown as filled; position SOL 0.2 | **Effect observed** |
| 35 | 1 limit order | `HV_CLOID=5`, `HV_IS_BUY=false`, `HV_LIMIT_PX_WIRE=5200000000`, `HV_PERP=0`, `HV_REDUCE_ONLY=true`, `HV_SZ_WIRE=20000000`, `HV_TIF=2` | yes | yes | position SOL 0.2 | the order, sell, `Ioc`, reduceOnly true, shown as filled; no position | **Effect observed** |

The account was in mode `unifiedAccount` during the whole second session.

### Action 15 (borrow-lend): what the steps show

- **Unit.** `wei` has the 8 decimals of the token on HyperCore: 200000000 supplied 2.0 USDC.
- **Supply and withdraw work.** A supply of 2.0 USDC (step 24), a further supply of 1.0 (step
  28) and a withdrawal with `wei` 0, which returned the whole 3.00000027 including interest
  (step 29), each changed the ledger, the `borrowLendUserState` and the spot balance.
- **A supply of 1.0 USDC into an empty position had no observable effect, twice**: in mode
  `disabled` (step 15) and in mode `unifiedAccount` (step 30). The same amount was accepted when
  the account already had 2.0 supplied (step 28). The other sender's 0.91 into an empty position
  left no ledger entry either, and its 2.0 did.
- **What this supports and what it does not.** The account mode is not the reason. The
  observations fit a lower bound on the supplied balance that results from the action,
  somewhere above 1.0 and at most 2.0 USDC. The sources read here state no such rule, its exact
  value was not searched for, and nothing in the public reads says why an action was dropped.
  Tokens other than USDC, and borrowing, were not tried.
- **Precompile `0x811`.** It returned an error before the first supply and a well-formed
  response of four words after it: supply basis 200000000 and value 199999999 after step 24,
  four zero words after the full withdrawal. This is the first successful response of `0x811`
  seen while building this library; a mainnet account with a supply answers too
  (`docs/precompile-probe-0x811-success-2026-12-15.txt`). The precompile answers only for a user
  that has, or has had, state for the token. The library decoder accepts the observed responses
  (`test/unit/BorrowLendUserStateObserved.t.sol`).

### Action 17 (outcome operation): what the steps show

- **Unit.** A split with `wei` 100000 debited 1.0 USDC and credited 1.0 of each side of outcome
  10218 (step 26). For this outcome 100000 `wei` is one share. The documentation read here does
  not state this unit, and other outcomes were not tried.
- **Why the earlier splits showed nothing.** 100000000 is 1000 shares in that unit, more USDC
  than the account held (steps 19 and 25). That the missing balance is the reason is the
  reading that fits; no read states it.
- **Multiple of size.** A split with `wei` 100, a thousandth of a share, had no observable
  effect (step 27), as the documentation says of amounts that are not a multiple of the size.
- **Merge.** A merge with `wei` 0 removed both balances and returned 0.9993 USDC (step 31),
  0.0007 less than the 1.0 paid for the split. The reason for the difference was not
  established.
- **Not sent:** `MergeQuestion` and `NegateOutcome`; a split or merge on any other outcome.

### Order variants (action 1)

- `Alo`: a resting buy was shown with time in force `Alo` (step 32) and cancelled by client
  order id (step 33).
- `Ioc`, filled: a buy of 0.2 SOL with a limit above the market was shown as filled and opened a
  position of 0.2 (step 34).
- `reduceOnly` with `Ioc`, sell side: a reduce-only sell of 0.2 with a limit below the market was
  shown with `reduceOnly` true and as filled, and closed the position (step 35).
- Not sent: an `Ioc` order that does not fill, a reduce-only order without a position, trigger
  orders (the action has none), spot or builder-deployed markets.

### Vault withdrawal (action 2)

Not sent. The deposit of step 09 is locked until 2026-12-19, after
the date of this record. Action 2 is therefore observed as a deposit only.

## Emitted bytes

`test/fixtures/testnet-run-2026-12-15.json` holds the `RawAction` payload of each of the 34
transactions, with the substitutions described above (built from the step files by
`tools/build_testnet_fixture.py`). `test/unit/TestnetRunFixture.t.sol` encodes each action with
`CoreActionCodec` from the parameters in the table and requires equal bytes. It runs offline as
part of `forge test` and passed for all 34.

This shows that the contract path (encoder, sender library, CoreWriter) emitted exactly the
encoder output. It does not show acceptance; only the "After" column does.

## What the run does and does not show

- For ids 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16 and 17, an action encoded and sent by
  this library changed HyperCore testnet state in the way the action describes, for the parameter
  values used. A few parameter sets per id were tried, not the range of the encoders.
- Directions and variants seen with an effect: action 1 as `Gtc`, `Alo` and `Ioc`, buy and sell,
  with and without `reduceOnly`; action 3 as delegate and undelegate; action 7 in both
  directions; action 15 as supply and as withdraw of the maximum; action 16 for the modes
  `disabled` and `unifiedAccount`; action 17 as split and as merge of the maximum; action 5
  twice.
- Not seen with an effect: action 2 as a withdrawal (locked), action 8 at all (needs a token
  deployer), action 16 for `PortfolioMargin` (not sent), action 17 as `MergeQuestion` or
  `NegateOutcome` (not sent), action 15 with a non-zero withdrawal amount (not sent).
- For id 8 there is no evidence of acceptance from this run.
- Amount units: the observed changes match 6 decimals for the USD amounts of actions 2 and 7,
  8 decimals for the wei amounts of actions 3, 4, 5, 6, 13 and 15 (HYPE and USDC), and 100000
  wei per share for the one outcome tried with action 17.
- Testnet acceptance is evidence about mainnet, not proof.

## State of the account after the run

Read on 2026-12-15 after the last step (`docs/testnet-run/99-final-readback.json`):

| Item | State |
|------|-------|
| Account mode | `unifiedAccount`, as before the run (step 23). |
| Open orders, perp positions | None. |
| Perp balance | 0, as before the run (step 22). |
| Staking | Nothing delegated, nothing pending; all 0.02 HYPE staked in step 10 is back in spot (steps 20, 21). |
| Borrow-lend | Nothing supplied (step 29). |
| Outcome balances | None (step 31). |
| Spot USDC | 469.52677627. Lower than before by about 8.0074: 5.0 in the vault, 2.0 sent in step 04, 1.0 fee of step 04, 0.0007 between split and merge, about 0.0067 for the round trip of steps 34 and 35, less 0.00000027 interest received. |
| Spot HYPE | 0.029762. Lower than before by the 0.01 moved to HyperEVM for gas. |
| HyperEVM HYPE | About 0.0098 left of the 0.01. |

Left on the account, not restored:

- **Vault deposit**: about 5.0 USDC in vault `0xa15099a30bbf2e68942d6f4c43d70d04faeab0a0`,
  locked until 2026-12-19. It could not be withdrawn during the run.
- **API wallet approval**: `example`, for an address generated for this run whose key was not
  kept (address withheld), valid for about 90 days.
- **Builder fee approval**: maximum fee rate 1 (the smallest unit of the field) for a builder
  address taken from public testnet logs (withheld).
- **2.0 USDC** at an address generated for this run whose key was not kept (withheld); and the
  1.0 USDC fee.

## Reproducing

See `docs/TESTNET.md` for the harness and its key handling. The offline part needs no key:

```sh
forge test --match-contract TestnetRunFixtureTest
```
