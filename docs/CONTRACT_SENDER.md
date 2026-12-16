# A contract as the HyperCore account

What was observed on HyperEVM testnet (chain id 998) on 2026-12-16 (UTC) when the sender of
every CoreWriter action was a deployed contract, `src/examples/ExampleCoreAccount.sol`, and the
contract read its own HyperCore state through the precompiles. One contract, one session, 36
transactions, one or two parameter sets per rule. Nothing was sent on mainnet. Testnet
acceptance is evidence about mainnet, not proof.

Evidence levels are those of [`BUILDER_DEX.md`](BUILDER_DEX.md). "testnet contract tx" means:
observed after a transaction in which the contract called CoreWriter. Step labels (`c01` to
`c37`; there is no `c05`) name the records in `docs/testnet-run/`.

## Rules

### Account

| # | Rule | Evidence |
|---|------|----------|
| C1 | The HyperCore account is the address of the contract that calls CoreWriter. The `RawAction` log names the contract as sender, and the effects appear on the account of that address. | testnet contract tx, all steps |
| C2 | Before the address has received anything on HyperCore, `coreUserExists` (0x810) returns false, the other reads return zero balances and the default leverage of the market, and an action sent by the contract has no effect and is not applied later. | testnet contract tx c02, c03 (set abstraction sent before funding; mode still `default` after funding, c04) |
| C3 | A spot transfer to the address creates the account. The sender of the first transfer paid a fee of 1 USDC. | testnet API (transfer of 60 USDC from an externally owned account); c04 |
| C4 | A new contract account is in mode `default`, as a new externally owned account is. | testnet contract tx c04 |

### When a CoreWriter action becomes visible to a read

| # | Rule | Evidence |
|---|------|----------|
| C5 | A precompile read in the same transaction, after the CoreWriter call, returns the state from before the action. | testnet contract tx c07: class transfer of 5 USDC and a read in one transaction; the read returned the balances of before |
| C6 | A read in a later transaction returns the new state. | testnet contract tx c08, c13, c18 |
| C7 | Polled with `eth_call` at `latest` every 0.25 s, a class transfer was first visible when the head was the block of the transaction, and the position of a filled IOC order when the head was one block later. | testnet, one observation each (after c09 and c12) |
| C8 | `eth_call` with a past block tag returns current HyperCore state from the read precompiles, not the state at that block. | testnet read |

A contract cannot learn in the transaction that sends an action whether HyperCore applied it.
It reads the result in a later transaction, or an off-chain keeper reads it.

### Default dex

| # | Rule | Evidence |
|---|------|----------|
| C9 | Action 7 moves USDC between the spot balance and the default-dex perp balance of the contract, in both directions. | testnet contract tx c06, c07, c09 |
| C10 | A resting GTC order placed by the contract appears as open under the contract's address and is cancelled by action 11 with its client order id. | testnet contract tx c10, c11 |
| C11 | An IOC order fills; the position opens cross at leverage 20 on BTC and is readable by the contract with `position2`. A reduce-only IOC order closes it. | testnet contract tx c12, c13, c14 |

### Builder-deployed dexes

| # | Rule | Evidence |
|---|------|----------|
| C12 | In mode `default`, an order on a builder market with USDC in the default dex only is refused with `perpMarginRejected` (rule 9 of `BUILDER_DEX.md`). | testnet contract tx c15 |
| C13 | Action 13 from the contract to itself moves USDC from the default dex to the builder dex and from the builder dex to spot (rule 10). | testnet contract tx c16, c20 |
| C14 | With margin in the dex, an IOC order on a `strictIsolated` market fills and opens isolated at the maximum leverage of the market, 15 (rule 20). A reduce-only order closes it. | testnet contract tx c17, c19 |
| C15 | The contract reads its builder position with the perp index (asset id less 100000) and the margin of that dex with `accountMarginSummary(dex, self)` (rules 3 and 8). | testnet contract tx c18: `szi` 130 at perp index 600002, account value 13.97 on dex 60 |
| C16 | The contract sets its own mode with action 16. In `unifiedAccount` mode an order on the builder market fills with no transfer; the perp balances are moved to spot at the switch (rules 13 and 14). | testnet contract tx c21, c22, c23, c26 |
| C17 | Action 16 with the portfolio-margin code had no effect on this account. For an account below the thresholds the exchange API answers the same request with "Portfolio margin requires account value of $10000 or total volume of $5000000." | testnet contract tx c24; testnet API |
| C18 | A dex whose collateral token is not USDC takes margin in that token. With USDC in spot and none of the collateral token in the dex, an order is refused with `perpMarginRejected`. Action 13 with the collateral token moves it from spot to the dex and back; `accountMarginSummary(dex, self)` then shows it, and a resting order is accepted and cancelled. | testnet contract tx c29 to c33 (dex 152, collateral USDH, token 1452) |
| C19 | 56 of the 295 perp dexes listed on testnet on that day name a collateral token other than USDC. | testnet read (`perpDexs`, `meta`) |

`CoreActionCodec.encodeDexUsdcTransfer` is for USDC only. For another collateral token the
transfer is `encodeSendAsset(self, address(0), sourceDex, destinationDex, token, weiAmount)`
with the token's own wei decimals.

### Spot

| # | Rule | Evidence |
|---|------|----------|
| C20 | An IOC spot order from the contract fills; the balance arrives in the spot balance of the contract. | testnet contract tx c28 |
| C21 | A spot order priced too far from the reference price is refused with `oracleRejected`, as a perp order is (rule 23). Two sells at and just below the best bid of a thin market were refused. | testnet contract tx c34, c35 |
| C22 | Action 6 sends a spot token from the contract to another account. | testnet contract tx c27, c36, c37 |

### Deployment and block size

| # | Rule | Evidence |
|---|------|----------|
| C23 | The gas limit of the fast blocks was 3,000,000 on testnet and on mainnet. | testnet read; mainnet read |
| C24 | `ExampleCoreAccount` (7,460 bytes of code) deployed in a fast block with 1,665,278 gas. | testnet contract tx c01 |
| C25 | After the sending account enables large blocks with the exchange API action `evmUserModify` (`usingBigBlocks: true`), its next transaction is included in a block with gas limit 30,000,000; it waited about 110 s. After disabling, the next transaction was in a 3,000,000 block again. | testnet API; testnet contract tx c25, c26 |

Rule for deployment: a contract whose creation needs more than the fast-block gas limit is
deployed by an account that has enabled large blocks, and the account disables them afterwards,
because every transaction it sends meanwhile waits for a large block.

## Contract sender and externally owned sender

The session repeated, from a contract, the steps that `BUILDER_DEX.md` records for an
externally owned account. No difference was observed in what HyperCore accepted, refused or
applied: account creation by a first transfer, mode `default`, margin per dex, the transfer
between dexes, isolated leverage on restricted markets, the mode switch, and the refusal
statuses are the same. What a contract must do that a signing account need not:

- move margin to each builder dex itself (action 13), or switch itself to `unifiedAccount`
  (action 16), since nobody can sign for it;
- read builder markets with the perp index, not the asset id;
- accept that leverage and isolated margin cannot be set (CoreWriter has no such action), and
  that refusal reasons are visible off-chain only.

## Session

Contract: a build of `ExampleCoreAccount`, owned by an externally owned account that sent one
call per transaction. The library revision of that build accepted fixed-size responses of at
least the documented length and its constructor accepted any owner; the functions called and
the bytes they emit are those of this revision
(`test/unit/TestnetContractFixture.t.sol` recomputes the 29 emitted payloads with the
encoders). Each record holds the call, the gas used, the gas limit of the block, the emitted
payload, the contract's `snapshot` before and after, and read-backs through the precompiles and
the info API. Amounts below are in USDC unless a token is named.

| Step | Call | Result |
|------|------|--------|
| c01 | deploy | 1,665,278 gas, block gas limit 3,000,000 |
| c02 | read in a transaction | `coreUserExists` false; zeros |
| c03 | 16: unified account | no effect |
| c04 | read in a transaction, after a transfer of 60 to the contract | account exists; spot 60; mode `default` |
| c06 | 7: 30 spot to perp | default dex balance 30 |
| c07 | 7: 5 spot to perp, then a read in the same transaction | the read shows spot 30, perp 30; afterwards spot 25, perp 35 |
| c08 | read in a transaction | spot 25, perp 35 |
| c09 | 7: 5 perp to spot | spot 30, perp 30 |
| c10 | 1: buy 0.0003 BTC at 42000, GTC | open |
| c11 | 11: cancel by client order id | canceled |
| c12 | 1: buy 0.0003 BTC at 45000, IOC | filled; cross, leverage 20 |
| c13 | read in a transaction | `szi` 30 (0.0003 BTC), leverage 20 |
| c14 | 1: sell 0.0003 BTC at 44000, IOC, reduce-only | filled; flat |
| c15 | 1: buy 13 `rawr:MEDMENG` at 0.92, IOC; margin in the default dex only | `perpMarginRejected` |
| c16 | 13: 14 default dex to dex 60 | dex 60 balance 14 |
| c17 | 1: same order as c15 | filled; isolated, leverage 15 |
| c18 | read in a transaction with asset id 700002 | `szi` 130, leverage 15, isolated; dex 60 account value 13.97 |
| c19 | 1: sell 13 at 0.89, IOC, reduce-only | filled; flat |
| c20 | 13: 13 dex 60 to spot | spot 43; dex 60 balance 0.74 |
| c21 | 16: unified account | mode `unifiedAccount`; all balances in spot, 59.72 |
| c22 | 1: buy 13 `rawr:MEDMENG` at 0.92, IOC; no transfer | filled; isolated, leverage 15 |
| c23 | 1: sell 13 at 0.89, IOC, reduce-only | filled; flat |
| c24 | 16: portfolio margin | no effect; mode stays `unifiedAccount` |
| c25 | read in a transaction, sender with large blocks enabled | block gas limit 30,000,000 |
| c26 | 16: disabled | mode `disabled` |
| c27 | 6: 59.46 to the owner | arrived |
| c28 | 1: buy 20 USDH (spot market 1338) at 0.80, IOC, after a transfer of 30 to the contract | filled; 19.9972 USDH |
| c29 | 1: buy 0.25 `trvd:OIL` at 46, GTC; no USDH in dex 152 | `perpMarginRejected` |
| c30 | 13: 15 USDH spot to dex 152 | dex 152 account value 15 |
| c31 | 1: same order as c29 | open |
| c32 | 11: cancel by client order id | canceled |
| c33 | 13: 15 USDH dex 152 to spot | arrived |
| c34 | 1: sell 19.99 USDH at 0.77, IOC | `oracleRejected` |
| c35 | 1: sell 19.99 USDH at 0.7755, IOC | `oracleRejected` |
| c36 | 6: 14 to the owner | arrived |
| c37 | 6: 19.9972 USDH to the owner | arrived |

## Scope

- One contract, one day, testnet. One or two parameter sets per rule; C7 rests on one
  observation per case.
- No fill was obtained on a dex with non-USDC collateral: the market tried had no quote near
  the oracle price. C18 covers margin transfer, a resting order and its cancel.
- Not exercised: a liquidation; portfolio margin (the account is below the thresholds of C17);
  dex abstraction (the testnet exchange API rejected the request forms tried, and CoreWriter
  action 16 has no code for it); sub-accounts; vault accounts.
- Not known: the reference price and band behind C21.
- Account identifiers, transaction hashes, block numbers and order ids are not published. In
  the records the contract is `0x1000000000000000000000000000000000000007` and its owner
  `0x1000000000000000000000000000000000000001`; other payload bytes are as emitted.

## Reproducing

```sh
python tools/testnet_contract_step.py c01-deploy deploy <since ms>
python tools/testnet_contract_step.py c06-class-transfer-to-perp <contract> <since ms> \
    "usdClassTransfer(uint64,bool)" 30000000 true
```

`tools/testnet_contract_step.py` signs one call to the contract with the key in
`HV_TESTNET_PRIVATE_KEY`, on chain id 998 only, and writes the record. Dex indexes, market
indexes and prices on testnet change; read them first.
