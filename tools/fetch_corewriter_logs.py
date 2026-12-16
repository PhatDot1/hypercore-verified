#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fetches a sample of CoreWriter `RawAction(address,bytes)` logs over read-only JSON-RPC.

Only eth_chainId, eth_blockNumber and eth_getLogs are used. No key, no transaction.

Usage:  python tools/fetch_corewriter_logs.py mainnet|testnet [windows] [per_id]

The script walks backwards from the current block in windows of 500 blocks, counts every
CoreWriter log by action id, and keeps up to `per_id` payloads for each id (default 12) plus
every payload whose header is not a known version-1 action. It writes
test/fixtures/corewriter-logs-<network>.json after every window, so it can be interrupted and
started again (it then continues below the lowest block already scanned).
"""

import json
import os
import sys
import time
import urllib.request

RPC = {
    "mainnet": "https://rpc.hyperliquid.xyz/evm",
    "testnet": "https://rpc.hyperliquid-testnet.xyz/evm",
}
CORE_WRITER = "0x3333333333333333333333333333333333333333"
# keccak256("RawAction(address,bytes)")
TOPIC = "0x8c7f585fb295f7eb1e6aeb8fba61b23a4fe60beda405f0045073b185c74412e3"
WINDOW = 500
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def rpc(url, method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    for attempt in range(8):
        try:
            req = urllib.request.Request(
                url, data=body, headers={"Content-Type": "application/json", "User-Agent": "rpc-client/1.0"}
            )
            out = json.loads(urllib.request.urlopen(req, timeout=40).read())
            if "result" in out:
                return out["result"]
            err = out.get("error")
        except Exception as exc:  # network errors are retried
            err = str(exc)
        time.sleep(2 + 3 * attempt)
    raise RuntimeError(f"{method} failed: {err}")


def payload_of(log):
    """The `bytes data` argument of the event, as a hex string without 0x."""
    raw = log["data"][2:]
    offset = int(raw[0:64], 16) * 2
    length = int(raw[offset:offset + 64], 16) * 2
    return raw[offset + 64:offset + 64 + length]


def classify(payload):
    if len(payload) >= 8 and payload[0:2] == "01":
        return str(int(payload[2:8], 16))
    return "other"


def main():
    network = sys.argv[1]
    windows = int(sys.argv[2]) if len(sys.argv) > 2 else 60
    per_id = int(sys.argv[3]) if len(sys.argv) > 3 else 12
    url = RPC[network]
    path = os.path.join(ROOT, "test", "fixtures", f"corewriter-logs-{network}.json")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            state = json.load(f)
    else:
        head = int(rpc(url, "eth_blockNumber", []), 16)
        state = {
            "network": network,
            "rpc": url,
            "chainId": rpc(url, "eth_chainId", []),
            "coreWriter": CORE_WRITER,
            "eventTopic": TOPIC,
            "fetched": time.strftime("%Y-%m-%d", time.gmtime()),
            "toBlock": head,
            "fromBlock": head + 1,
            "logsSeenByActionId": {},
            "samples": [],
        }
    kept = {}
    for s in state["samples"]:
        kept[s["actionId"]] = kept.get(s["actionId"], 0) + 1
    for _ in range(windows):
        hi = state["fromBlock"] - 1
        lo = hi - WINDOW + 1
        logs = rpc(url, "eth_getLogs", [{"address": CORE_WRITER, "topics": [TOPIC], "fromBlock": hex(lo), "toBlock": hex(hi)}])
        for log in logs:
            payload = payload_of(log)
            aid = classify(payload)
            seen = state["logsSeenByActionId"]
            seen[aid] = seen.get(aid, 0) + 1
            if aid == "other" or kept.get(aid, 0) < per_id:
                kept[aid] = kept.get(aid, 0) + 1
                state["samples"].append({
                    "actionId": aid,
                    "block": int(log["blockNumber"], 16),
                    "tx": log["transactionHash"],
                    "logIndex": int(log["logIndex"], 16),
                    "sender": "0x" + log["topics"][1][26:],
                    "data": "0x" + payload,
                })
        state["fromBlock"] = lo
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(state, f, indent=1)
            f.write("\n")
        print(lo, hi, len(logs), dict(sorted(state["logsSeenByActionId"].items())), flush=True)
        time.sleep(0.7)


if __name__ == "__main__":
    main()
