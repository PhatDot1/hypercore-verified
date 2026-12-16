# Builder-deployed perp dexes

Rules for a HyperEVM contract that trades markets of a builder-deployed perp dex (HIP-3) through
CoreWriter and reads them through the precompiles. Observations of 2026-12-15 (UTC), sent by an
externally owned account; the steps repeated on 2026-12-16 with a contract as sender are in
[`CONTRACT_SENDER.md`](CONTRACT_SENDER.md) and are cited below as "testnet contract tx".

Evidence levels used below:

| Level | Meaning |
|-------|---------|
| checked | A named Halmos check passed on the compiled test contract that contains the library code (`proofs/PROPERTIES.md`). |
| documented | Stated in the Hyperliquid documentation (`docs/SOURCES.md`). |
| mainnet read | Read on mainnet through `eth_call` and the public info API. No transaction. |
| testnet tx | Observed after a CoreWriter transaction sent with this library by an externally owned account on testnet (chain id 998). |
| testnet contract tx | Observed after a transaction in which a deployed contract (`ExampleCoreAccount`) called CoreWriter on testnet. |
| testnet API | Observed on testnet with orders signed through the exchange API, not through CoreWriter. |
| estimate | Fitted to public data. |

Nothing was sent on mainnet. Testnet acceptance is evidence about mainnet, not proof.

## Rules

### Two numbers for one market

| # | Rule | Evidence |
|---|------|----------|
| 1 | The asset id of a builder perp is `100000 + dex * 10000 + n`, with `dex` the index of the dex in `perpDexs` and `n` the index of the market in the `meta` of that dex. | documented; arithmetic checked (`check_builderPerpAssetId`, `check_builderPerpAssetId_revertsExactly`) |
| 2 | Orders and cancels (actions 1, 10, 11) take the asset id. | testnet tx, steps b05 to b30, four markets on three dexes; testnet contract tx c15 to c32, two markets on two dexes |
| 3 | The perp reads `position` (0x800), `markPx` (0x806), `oraclePx` (0x807), `perpAssetInfo` (0x80a) and `position2` (0x813) take the asset id less 100000, that is `dex * 10000 + n`. | mainnet read (3 markets, 2 dexes); testnet (5 markets, 4 dexes); `docs/builder-dex-probe-*.txt`; read by the contract itself, testnet contract tx c18 |
| 4 | Called with the asset id, those reads address market `n` of dex `dex + 10`: they fail when that market does not exist and otherwise return its data without any error. On mainnet all such calls failed (11 dexes). On testnet (296 dexes) `perpAssetInfo(700002)` returned a market of dex 70, not of dex 60. | mainnet read; testnet read |
| 5 | `bbo` (0x80e) takes the asset id. | mainnet read; testnet read |
| 6 | `position` (0x800) takes a 16-bit index and fails for perp indexes above 65535, which is every market of dex 7 and above and part of dex 6. `position2` (0x813) has no such limit. | mainnet read (dex 8) |
| 7 | Prices from 0x806 and 0x807 are scaled by `10^(6 - szDecimals)`, as for the default dex. | mainnet read; testnet read |

`CoreAssetIds.perpIndexOfAssetId`, `assetIdOfPerpIndex`, `builderPerpIndex` and
`perpDexOfAssetId` convert between the two numbers. `CoreRead.positionOfAsset`, `markPxOfAsset`,
`oraclePxOfAsset` and `perpAssetInfoOfAsset` take the asset id and read with the converted
index.

### Margin

| # | Rule | Evidence |
|---|------|----------|
| 8 | Each dex has its own perp balance per account. `accountMarginSummary(dex, user)` (0x80f) reports it. `withdrawable` (0x803) and `accountMarginSummary(0, user)` report the default dex only. | mainnet read; testnet tx b04, b07; testnet contract tx c16 to c18 |
| 9 | In account mode `default` or `disabled`, an order on a builder market needs margin in the balance of that dex. USDC in spot or in the default perp dex does not count; the order ends with status `perpMarginRejected`. | testnet tx b01, b03, b24, b26; testnet contract tx c15 |
| 10 | Action 13 (send asset) from the account to itself moves USDC between spot, the default perp dex and builder dexes, in any direction. | testnet tx b04, b10, b11, b27, b31; testnet contract tx c16, c20 |
| 11 | The USDC wei amount of such a transfer must be a multiple of 100: perp balances have 6 decimals, USDC wei has 8. A transfer of 123456789 wei had no effect and left no record; 123456700 wei arrived. | testnet tx b09, b10 |
| 12 | A transfer to a dex that requires approval of the user has no effect and leaves no record. The exchange API refuses the same transfer with `User requires approval`. | testnet tx b14; testnet API |
| 13 | In account mode `unifiedAccount`, one spot USDC balance backs orders on a builder dex whose collateral is USDC; no transfer is needed (one dex tried). | testnet tx b20, b21; testnet contract tx c22, c23 |
| 14 | Action 16 sets the mode from the contract itself. Switching to `unifiedAccount` moved the perp balances of the account (default dex and one builder dex) into spot USDC. | testnet tx b19, b23; testnet contract tx c21, c26 |
| 15 | In `unifiedAccount` mode, `withdrawable` and `accountMarginSummary(0, user)` read 0. Free collateral is the spot USDC balance (0x801). Its `hold` word stays 0 while the info API shows the margin of an open position as `hold`. `accountMarginSummary(dex, user)` shows the margin of positions on that dex. | testnet tx b19, b20 |
| 16 | In `unifiedAccount` mode a send-asset transfer from spot to a builder dex is recorded in the ledger and changes no balance. | testnet tx b22 |
| 17 | Some dexes use another collateral token than USDC (`collateralToken` in `meta`: USDH, USDE and USDT0 on mainnet; 56 of 295 dexes on testnet on 2026-12-16). Such a dex takes margin in its token: an order with USDC in spot and none of the token in the dex is refused with `perpMarginRejected`; action 13 with that token moves it between spot and the dex. | mainnet read; testnet contract tx c29 to c33 (one dex, collateral USDH; resting order and cancel, no fill) |

`CoreActionCodec.encodeDexUsdcTransfer` and `CoreActionSender.dexUsdcTransfer` build the
transfer of rule 10 from an amount in perp USD units, so the amount is a multiple of 100 wei
(`check_dexUsdcTransfer`). They are for USDC; for another collateral token use
`encodeSendAsset` with that token.

### Margin mode and leverage of a market

`meta` of a dex gives `marginMode` per market: absent (cross margin allowed), `noCross`, or
`strictIsolated`. On mainnet 111 of the 133 live markets of dex `xyz` are `noCross`.

| # | Rule | Evidence |
|---|------|----------|
| 18 | CoreWriter has no action that sets leverage or adds isolated margin. An account that never set leverage through the exchange API trades at the defaults below. | documented (list of actions); testnet tx |
| 19 | On a market that allows cross margin, the position opens cross at leverage 20 (market maximum 30). | testnet tx b15, one market |
| 20 | On a `noCross` or `strictIsolated` market, the position opens isolated at the maximum leverage of the market: 20 of 20, 15 of 15, 10 of 10. The liquidation price at entry was 2.9 %, 3.7 % and 5.2 % from the entry price. | testnet tx b12, b07, b28; testnet contract tx c17 (15 of 15) |
| 21 | The same holds in `unifiedAccount` mode: isolated at maximum leverage, with the isolated margin taken from the spot USDC balance. | testnet tx b20; testnet contract tx c22 |

A contract that must not hold a position a few percent from liquidation reads `marginMode`
off-chain before a market is enabled and excludes `noCross` and `strictIsolated` markets.
`position2` reports the leverage and the isolated flag of an open position.

### Refusals

A CoreWriter transaction succeeds on HyperEVM and emits `RawAction` whatever HyperCore then
does with the action. No refusal reaches the EVM.

| # | Cause | What the info API shows | Evidence |
|---|-------|-------------------------|----------|
| 22 | No margin in the dex (rule 9) | order status `perpMarginRejected` | testnet tx b01, b03, b24, b26 |
| 23 | Limit price too far from the oracle price | order status `oracleRejected`. A buy 9.8 % above the oracle was refused; a buy 8.2 % above was accepted for matching (testnet API). The limit lies between. Spot orders are refused with the same status (two sells of a thin spot market). | testnet tx b16, b17; testnet API; testnet contract tx c34, c35 |
| 24 | Order would take open interest above the cap of the market | order status `openInterestIncreaseRejected` | testnet tx b29 |
| 25 | Transfer amount not a multiple of 100 wei (rule 11) | nothing | testnet tx b09 |
| 26 | Transfer to a dex that requires approval (rule 12) | nothing | testnet tx b14 |

The reason of a refused order is readable only off-chain (`historicalOrders`). A refused
transfer is detectable only by reading the balance again.

### Open-interest caps

`perpDexLimits` gives `coinToOiCap` per market, in USDC notional.

| # | Rule | Evidence |
|---|------|----------|
| 27 | `openInterest` counts both sides: a trade of size `s` between two accounts that both open raises it by `2 s`. | testnet tx b28 (0.76 traded, field 0.06 to 1.58); testnet API |
| 28 | An order is refused when `openInterest` after the order times the price exceeds `coinToOiCap`. Largest accepted: 0.9908 of the cap. Smallest refused: 1.0007. | testnet API, 51 orders on one market; testnet tx b29 (1.015 refused) |
| 29 | The price in rule 28 fits the larger of the oracle price and the order price. | testnet API, five orders; other formulas that agree on these five are not excluded |
| 30 | A reduce-only order that closes is accepted at the cap. | testnet tx b30 |
| 31 | `perpsAtOpenInterestCap` lists a market from about 0.9 of the cap (not listed at 0.893, listed at 0.917). While listed, an order priced more than 1 % through the oracle is refused, reduce-only orders included. | testnet API |

### Funding

The info API publishes impact bid and ask prices per market (`impactPxs`). For dex `xyz` on
mainnet they match the book walked to a notional near 6,000 USDC: seven solves on four markets
gave 5,300 to 6,900, median 5,950 (estimate).

### Deployment

The fast HyperEVM blocks had a gas limit of 3,000,000 on both networks. A contract whose
creation needs more is deployed in a large block (gas limit 30,000,000 observed), which the
deployer enables for its address with the exchange action `evmUserModify` and disables
afterwards (documented; toggle observed on testnet, `CONTRACT_SENDER.md` rules C23 to C25).

## Testnet session of 2026-12-15

One account, an externally owned account that calls CoreWriter directly through
`script/TestnetSubmit.s.sol`, one action per transaction, 32 transactions. A second account
served as counterparty through the exchange API where the book had no usable quote. Each record in
`docs/testnet-run/b*.json` holds the parameters, the emitted payload and the read-backs before
and after (precompiles and info API). The payload of every transaction equals the encoder
output (`test/unit/TestnetBuilderDexFixture.t.sol`).

Markets: `rawr:MEDMENG` (dex 60, `strictIsolated`, asset id 700002), `xyz:CL` (dex 65,
`noCross`, 750029), `xyz:XYZ100` (dex 65, cross allowed, 750000), `tenx:SMH` (dex 208,
`strictIsolated`, cap 1000 USDC, 2180000).

| Step | Mode | Action | Result |
|------|------|--------|--------|
| b01 | default | 1: buy 13 `rawr:MEDMENG` at 0.80, GTC; USDC in spot only | `perpMarginRejected` |
| b02 | default | 7: 60 USDC spot to perp | default dex balance 60 |
| b03 | default | 1: same order as b01 | `perpMarginRejected` |
| b04 | default | 13: 30 USDC default dex to dex 60 | dex 60 balance 30 |
| b05 | default | 1: same order as b01 | open |
| b06 | default | 11: cancel by client order id | canceled |
| b07 | default | 1: buy 12 at 0.93, IOC | filled at 0.915; isolated, leverage 15, liquidation 0.8812 |
| b08 | default | 1: sell 12 at 0.88, IOC, reduce-only | filled; flat |
| b09 | default | 13: 123456789 wei dex 60 to dex 65 | no effect |
| b10 | default | 13: 123456700 wei dex 60 to dex 65 | dex 65 balance 1.234567 |
| b11 | default | 13: 27 USDC dex 60 to dex 65 | dex 65 balance 28.234567 |
| b12 | default | 1: buy 0.15 `xyz:CL` at 73.2, IOC | filled at 72.83; isolated, leverage 20, liquidation 70.68 |
| b13 | default | 1: sell 0.15 at 72.0, IOC, reduce-only | filled; flat |
| b14 | default | 13: 27 USDC dex 65 to dex 252 (approval required) | no effect |
| b15 | default | 1: sell 0.0004 `xyz:XYZ100` at 27800, IOC | filled at 27831; cross, leverage 20 |
| b16 | default | 1: buy 0.0004 at 31000, IOC, reduce-only; oracle 28180 | `oracleRejected` |
| b17 | default | 1: buy 0.0004 at 30950, IOC, reduce-only | `oracleRejected` |
| b18 | default | 1: buy 0.0004 at 28300, IOC, reduce-only | filled; flat |
| b19 | default | 16: unified account | mode `unifiedAccount`; all balances in spot USDC |
| b20 | unified | 1: buy 12 `rawr:MEDMENG` at 0.93, IOC; no transfer | filled; isolated, leverage 15; margin held in spot |
| b21 | unified | 1: sell 12 at 0.88, IOC, reduce-only | filled; flat |
| b22 | unified | 13: 5 USDC spot to dex 60 | ledger entry; no balance change |
| b23 | unified | 16: disabled | mode `disabled`; balance stays in spot |
| b24 | disabled | 1: buy 13 at 0.80, GTC; USDC in spot only | `perpMarginRejected` |
| b25 | disabled | 7: 40 USDC spot to perp | default dex balance 40 |
| b26 | disabled | 1: buy 12 at 0.93, IOC; margin in default dex only | `perpMarginRejected` |
| b27 | disabled | 13: 52 USDC spot to dex 208 | dex 208 balance 52 |
| b28 | disabled | 1: buy 0.76 `tenx:SMH` at 611.61, IOC | filled; isolated, leverage 10, liquidation 580.00; open interest 0.06 to 1.58 (0.966 of the cap) |
| b29 | disabled | 1: buy 0.04 at 611.61, IOC (1.015 of the cap after the order) | `openInterestIncreaseRejected` |
| b30 | disabled | 1: sell 0.76 at 611.61, IOC, reduce-only | filled; flat; open interest 0.06 |
| b31 | disabled | 13: 51.16 USDC dex 208 to spot | arrived |
| b32 | disabled | 7: 18 USDC perp to spot | arrived |

## Scope

- Testnet only for transactions; one day; four markets on three dexes; one or two parameter
  sets per rule. Mainnet evidence is read-only.
- In this session the sender is an externally owned account calling CoreWriter. The rules that
  were repeated with a deployed contract as sender carry the level "testnet contract tx"; no
  difference between the two senders was observed (`CONTRACT_SENDER.md`).
- Not exercised on builder dexes: a fill on a dex with non-USDC collateral, portfolio margin
  mode, dex abstraction, a liquidation, sub-accounts and vault accounts.
- Not known: the exact oracle band (rule 23), the exact price in the cap test (rule 29), the
  listing threshold of rule 31, the default leverage on other cross-margin markets (rule 19),
  and whether a leverage set earlier through the exchange API persists for CoreWriter orders.
- Account identifiers, transaction hashes and block positions are not published, as in
  `docs/TESTNET_RUN.md`. The payload bytes are as emitted except that the sending account is
  replaced by `0x1000000000000000000000000000000000000001`, the counterparty account by
  `0x1000...0005` and the account that funded the sender by `0x1000...0006`. The orders of the exchange API
  runs (rules 23, 28, 29, 31) are not published.
- Rules marked "testnet API" rest on API orders. The CoreWriter steps b28 to b30 reproduce the
  cap refusal, the two-sided count and the reduce-only exception; they do not bracket the cap.

## Reproducing

```sh
python tools/builder_dex_probe.py mainnet <account> xyz:XYZ100 xyz:MSTR para:OTHERS
python tools/builder_dex_probe.py testnet <account> xyz:XYZ100 rawr:MEDMENG tenx:SMH

HV_READ_DEX=rawr HV_READ_DEX_INDEX=60 HV_PERP=700002 HV_LIMIT_PX_WIRE=80000000 \
HV_SZ_WIRE=1300000000 HV_CLOID=101 HV_TIF=1 \
    python tools/testnet_step.py b01-a01-order-strict-isolated-no-margin 1 <account> <since ms>
```

Dex indexes, market indexes, prices and caps on testnet change; read them first
(`perpDexs`, `meta`, `metaAndAssetCtxs`, `perpDexLimits`).
