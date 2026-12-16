# Sources

The facts encoded in this library come from the sources listed here, read on **2026-12-15**.
HyperCore interfaces change: actions and precompiles are added over time.

## Primary sources

### Hyperliquid documentation

| # | Page | URL | What was taken from it |
|---|------|-----|------------------------|
| D1 | HyperEVM | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/hyperevm | Chain ids (999 mainnet, 998 testnet), public RPC endpoints, Cancun without blobs, HYPE has 18 decimals on HyperEVM. |
| D2 | Interacting with HyperCore | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/hyperevm/interacting-with-hypercore | Read precompile address range, price scaling rule, precompile failure behaviour and gas formula, CoreWriter address, action encoding (version byte, 3-byte big-endian action id, raw ABI encoding of the fields), the action table (ids 1 to 13 and 15 to 17) with field order, Solidity types and code values, the example contract. |
| D3 | HyperCore <> HyperEVM transfers | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/hyperevm/hypercore-less-than-greater-than-hyperevm-transfers | Token system address rule, HYPE system address, definition and range of `evmExtraWeiDecimals`, burning of non-round amounts, the PURR example. |
| D4 | Interaction timings | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/hyperevm/interaction-timings | Order of processing within a block; the acting account must already exist on HyperCore. |
| D5 | Tick and lot size | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/api/tick-and-lot-size | Price rule (5 significant figures, `MAX_DECIMALS - szDecimals` decimal places, `MAX_DECIMALS` 6 for perps and 8 for spot, integer prices always allowed), size rule, and the examples used as tests. |
| D6 | Asset IDs | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/api/asset-ids | Spot asset id `10000 + index`, builder-deployed perp id `100000 + dex * 10000 + index`, outcome encoding `10 * outcome + side` and asset id `100000000 + encoding`, and the examples used as tests. |
| D7 | Exchange endpoint | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/api/exchange-endpoint | States 6 decimals for the `ntli` field of the API action `updateIsolatedMargin`; it does not describe the CoreWriter fields. |

The pages were fetched in their Markdown form (the same URL with `.md` appended).

### Reference Solidity files attached to page D2

| # | File | URL | SHA-256 of the file as downloaded |
|---|------|-----|-----------------------------------|
| F1 | `CoreWriter.sol` | https://2356094849-files.gitbook.io/~/files/v0/b/gitbook-x-prod.appspot.com/o/spaces%2FyUdp569E6w18GdfqlGvJ%2Fuploads%2F5eRfywPQ5JlFkb0pGjJf%2FCoreWriter.sol?alt=media | `3157378a4dd8314f9843e2467bae6af66e8af9a0014ec325ca973be20fbe2013` |
| F2 | `L1Read.sol` | https://2356094849-files.gitbook.io/~/files/v0/b/gitbook-x-prod.appspot.com/o/spaces%2FyUdp569E6w18GdfqlGvJ%2Fuploads%2FLXZLGWjNoZCV4IpfEQUJ%2FL1Read.sol?alt=media | `9a7af95c73102ae6a41c2f48f23422d0354fc9bc4322ceff24469f01daa0a14b` |

F1 defines `sendRawAction(bytes)` and the event `RawAction(address indexed user, bytes data)`.
F2 defines the 21 precompile addresses `0x800` to `0x814`, the argument encoding of each call and
the return structs. `CoreRead.sol` in this repository follows F2 for all of them. Both files are
MIT licensed. The files are not vendored in this repository; the struct and function names in
`CoreRead.sol` match F2 because they describe the same interface.

### Deployed system contracts (read-only JSON-RPC, HyperEVM mainnet)

Endpoint `https://rpc.hyperliquid.xyz/evm`, `eth_chainId` = `0x3e7` (999). Only `eth_chainId`,
`eth_blockNumber`, `eth_getCode` and `eth_call` were used. No transaction was sent.

| Check | Result |
|-------|--------|
| `eth_getCode(0x3333333333333333333333333333333333333333)` | Non-empty runtime bytecode. It dispatches on selector `0x17938e13`, which is `sendRawAction(bytes)`, and emits a log with topic `0x8c7f585fb295f7eb1e6aeb8fba61b23a4fe60beda405f0045073b185c74412e3`, which is `keccak256("RawAction(address,bytes)")`. Compiler metadata indicates solc 0.8.28. This matches F1. |
| `eth_getCode(0x2222222222222222222222222222222222222222)` | Non-empty runtime bytecode (the HYPE transfer contract described in D3). |
| `eth_getCode(0x0000000000000000000000000000000000000809)` | Empty (`0x`): the read precompiles are native, they have no EVM bytecode. |
| `eth_call` to each of `0x800` to `0x814` | Each address answered with data of the size expected from F2, or with `PrecompileError` for an argument it does not accept. Requests and responses: [`precompile-probe-2026-12-15.txt`](precompile-probe-2026-12-15.txt). |
| `eth_call` to `0x815` | Success with empty data: there is no precompile at the next address. |

Several of the recorded responses are used as fixtures in `test/unit/CoreRead.t.sol`.

### Precompile `0x811`, 2026-12-15

Records: [`precompile-probe-0x811-2026-12-15.txt`](precompile-probe-0x811-2026-12-15.txt),
[`precompile-probe-0x811-success-2026-12-15.txt`](precompile-probe-0x811-success-2026-12-15.txt),
and step files 24 to 30 in `testnet-run/`.

- `0x811` (`borrowLendUserState(user, token)`) takes `abi.encode(address, uint64)` and returns four
  words (borrow basis, borrow value, supply basis, supply value) for a user that has state in the
  token. Observed for one testnet account and one mainnet account, token 0.
- For a user without state in the token it returns `PrecompileError`: 30 argument encodings on
  mainnet, 13 on testnet.
- After a full withdrawal it returns four zero words, not an error (testnet).
- `0x812` (`borrowLendReserveState(token)`) returns 8 words for tokens 0, 150, 197 and 268 and
  `PrecompileError` for tokens 1, 235 and 999999 (mainnet).
- The info API request `borrowLendUserState` returns the same state per token.

### Testnet, 2026-12-15

Endpoint `https://rpc.hyperliquid-testnet.xyz/evm`, `eth_chainId` = `0x3e6` (998). Record:
[`precompile-probe-testnet-2026-12-15.txt`](precompile-probe-testnet-2026-12-15.txt).

- The CoreWriter address holds bytecode that dispatches on selector `0x17938e13`.
- `0x800` to `0x814` answer with data, except `0x802` for a vault that does not exist on testnet
  and `0x811` for users without state.
- `0x815` returns success with empty data, as on mainnet.

### Builder dexes, 2026-12-15

Read-only probes of both networks with `tools/builder_dex_probe.py`. Records:
[`builder-dex-probe-mainnet-2026-12-15.txt`](builder-dex-probe-mainnet-2026-12-15.txt),
[`builder-dex-probe-testnet-2026-12-15.txt`](builder-dex-probe-testnet-2026-12-15.txt). Info API
request types used: `perpDexs`, `meta` and `metaAndAssetCtxs` with a `dex` field,
`clearinghouseState` with a `dex` field, `spotClearinghouseState`, `perpDexLimits`,
`userAbstraction`, `historicalOrders`, `userNonFundingLedgerUpdates`. The rules they establish are
in [`BUILDER_DEX.md`](BUILDER_DEX.md).

| # | Page | URL | What was taken from it |
|---|------|-----|------------------------|
| D8 | HIP-3: Builder-deployed perpetuals | https://hyperliquid.gitbook.io/hyperliquid-docs/hyperliquid-improvement-proposals-hips/hip-3-builder-deployed-perpetuals | Each perp dex has independent margining, order books and deployer settings; any quote asset can be the collateral of a dex; the deployer sets oracle prices and leverage limits; asset ids follow D6. |

### CoreWriter logs of 2026-12-14 (UTC), fetched 2026-12-15

- Read-only `eth_getLogs` on the CoreWriter address, mainnet blocks 53,881,637 to 53,912,136 and
  testnet blocks 72,245,857 to 72,265,856 (`tools/fetch_corewriter_logs.py`; fixtures in
  `test/fixtures/`). Action ids present: 1, 3, 4, 6, 7, 9, 10, 11, 12, 13, 15, 16 on mainnet and 1,
  3, 6, 7, 9, 11, 12, 13, 15, 16, 17 on testnet. Ids 2, 5 and 8 are absent.
- Action id 14 appears in nine mainnet logs from one sender. It is not in the documented action
  table and is not implemented.
- Info API request types `spotMeta`, `userNonFundingLedgerUpdates`, `historicalOrders`,
  `delegatorHistory` are used by `tools/pair_effects.py` to match a sampled log with a HyperCore
  record.
- An `anvil` fork of mainnet returns empty data for the read precompiles
  ([`fork-probe-2026-12-15.txt`](fork-probe-2026-12-15.txt)).

## Status of each item

### CoreWriter actions

The sixteen actions in the table of D2 are implemented. The following were compared with the
primary source: action id, field order, Solidity types, and code values of the enumerated fields.

| Id | Action | Source | Status |
|----|--------|--------|--------|
| 1 | Limit order | D2 | Confirmed |
| 2 | Vault transfer | D2 | Confirmed |
| 3 | Token delegate | D2 | Confirmed |
| 4 | Staking deposit | D2 | Confirmed |
| 5 | Staking withdraw | D2 | Confirmed |
| 6 | Spot send | D2 | Confirmed |
| 7 | USD class transfer | D2 (table and example contract) | Confirmed |
| 8 | Finalize EVM contract | D2 | Confirmed |
| 9 | Add API wallet | D2 | Confirmed |
| 10 | Cancel order by oid | D2 | Confirmed |
| 11 | Cancel order by cloid | D2 | Confirmed |
| 12 | Approve builder fee | D2 | Confirmed |
| 13 | Send asset | D2 | Confirmed |
| 14 | (not in the table) | none | Not implemented. The documented table has no action 14. |
| 15 | Borrow lend operation | D2 | Confirmed |
| 16 | Set abstraction | D2 | Confirmed |
| 17 | Outcome operation | D2 | Confirmed |

"Confirmed" means the encoding matches the documentation. Effects observed on testnet (15 ids with
an effect, none for id 8) are in `docs/TESTNET_RUN.md`. Nothing was sent on mainnet.

### Read precompiles

The 21 precompiles of F2 are wrapped. Addresses and layouts were compared with F2, and each
address was observed to respond on mainnet.

| Address | Wrapper | Layout source | Observed on mainnet |
|---------|---------|---------------|---------------------|
| `0x800` | `position` | F2 | Response of 5 words |
| `0x801` | `spotBalance` | F2 | Response of 3 words |
| `0x802` | `userVaultEquity` | F2 | Response of 2 words |
| `0x803` | `withdrawable` | F2 | Response of 1 word |
| `0x804` | `delegations` | F2 | Empty array |
| `0x805` | `delegatorSummary` | F2 | Response of 4 words |
| `0x806` | `markPx` | F2 | Response of 1 word |
| `0x807` | `oraclePx` | F2 | Response of 1 word |
| `0x808` | `spotPx` | F2 | Response of 1 word |
| `0x809` | `l1BlockNumber` | F2 | Response of 1 word |
| `0x80a` | `perpAssetInfo` | F2 | Decodes as `PerpAssetInfo` ("BTC") |
| `0x80b` | `spotInfo` | F2 | Decodes as `SpotInfo` ("PURR/USDC") |
| `0x80c` | `tokenInfo` | F2 | Decodes as `TokenInfo` ("USDC") |
| `0x80d` | `tokenSupply` | F2 | Decodes as `TokenSupply` |
| `0x80e` | `bbo` | F2 | Response of 2 words |
| `0x80f` | `accountMarginSummary` | F2 | Response of 4 words |
| `0x810` | `coreUserExists` | F2 | Response of 1 word |
| `0x811` | `borrowLendUserState` | F2 | `PrecompileError` for users without borrow-lend state for the token (30 argument encodings on mainnet, 13 on testnet); response of 4 words for users with such state (one mainnet account, one testnet account) |
| `0x812` | `borrowLendReserveState` | F2 | Response of 8 words |
| `0x813` | `position2` | F2 | Response of 5 words |
| `0x814` | `outcomeStatus` | F2 | Response of 3 words |

### Items marked `@custom:unverified`

| Item | Why |
|------|-----|
| `CoreUnits.evmToCoreWei` for negative `evmExtraWeiDecimals` | D3 defines the field and its range `[-2, 18]` and gives one worked example with a positive value. The multiplication for negative values follows from the definition; there is no worked example. |
| `CoreUnits.coreToEvmWei` for negative `evmExtraWeiDecimals` | D3 does not state what HyperCore does with an amount that is not a whole number of EVM units. The function rounds down and reports the remainder. |

### Facts the library does not encode

| Topic | Reason |
|-------|--------|
| The unit of the `usd` field (vault transfer), the `ntl` field (USD class transfer) and of the USD-denominated precompile fields (`withdrawable`, `entryNtl`, `accountValue`, and so on) | D2 and F2 give the type (`uint64` or `int64`) and not the scale. D7 states 6 decimals for an analogous API field. The library passes these values through unchanged and offers no conversion for them. |
| The scale of `Position.szi`, `SpotBalance.total`, `Bbo.bid` / `Bbo.ask` | Not stated in D2 or F2. Passed through unchanged. |
| Which `szDecimals` applies to an outcome market | Not stated in the pages read. |
| The exact gas a call to CoreWriter consumes | D2 gives approximate figures only (about 25,000 gas burned, about 47,000 for a basic call). |

## Existing community libraries (prior art)

No code was copied from them.

| Library | URL | Read on | Summary |
|---------|-----|---------|---------|
| hyper-evm-lib | https://github.com/hyperliquid-dev/hyper-evm-lib (commit `e3cc676`, pushed 2026-12-07) | 2026-12-15 | MIT. A broad toolkit: wrappers for CoreWriter actions and read precompiles, EVM to Core bridging helpers with decimal conversion, an on-chain token registry, and a local simulator of HyperCore for Foundry tests. Its constants file at that commit lists actions 1 to 13, 15 and 16 and precompiles `0x800` to `0x813`. It is tested with unit tests against its simulator. The README and file list were read; no symbolic or formal verification artefacts were found in the repository file list. |
| @native-markets/hyperevm-tools | https://www.pkgstats.com/pkg:@native-markets/hyperevm-tools | 2026-12-15 (package listing only) | MIT. A Solidity library based on the `L1Read` and `CoreWriter` reference files, with tests that call the testnet precompiles. Only the package description was read. |

This repository is narrower in features. It adds Halmos checks of the byte layout and the
decoders, of the asset ids and of the unit conversions (`proofs/PROPERTIES.md`), records of
testnet sessions, and rules for builder-deployed dexes and contract senders. It also covers
action 17 and precompile `0x814`, which were in the documentation on the date above. It does not
provide a HyperCore simulator, a token registry or bridging helpers.
