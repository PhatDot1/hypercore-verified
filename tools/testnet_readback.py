#!/usr/bin/env python3
"""Reads the HyperCore state of one account on testnet, read-only, as JSON on stdout.

Companion of script/TestnetSubmit.s.sol: run it before and after the script and compare.
It uses eth_call on the read precompiles and the public info API. No key, no transaction.
THIS TOOL HAS NOT BEEN RUN AGAINST A FUNDED ACCOUNT.

Usage:  python tools/testnet_readback.py <account address> [perp index] [token index]
"""

import json
import sys
import time
import urllib.request

RPC = "https://rpc.hyperliquid-testnet.xyz/evm"
INFO = "https://api.hyperliquid-testnet.xyz/info"


def post(url, body):
    req = urllib.request.Request(
        url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "User-Agent": "rpc-client/1.0"}
    )
    try:
        return json.loads(urllib.request.urlopen(req, timeout=40).read())
    except Exception as exc:
        return {"error": str(exc)}


def word(value):
    return format(value, "064x")


def call(precompile, data):
    body = {"jsonrpc": "2.0", "id": 1, "method": "eth_call", "params": [{"to": f"0x{precompile:040x}", "data": "0x" + data}, "latest"]}
    out = {}
    for attempt in range(6):
        out = post(RPC, body)
        if "result" in out or "rate limited" not in json.dumps(out):
            break
        time.sleep(2 + 2 * attempt)
    return out.get("result", out.get("error"))


def main():
    user = sys.argv[1].lower()
    perp = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    token = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    u = word(int(user, 16))
    state = {
        "account": user,
        "precompiles": {
            "0x800 position(user, perp)": call(0x800, u + word(perp)),
            "0x801 spotBalance(user, token)": call(0x801, u + word(token)),
            "0x803 withdrawable(user)": call(0x803, u),
            "0x804 delegations(user)": call(0x804, u),
            "0x805 delegatorSummary(user)": call(0x805, u),
            "0x80f accountMarginSummary(dex 0, user)": call(0x80F, word(0) + u),
            "0x810 coreUserExists(user)": call(0x810, u),
            "0x811 borrowLendUserState(user, token)": call(0x811, u + word(token)),
            "0x809 l1BlockNumber()": call(0x809, ""),
        },
        "info": {
            name: post(INFO, {"type": name, "user": user})
            for name in (
                "clearinghouseState",
                "spotClearinghouseState",
                "openOrders",
                "userNonFundingLedgerUpdates",
                "delegations",
                "delegatorSummary",
                "extraAgents",
                "userVaultEquities",
            )
        },
    }
    json.dump(state, sys.stdout, indent=1)
    print()


if __name__ == "__main__":
    main()
