#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Pairs sampled CoreWriter logs with HyperCore records visible through the public info API.

Read-only: eth_getBlockByNumber on the EVM RPC (for block times) and POST requests to the public
info endpoint. No key, no transaction.

Usage:  python tools/pair_effects.py mainnet|testnet [max samples per action id]

For each sampled payload the script looks for a HyperCore record of the sender that matches the
decoded fields and whose time lies within WINDOW seconds after the EVM block of the log:

  1  limit order         an order in historicalOrders with the same client order id, or the same
                         price, size and side
  2  vault transfer      a vaultDeposit / vaultWithdraw ledger entry with the same amount
  3  token delegate      a delegatorHistory entry with the same validator and amount
  4, 5 staking           a delegatorHistory deposit / withdrawal entry with the same amount
  6  spot send           a spotTransfer ledger entry with the same destination, token and amount
  7  USD class transfer  an accountClassTransfer ledger entry with the same amount and direction
  11 cancel by cloid     an order with that client order id whose status is canceled
  13 send asset          a send ledger entry with the same destination, token and amount

Verdicts written to test/fixtures/corewriter-effects-<network>.json:

  effect-observed   a matching, time-matched HyperCore record was found
  no-record-found   the query ran and returned no matching record (the action may have been
                    rejected, or its record may be outside what the API returns)
  not-checked       no pairing rule is implemented for this action id, or a query failed
"""

import json
import os
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RPC = {"mainnet": "https://rpc.hyperliquid.xyz/evm", "testnet": "https://rpc.hyperliquid-testnet.xyz/evm"}
INFO = {"mainnet": "https://api.hyperliquid.xyz/info", "testnet": "https://api.hyperliquid-testnet.xyz/info"}
WINDOW = 120  # seconds after the EVM block


def post(url, body):
    err = None
    for attempt in range(6):
        try:
            req = urllib.request.Request(
                url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "User-Agent": "rpc-client/1.0"}
            )
            out = json.loads(urllib.request.urlopen(req, timeout=40).read())
            if isinstance(out, dict) and "error" in out and "result" not in out:
                err = out["error"]
            else:
                return out
        except Exception as exc:
            err = str(exc)
        time.sleep(2 + 3 * attempt)
    raise RuntimeError(str(err))


def words(data):
    body = data[2 + 8:]
    return [int(body[i:i + 64], 16) for i in range(0, len(body) - len(body) % 64, 64)]


def addr(w):
    return "0x" + format(w, "040x")


def close(a, b):
    return abs(float(a) - float(b)) <= 1e-9 * max(1.0, abs(float(b)))


def main():
    network = sys.argv[1]
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 6
    rpc, info = RPC[network], INFO[network]
    with open(os.path.join(ROOT, "test", "fixtures", f"corewriter-logs-{network}.json"), encoding="utf-8") as f:
        fixture = json.load(f)
    spot_meta = post(info, {"type": "spotMeta"})
    tokens = {t["index"]: t for t in spot_meta["tokens"]}
    block_time, cache = {}, {}

    def time_of(block):
        if block not in block_time:
            out = post(rpc, {"jsonrpc": "2.0", "id": 1, "method": "eth_getBlockByNumber", "params": [hex(block), False]})
            block_time[block] = int(out["result"]["timestamp"], 16)
            time.sleep(0.5)
        return block_time[block]

    def query(kind, user, t0):
        key = (kind, user, t0 // 600)
        if key not in cache:
            body = {"type": kind, "user": user}
            if kind in ("userNonFundingLedgerUpdates",):
                body.update(startTime=(t0 - 600) * 1000, endTime=(t0 + 900) * 1000)
            cache[key] = post(info, body)
            time.sleep(0.3)
        return cache[key]

    def in_window(ms, t0):
        return t0 * 1000 - 5000 <= ms <= (t0 + WINDOW) * 1000

    def amount(token_index, wei):
        return wei / 10 ** tokens[token_index]["weiDecimals"], tokens[token_index]["name"]

    results, taken = [], {}
    for s in fixture["samples"]:
        aid = s["actionId"]
        if taken.get(aid, 0) >= limit:
            continue
        taken[aid] = taken.get(aid, 0) + 1
        entry = {"actionId": aid, "block": s["block"], "tx": s["tx"], "logIndex": s["logIndex"], "sender": s["sender"]}
        try:
            w, user = words(s["data"]), s["sender"]
            verdict, evidence = "not-checked", None
            if aid in ("2", "6", "7", "13"):
                t0 = time_of(s["block"])
                verdict = "no-record-found"
                for u in query("userNonFundingLedgerUpdates", user, t0):
                    d = u["delta"]
                    if not in_window(u["time"], t0):
                        continue
                    hit = False
                    if aid == "7" and d["type"] == "accountClassTransfer":
                        hit = close(d["usdc"], w[0] / 1e6) and bool(d["toPerp"]) == bool(w[1])
                    elif aid == "2" and d["type"] in ("vaultDeposit", "vaultWithdraw"):
                        hit = close(d.get("usdc", d.get("requestedUsd", -1)), w[2] / 1e6) and d["vault"].lower() == addr(w[0])
                    elif aid == "6" and d["type"] == "spotTransfer":
                        amt, name = amount(w[1], w[2])
                        hit = d["token"] == name and close(d["amount"], amt) and d["destination"].lower() == addr(w[0]) and d["user"].lower() == user
                    elif aid == "13" and d["type"] == "send":
                        amt, name = amount(w[4], w[5])
                        hit = d["token"] == name and close(d["amount"], amt) and d["destination"].lower() == addr(w[0])
                    if hit:
                        verdict, evidence = "effect-observed", {"source": "userNonFundingLedgerUpdates", "time": u["time"], "hash": u["hash"], "type": d["type"]}
                        break
            elif aid in ("1", "11"):
                t0 = time_of(s["block"])
                verdict = "no-record-found"
                for o in query("historicalOrders", user, t0):
                    order = o["order"]
                    if aid == "1":
                        if not in_window(order["timestamp"], t0):
                            continue
                        cloid = w[6]
                        if cloid != 0:
                            hit = order.get("cloid") is not None and int(order["cloid"], 16) == cloid
                        else:
                            hit = close(order["limitPx"], w[2] / 1e8) and close(order["origSz"], w[3] / 1e8) and (order["side"] == "B") == bool(w[1])
                    else:
                        hit = order.get("cloid") is not None and int(order["cloid"], 16) == w[1] and o["status"] == "canceled" and in_window(o["statusTimestamp"], t0)
                    if hit:
                        verdict, evidence = "effect-observed", {"source": "historicalOrders", "oid": order["oid"], "coin": order["coin"], "status": o["status"], "statusTimestamp": o["statusTimestamp"]}
                        break
            elif aid in ("3", "4", "5"):
                t0 = time_of(s["block"])
                verdict = "no-record-found"
                for u in query("delegatorHistory", user, t0):
                    d = u["delta"]
                    if not in_window(u["time"], t0):
                        continue
                    hit = False
                    if aid == "3" and "delegate" in d:
                        g = d["delegate"]
                        hit = g["validator"].lower() == addr(w[0]) and close(g["amount"], w[1] / 1e8) and bool(g["isUndelegate"]) == bool(w[2])
                    elif aid == "4" and "cDeposit" in d:
                        hit = close(d["cDeposit"]["amount"], w[0] / 1e8)
                    elif aid == "5" and "withdrawal" in d:
                        hit = close(d["withdrawal"]["amount"], w[0] / 1e8)
                    if hit:
                        verdict, evidence = "effect-observed", {"source": "delegatorHistory", "time": u["time"], "hash": u["hash"]}
                        break
            entry["verdict"], entry["evidence"] = verdict, evidence
        except Exception as exc:
            entry["verdict"], entry["evidence"] = "not-checked", {"error": str(exc)[:200]}
        results.append(entry)
        print(entry["actionId"], entry["verdict"], flush=True)

    summary = {}
    for r in results:
        summary.setdefault(r["actionId"], {}).setdefault(r["verdict"], 0)
        summary[r["actionId"]][r["verdict"]] += 1
    out = {
        "network": network,
        "checked": time.strftime("%Y-%m-%d", time.gmtime()),
        "windowSeconds": WINDOW,
        "note": "effect-observed: a HyperCore record of the sender matching the decoded fields, dated within the window after the EVM block. A log alone does not show acceptance.",
        "summaryByActionId": dict(sorted(summary.items(), key=lambda kv: int(kv[0]) if kv[0].isdigit() else 99)),
        "results": results,
    }
    with open(os.path.join(ROOT, "test", "fixtures", f"corewriter-effects-{network}.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=1)
        f.write("\n")
    print(json.dumps(out["summaryByActionId"]))


if __name__ == "__main__":
    main()
