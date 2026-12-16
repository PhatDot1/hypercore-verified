#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Sends one CoreWriter action on testnet with script/TestnetSubmit.s.sol and records evidence.

Usage:  python tools/testnet_step.py <label> <action id> <account> <since ms> [builder]

The private key is never handled here: `forge script` reads HV_TESTNET_PRIVATE_KEY from the
environment it inherits. The HV_* parameter variables are taken from the environment too and
are recorded (the key variable is excluded). Refuses any chain other than 998.

Writes docs/testnet-run/<label>.json with: the HV_* values, the RawAction payload read from the
receipt, and the read-back before and after. The record is redacted before it is written (see
tools/testnet_redact.py): transaction hash, block, order ids and timestamps are withheld, and
the addresses and ids listed in the private map named by HV_REDACT_MAP are substituted. Without
a map the record still holds your account address; do not publish it then. The unredacted
record is written only if HV_RAW_DIR names a directory, which must be outside the repository.
"""

import json
import os
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import testnet_redact  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RPC = "https://rpc.hyperliquid-testnet.xyz/evm"
CORE_WRITER = "0x3333333333333333333333333333333333333333"
SECRET = "HV_TESTNET_PRIVATE_KEY"


def rpc(method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    for attempt in range(8):
        try:
            req = urllib.request.Request(RPC, data=body, headers={"Content-Type": "application/json", "User-Agent": "rpc-client/1.0"})
            out = json.loads(urllib.request.urlopen(req, timeout=40).read())
            if "result" in out:
                return out["result"]
        except Exception:
            pass
        time.sleep(2 + 2 * attempt)
    raise RuntimeError(method + " failed")


def readback(account, since, builder):
    cmd = [sys.executable, os.path.join(ROOT, "tools", "testnet_readback.py"), account, os.environ.get("HV_PERP", "0"), os.environ.get("HV_READ_TOKEN", "0"), str(since)]
    if builder:
        cmd.append(builder)
    return json.loads(subprocess.run(cmd, capture_output=True, text=True, check=True).stdout)


def main():
    label, action, account, since = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
    builder = sys.argv[5] if len(sys.argv) > 5 else None
    if rpc("eth_chainId", []) != "0x3e6":
        raise SystemExit("not chain 998, refusing")
    params = {k: v for k, v in sorted(os.environ.items()) if k.startswith("HV_") and k not in (SECRET, "HV_RAW_DIR", "HV_REDACT_MAP")}
    before = readback(account, since, builder)
    # The public RPC sometimes fails a request before anything is broadcast ("invalid block
    # height", "invalid block range"). Retry only if the account nonce shows nothing was sent.
    nonce0 = int(rpc("eth_getTransactionCount", [account, "latest"]), 16)
    attempts = 0
    while True:
        attempts += 1
        proc = subprocess.run(
            ["forge", "script", "script/TestnetSubmit.s.sol", "--rpc-url", RPC, "--broadcast", "--slow", "--sig", "only(uint256)", action],
            cwd=ROOT, capture_output=True, text=True, errors="replace",
        )
        if proc.returncode == 0 or attempts >= 5:
            break
        time.sleep(6)
        if int(rpc("eth_getTransactionCount", [account, "pending"]), 16) != nonce0:
            break
    record = {"label": label, "actionId": int(action), "account": account, "parameters": params, "forgeExit": proc.returncode, "forgeAttempts": attempts}
    if proc.returncode != 0:
        tail = (proc.stdout + proc.stderr)[-1500:]
        secret = os.environ.get(SECRET, "")
        record["forgeOutputTail"] = tail.replace(secret, "<redacted>").replace(secret[2:], "<redacted>") if secret else tail
    else:
        with open(os.path.join(ROOT, "broadcast", "TestnetSubmit.s.sol", "998", "only-latest.json"), encoding="utf-8") as f:
            run = json.load(f)
        tx = run["transactions"][-1]["hash"]
        receipt = None
        for _ in range(20):
            receipt = rpc("eth_getTransactionReceipt", [tx])
            if receipt:
                break
            time.sleep(2)
        record["tx"] = tx
        record["block"] = int(receipt["blockNumber"], 16)
        record["status"] = receipt["status"]
        record["gasUsed"] = int(receipt["gasUsed"], 16)
        for log in receipt["logs"]:
            if log["address"].lower() == CORE_WRITER:
                raw = log["data"][2:]
                offset = int(raw[0:64], 16) * 2
                length = int(raw[offset:offset + 64], 16) * 2
                record["rawActionSender"] = "0x" + log["topics"][1][26:]
                record["rawAction"] = "0x" + raw[offset + 64:offset + 64 + length]
        time.sleep(float(os.environ.get("STEP_WAIT", "10")))
    record["before"] = before
    record["after"] = readback(account, since, builder)
    raw_dir = os.environ.get("HV_RAW_DIR")
    if raw_dir:
        if os.path.abspath(raw_dir).startswith(ROOT):
            raise SystemExit("HV_RAW_DIR must be outside the repository")
        os.makedirs(raw_dir, exist_ok=True)
        with open(os.path.join(raw_dir, label + ".json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(record, f, indent=1)
    out_dir = os.path.join(ROOT, "docs", "testnet-run")
    os.makedirs(out_dir, exist_ok=True)
    published = testnet_redact.scrub(record)
    for problem in testnet_redact.check(published):
        print("NOT FULLY REDACTED:", problem)
    with open(os.path.join(out_dir, label + ".json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(published, f, indent=1)
        f.write("\n")
    # A short diff for the console.
    print(label, "tx", record.get("tx"), "status", record.get("status"), "payload", record.get("rawAction"))
    for section in ("precompiles", "info"):
        for key in before[section]:
            if before[section][key] != record["after"][section][key]:
                print("  changed:", key, "|", json.dumps(before[section][key])[:300], "->", json.dumps(record["after"][section][key])[:600])
    if "forgeOutputTail" in record:
        print(record["forgeOutputTail"][-800:])


if __name__ == "__main__":
    main()
