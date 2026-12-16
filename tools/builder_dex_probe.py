#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Read-only probe of builder-deployed perp dexes: metadata and read precompiles.

Usage:  python tools/builder_dex_probe.py <mainnet|testnet> [account] [dex:market ...]

Prints, for the network: the list of perp dexes with collateral token and margin modes; for each
named market the price and info precompiles read with both index conventions next to the info
API; and, when an account is given, its positions and margin summary on the dexes of the named
markets compared between the precompiles and the info API. The account address and its position sizes
are not printed.
No key, no transaction.
"""

import collections
import json
import sys
import time
import urllib.request

NETS = {
    "mainnet": ("https://rpc.hyperliquid.xyz/evm", "https://api.hyperliquid.xyz/info"),
    "testnet": ("https://rpc.hyperliquid-testnet.xyz/evm", "https://api.hyperliquid-testnet.xyz/info"),
}


def post(url, body):
    err = None
    for attempt in range(6):
        try:
            req = urllib.request.Request(
                url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "User-Agent": "rpc-client/1.0"}
            )
            return json.loads(urllib.request.urlopen(req, timeout=40).read())
        except Exception as exc:
            err = exc
            time.sleep(2 + 2 * attempt)
    raise err


def word(value):
    return format(value, "064x")


def call(rpc, precompile, data, block):
    body = {"jsonrpc": "2.0", "id": 1, "method": "eth_call", "params": [{"to": f"0x{precompile:040x}", "data": "0x" + data}, block]}
    out = {}
    for attempt in range(6):
        out = post(rpc, body)
        if "result" in out:
            return out["result"][2:]
        if "PrecompileError" in json.dumps(out):
            return None
        time.sleep(2 + 2 * attempt)
    raise RuntimeError(json.dumps(out)[:200])


def words(raw):
    return [int(raw[i:i + 64], 16) for i in range(0, len(raw), 64)]


def signed(value):
    return value - (1 << 256) if value >> 255 else value


def coin_name(raw):
    w = words(raw)
    start = (w[0] + w[1] // 1) // 32  # struct offset, then offset of the string inside the struct
    length = w[start]
    return bytes.fromhex(raw[(start + 1) * 64:(start + 1) * 64 + length * 2]).decode(errors="replace")


def show(raw, decode):
    return "error" if raw is None else decode(raw)


def main():
    net = sys.argv[1]
    rpc, info = NETS[net]
    account = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2].startswith("0x") else None
    markets = [a for a in sys.argv[2:] if ":" in a]
    block = post(rpc, {"jsonrpc": "2.0", "id": 1, "method": "eth_blockNumber", "params": []})["result"]
    print(f"{net}, HyperEVM block {int(block, 16)}, {time.strftime('%Y-%m-%d', time.gmtime())}")
    dexes = post(info, {"type": "perpDexs"})
    index_of = {d["name"]: i for i, d in enumerate(dexes) if d}
    tokens = {t["index"]: t["name"] for t in post(info, {"type": "spotMeta"})["tokens"]}
    print(f"\nperpDexs: {len(dexes)} entries (entry 0 is the default dex)")
    wanted = sorted({m.split(':')[0] for m in markets}) if net == "testnet" else [d["name"] for d in dexes if d]
    print("index name collateral markets margin-modes")
    metas = {}
    for name in wanted:
        meta = post(info, {"type": "meta", "dex": name})
        metas[name] = meta
        live = [u for u in meta["universe"] if not u.get("isDelisted")]
        modes = collections.Counter(u.get("marginMode") or "cross allowed" for u in live)
        token = meta.get("collateralToken")
        print(f"{index_of[name]} {name} {token} ({tokens.get(token, '?')}) {len(live)} {dict(sorted(modes.items()))}")
    for market in markets:
        dex = market.split(":")[0]
        d = index_of[dex]
        ctxs = post(info, {"type": "metaAndAssetCtxs", "dex": dex})
        n = [u["name"] for u in ctxs[0]["universe"]].index(market)
        u, ctx = ctxs[0]["universe"][n], ctxs[1][n]
        book = post(info, {"type": "l2Book", "coin": market})["levels"]
        best = [side[0]["px"] if side else None for side in book]
        limits = post(info, {"type": "perpDexLimits", "dex": dex}) or {}
        cap = dict(limits.get("coinToOiCap", [])).get(market)
        print(f"\n{market}: dex index {d}, index in dex {n}, szDecimals {u['szDecimals']}, maxLeverage {u['maxLeverage']}, marginMode {u.get('marginMode')}")
        print(f"  info API: markPx {ctx['markPx']} oraclePx {ctx['oraclePx']} best bid {best[0]} best ask {best[1]} openInterest {ctx['openInterest']} coinToOiCap {cap}")
        for label, index in (("asset id", 100000 + d * 10000 + n), ("asset id - 100000", d * 10000 + n)):
            mark = show(call(rpc, 0x806, word(index), block), lambda r: words(r)[0])
            oracle = show(call(rpc, 0x807, word(index), block), lambda r: words(r)[0])
            name = show(call(rpc, 0x80A, word(index), block), coin_name)
            bbo = show(call(rpc, 0x80E, word(index), block), lambda r: words(r))
            print(f"  index {index} ({label}): 0x806 markPx {mark} | 0x807 oraclePx {oracle} | 0x80a coin {name} | 0x80e bbo {bbo}")
        if account:
            a = word(int(account, 16))
            state = post(info, {"type": "clearinghouseState", "user": account, "dex": dex})
            pos = [p["position"] for p in state["assetPositions"] if p["position"]["coin"] == market]
            lots = round(float(pos[0]["szi"]) * 10 ** u["szDecimals"]) if pos else 0
            print(f"  account (address and sizes withheld): holds a position in this market per the info API: {bool(pos)}")
            for label, index in (("asset id", 100000 + d * 10000 + n), ("asset id - 100000", d * 10000 + n)):
                for pre, fn in ((0x800, "position"), (0x813, "position2")):
                    raw = call(rpc, pre, a + word(index), block)
                    if raw is None:
                        print(f"  0x{pre:x} {fn}(account, {index}) ({label}): error")
                        continue
                    w = [signed(x) for x in words(raw)]
                    line = f"szi equals info API: {w[0] == lots}"
                    if pos:
                        line += f", leverage equals: {w[3] == pos[0]['leverage']['value']}, isolated flag equals: {bool(w[4]) == (pos[0]['leverage']['type'] == 'isolated')}"
                    print(f"  0x{pre:x} {fn}(account, {index}) ({label}): {len(w)} words, {line}")
            summary = call(rpc, 0x80F, word(d) + a, block)
            value = words(summary)[0] / 1e6
            api_value = float(state["marginSummary"]["accountValue"])
            close = abs(value - api_value) <= 0.002 * max(api_value, 1)
            print(f"  0x80f accountMarginSummary({d}, account) accountValue within 0.2% of the info API value for dex {dex}: {close} (non-zero: {api_value > 0})")
            main_state = post(info, {"type": "clearinghouseState", "user": account})
            got = words(call(rpc, 0x803, a, block))[0] / 1e6
            print(f"  0x803 withdrawable(account) equals the default-dex withdrawable of the info API: {abs(got - float(main_state['withdrawable'])) < 0.01}; equals the {dex} withdrawable: {abs(got - float(state['withdrawable'])) < 0.01}")
            print(f"  account mode (info userAbstraction): {post(info, {'type': 'userAbstraction', 'user': account})}")

if __name__ == "__main__":
    main()
