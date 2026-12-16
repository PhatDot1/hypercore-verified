#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Reads the HyperCore state of one account on testnet, read-only, as JSON on stdout.

Companion of script/TestnetSubmit.s.sol: run it before and after the script and compare.
It uses eth_call on the read precompiles and the public info API. No key, no transaction.
Usage:  python tools/testnet_readback.py <account address> [perp index] [token index]
            [since ms] [builder address]

Builder-deployed perp dexes: set the environment variable HV_READ_DEX to the dex name and
HV_READ_DEX_INDEX to its index in `perpDexs`. The output then also holds the clearinghouse state
and open orders of that dex, the margin summary precompile for that dex index, and the precompiles that
take an asset or perp index, each read with the asset id and with the asset id less 100000.

With `since`, the history lists (ledger updates, order history, staking history) are cut to
entries at or after that time, so that a before/after pair stays small.
"""

import json
import os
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
    since = int(sys.argv[4]) if len(sys.argv) > 4 else 0
    builder = sys.argv[5].lower() if len(sys.argv) > 5 else None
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
            "0x811 borrowLendUserState(user, token 0)": call(0x811, u + word(0)),
            "0x802 userVaultEquity(user, HLP)": call(0x802, u + word(0xA15099A30BBF2E68942D6F4C43D70D04FAEAB0A0)),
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
                "userAbstraction",
                "historicalOrders",
                "delegatorHistory",
                "borrowLendUserState",
            )
        },
    }
    dex = os.environ.get("HV_READ_DEX")
    if dex:
        dex_index = int(os.environ["HV_READ_DEX_INDEX"])
        pre = state["precompiles"]
        pre["0x80f accountMarginSummary(builder dex, user)"] = call(0x80F, word(dex_index) + u)
        # Two index conventions are read side by side: the asset id used in orders
        # (100000 + dex * 10000 + n) and the same number without the 100000 offset.
        short = perp - 100000 if perp >= 100000 else perp
        for label, index in (("asset id", perp), ("asset id - 100000", short)):
            pre[f"0x800 position(user, {label})"] = call(0x800, u + word(index))
            pre[f"0x813 position2(user, {label})"] = call(0x813, u + word(index))
            pre[f"0x806 markPx({label})"] = call(0x806, word(index))
            pre[f"0x807 oraclePx({label})"] = call(0x807, word(index))
            pre[f"0x80a perpAssetInfo({label})"] = call(0x80A, word(index))
            pre[f"0x80e bbo({label})"] = call(0x80E, word(index))
        state["info"]["clearinghouseState(builder dex)"] = post(INFO, {"type": "clearinghouseState", "user": user, "dex": dex})
        state["info"]["openOrders(builder dex)"] = post(INFO, {"type": "openOrders", "user": user, "dex": dex})
    if builder:
        state["info"]["maxBuilderFee"] = post(INFO, {"type": "maxBuilderFee", "user": user, "builder": builder})
    info = state["info"]
    if isinstance(info.get("userNonFundingLedgerUpdates"), list):
        info["userNonFundingLedgerUpdates"] = [x for x in info["userNonFundingLedgerUpdates"] if x["time"] >= since]
    if isinstance(info.get("delegatorHistory"), list):
        info["delegatorHistory"] = [x for x in info["delegatorHistory"] if x["time"] >= since]
    if isinstance(info.get("historicalOrders"), list):
        info["historicalOrders"] = [x for x in info["historicalOrders"] if x["statusTimestamp"] >= since]
    json.dump(state, sys.stdout, indent=1)
    print()


if __name__ == "__main__":
    main()
