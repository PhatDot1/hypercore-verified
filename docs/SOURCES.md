# Sources

Every fact encoded in this library was taken from the sources listed here. All of them were read on
**2026-12-15**. HyperCore interfaces change over time (new actions and precompiles have been added
repeatedly), so re-check these sources before relying on the library.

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
| D7 | Exchange endpoint | https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/api/exchange-endpoint | Read only to look for a statement of the raw USD unit. It states 6 decimals for the `ntli` field of the API action `updateIsolatedMargin`; it does not describe the CoreWriter fields. |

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
| `eth_call` to each of `0x800` to `0x814` | Each address answered with data of the size expected from F2, or with `PrecompileError` for an argument it does not accept (`0x811` for the probed user and token). The full request and response of every call is recorded in [`precompile-probe-2026-12-15.txt`](precompile-probe-2026-12-15.txt). |
| `eth_call` to `0x815` | Success with empty data: there is no precompile at the next address. |

Several of the recorded responses are used as fixtures in `test/unit/CoreRead.t.sol`.

### Further probes of `0x811`, 2026-12-15

`0x811` (`borrowLendUserState(user, token)`) was probed again with read-only `eth_call` requests on
mainnet (block `0x3369061`). The requests and responses are in
[`precompile-probe-0x811-2026-12-15.txt`](precompile-probe-0x811-2026-12-15.txt).

- `0x812` (`borrowLendReserveState(token)`) answers with 8 words for tokens 0, 150, 197 and 268
  and with `PrecompileError` for tokens 1, 235 and 999999. Tokens 0, 150 and 268 were therefore
  used as tokens that have a reserve.
- `0x811` returned `PrecompileError` for all 24 combinations of six user addresses with tokens 0,
  150, 1 and 268, and for six other encodings of the arguments (order swapped, user only, token
  only, empty input, packed encoding). `eth_estimateGas` returned the same error.
- No address known to hold borrow or lend state was used: finding one needs an indexer or an
  account of one's own, and no account or key was used here.

Conclusion at that point: **no successful response of `0x811` had been observed.** This changed
later the same day, see "Successful responses of `0x811`" below. Its argument encoding and its
response layout are taken from the reference file `L1Read.sol` only. Whether the precompile is
enabled on mainnet for any argument is not known from these probes.

### Successful responses of `0x811`, 2026-12-15

Requests and responses: [`precompile-probe-0x811-success-2026-12-15.txt`](precompile-probe-0x811-success-2026-12-15.txt)
and the step files 24 to 30 in `testnet-run/`.

- Testnet: for the account of the testnet run and token 0, `0x811` returned `PrecompileError`
  before the account's first supply and four words afterwards (borrow basis 0, borrow value 0,
  supply basis 200000000, supply value 199999999 after a supply of 2.0 USDC). After everything
  was withdrawn it returned four zero words, not an error.
- Mainnet: for an account that appears as a borrow-lend sender in the sampled CoreWriter logs
  (`0x6cd5661646289fb6e65ea5c032310fded797d0a2`) and token 0, it returned four words whose
  supply values, read with 8 decimals, are of the size the info API reports for that account.
- For a token in which the same user has no state it still returned `PrecompileError`.
- The info API request `borrowLendUserState` (`{"type": "borrowLendUserState", "user": ...}`)
  returns the same state per token.

So the argument encoding `abi.encode(address, uint64)` and the four-word response of the
reference file are confirmed by observation, for these accounts. The earlier errors were
answers for users without state.

### Testnet, 2026-12-15

Endpoint `https://rpc.hyperliquid-testnet.xyz/evm`, `eth_chainId` = `0x3e6` (998), block
`0x44e9dab`. Read-only requests only; the record is
[`precompile-probe-testnet-2026-12-15.txt`](precompile-probe-testnet-2026-12-15.txt).

- The CoreWriter address holds bytecode that dispatches on selector `0x17938e13`.
- `0x800` to `0x814` answered with data, with two exceptions: `0x802` returned `PrecompileError`
  for the probed arguments (a user and a mainnet vault address, which need not exist on testnet),
  and `0x811` returned `PrecompileError` for all 13 argument combinations tried.
- `0x815` returned success with empty data, as on mainnet.

### CoreWriter logs and a fork, 2026-12-15

- Read-only `eth_getLogs` on the CoreWriter address, mainnet blocks 53,881,637 to 53,912,136 and
  testnet blocks 72,245,857 to 72,265,856 (`tools/fetch_corewriter_logs.py`; fixtures in
  `test/fixtures/`). Action ids seen: 1, 3, 4, 6, 7, 9, 10, 11, 12, 13, 15, 16 on mainnet and 1, 3,
  6, 7, 9, 11, 12, 13, 15, 16, 17 on testnet. Ids 2, 5 and 8 were not seen.
- **Action id 14** was seen in nine mainnet logs from one sender. It is not in the documented
  action table, and it is not implemented.
- Public info API (`https://api.hyperliquid.xyz/info` and the testnet equivalent), request types
  `spotMeta`, `userNonFundingLedgerUpdates`, `historicalOrders`, `delegatorHistory`, used by
  `tools/pair_effects.py` to look for a HyperCore record matching a sampled log.
- An `anvil` fork of mainnet returns empty data for the read precompiles
  ([`fork-probe-2026-12-15.txt`](fork-probe-2026-12-15.txt)).

## Status of each item

### CoreWriter actions

All sixteen actions in the table of D2 are implemented and are **confirmed from the primary
source** for: action id, field order, Solidity types, and code values of the enumerated fields.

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

"Confirmed" means the encoding matches the documentation. It does not mean that an action was
submitted to HyperCore and observed to execute. What was observed when the actions were sent on
testnet on 2026-12-15 (an effect for 15 ids, none for id 8) is in
`docs/TESTNET_RUN.md`. Nothing was sent on mainnet.

### Read precompiles

All 21 precompiles of F2 are wrapped. Addresses and layouts are **confirmed from F2**, and every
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

### Facts this library deliberately does not encode

| Topic | Reason |
|-------|--------|
| The unit of the `usd` field (vault transfer), the `ntl` field (USD class transfer) and of the USD-denominated precompile fields (`withdrawable`, `entryNtl`, `accountValue`, and so on) | D2 and F2 give the type (`uint64` or `int64`) and not the scale. D7 states 6 decimals for an analogous API field. The library passes these values through unchanged and offers no conversion for them. |
| The scale of `Position.szi`, `SpotBalance.total`, `Bbo.bid` / `Bbo.ask` | Not stated in D2 or F2. Passed through unchanged. |
| Which `szDecimals` applies to an outcome market | Not stated in the pages read. |
| The exact gas a call to CoreWriter consumes | D2 gives approximate figures only (about 25,000 gas burned, about 47,000 for a basic call). |

## Existing community libraries (prior art)

These were looked at to describe accurately what already exists. No code was copied from them.

| Library | URL | Read on | Summary |
|---------|-----|---------|---------|
| hyper-evm-lib | https://github.com/hyperliquid-dev/hyper-evm-lib (commit `e3cc676`, pushed 2026-12-07) | 2026-12-15 | MIT. A broad toolkit: wrappers for CoreWriter actions and read precompiles, EVM to Core bridging helpers with decimal conversion, an on-chain token registry, and a local simulator of HyperCore for Foundry tests. Its constants file at that commit lists actions 1 to 13, 15 and 16 and precompiles `0x800` to `0x813`. It is tested with unit tests against its simulator. The README and file list were read; no symbolic or formal verification artefacts were found in the repository file list. |
| @native-markets/hyperevm-tools | https://www.pkgstats.com/pkg:@native-markets/hyperevm-tools | 2026-12-15 (package listing only) | MIT. A Solidity library based on the `L1Read` and `CoreWriter` reference files, with tests that call the testnet precompiles. Only the package description was read. |

What this repository adds is narrower in features and different in kind: machine-checked
statements (Halmos) about the byte layout of every documented action, about the decoders being exact
inverses, about the unit conversions, and about a reference vault's accounting. It also covers
action 17 and precompile `0x814`, which were in the documentation on the date above. It does not
provide a HyperCore simulator, a token registry or bridging helpers.
