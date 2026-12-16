#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Sends one transaction to a deployed ExampleCoreAccount on testnet and records evidence.

Usage:  python tools/testnet_contract_step.py <label> <contract> <since ms> <signature> [args...]
        python tools/testnet_contract_step.py <label> deploy <since ms>

`signature` and `args` are passed to `cast calldata`, for example
    "usdClassTransfer(uint64,bool)" 15000000 true
With `deploy`, src/examples/ExampleCoreAccount.sol is deployed with the sender as owner.

The transaction is signed in this process with the key in HV_TESTNET_PRIVATE_KEY, which is never
printed or written. Refuses any chain other than 998. Environment: HV_PERP (asset id read back,
default 0), HV_READ_TOKEN, HV_READ_DEX, HV_READ_DEX_INDEX as for tools/testnet_readback.py.

Writes docs/testnet-run/<label>.json with: the call, the gas limit of the block that included
it, the RawAction payload of the receipt, every `Observed` event of the contract, the
contract's `snapshot` by eth_call before and after, and the read-back before and after. The
record is redacted before it is written (tools/testnet_redact.py). The unredacted record is
written only if HV_RAW_DIR names a directory outside the repository.
"""

import json
import os
import subprocess
import sys
import time

from eth_account import Account

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import testnet_redact  # noqa: E402
from testnet_step import CORE_WRITER, ROOT, RPC, SECRET, rpc  # noqa: E402

SNAPSHOT_FIELDS = [
    ("exists", "bool"), ("l1Block", "uint"), ("spotTotal", "uint"), ("spotHold", "uint"), ("withdrawable", "uint"),
    ("accountValue", "int"), ("marginUsed", "uint"), ("ntlPos", "uint"), ("rawUsd", "int"), ("szi", "int"),
    ("entryNtl", "uint"), ("leverage", "uint"), ("isIsolated", "bool"),
]
OBSERVED_SIG = "Observed(bool,uint32,uint64,(bool,uint64,uint64,uint64,uint64,int64,uint64,uint64,int64,int64,uint64,uint32,bool))"


def cast(*args):
    return subprocess.run(["cast", *args], capture_output=True, text=True, check=True).stdout.strip()


def decode_snapshot(words):
    out = {}
    for (name, kind), w in zip(SNAPSHOT_FIELDS, words):
        v = int(w, 16)
        if kind == "bool":
            out[name] = bool(v)
        elif kind == "int" and v >= 1 << 255:
            out[name] = v - (1 << 256)
        else:
            out[name] = v
    return out


def words_of(data):
    raw = data[2:]
    return [raw[i:i + 64] for i in range(0, len(raw), 64)]


def view_snapshot(contract, asset, token):
    try:
        data = cast("calldata", "snapshot(uint32,uint64)", str(asset), str(token))
        return decode_snapshot(words_of(rpc_call(contract, data)))
    except Exception as exc:  # the precompiles fail for an account that does not exist on HyperCore
        return {"error": str(exc)[:200]}


def rpc_call(to, data):
    import urllib.request
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "eth_call", "params": [{"to": to, "data": data}, "latest"]}).encode()
    req = urllib.request.Request(RPC, data=body, headers={"Content-Type": "application/json", "User-Agent": "rpc-client/1.0"})
    out = json.loads(urllib.request.urlopen(req, timeout=40).read())
    if "result" not in out:
        raise RuntimeError(json.dumps(out.get("error")))
    return out["result"]


def readback(account, since):
    cmd = [sys.executable, os.path.join(ROOT, "tools", "testnet_readback.py"), account, os.environ.get("HV_PERP", "0"), os.environ.get("HV_READ_TOKEN", "0"), str(since)]
    return json.loads(subprocess.run(cmd, capture_output=True, text=True, check=True).stdout)


def main():
    label, contract, since = sys.argv[1], sys.argv[2], int(sys.argv[3])
    if rpc("eth_chainId", []) != "0x3e6":
        raise SystemExit("not chain 998, refusing")
    sender = Account.from_key(os.environ[SECRET])
    asset, token = int(os.environ.get("HV_PERP", "0")), int(os.environ.get("HV_READ_TOKEN", "0"))
    deploy = contract == "deploy"
    if deploy:
        with open(os.path.join(ROOT, "out", "ExampleCoreAccount.sol", "ExampleCoreAccount.json"), encoding="utf-8") as f:
            code = json.load(f)["bytecode"]["object"]
        data = code + cast("abi-encode", "c(address)", sender.address)[2:]
        call = {"signature": "constructor(address)", "args": [sender.address]}
        before, snap_before = None, None
    else:
        signature, args = sys.argv[4], sys.argv[5:]
        data = cast("calldata", signature, *args)
        call = {"signature": signature, "args": args}
        before, snap_before = readback(contract, since), view_snapshot(contract, asset, token)
    tx = {"chainId": 998, "from": sender.address, "data": data, "value": "0x0"}
    if not deploy:
        tx["to"] = contract
    gas = int(int(rpc("eth_estimateGas", [tx]), 16) * 1.3) + 20000
    send = {
        "chainId": 998, "nonce": int(rpc("eth_getTransactionCount", [sender.address, "pending"]), 16), "gas": gas,
        "gasPrice": int(int(rpc("eth_gasPrice", []), 16) * 1.5) + 1, "data": data, "value": 0,
    }
    if not deploy:
        send["to"] = cast("to-check-sum-address", contract)
    signed = sender.sign_transaction(send)
    txh = rpc("eth_sendRawTransaction", ["0x" + signed.raw_transaction.hex().removeprefix("0x")])
    receipt = None
    for _ in range(60):
        receipt = rpc("eth_getTransactionReceipt", [txh])
        if receipt:
            break
        time.sleep(2)
    if not receipt:
        raise SystemExit("no receipt for " + txh)
    block = rpc("eth_getBlockByNumber", [receipt["blockNumber"], False])
    record = {
        "label": label, "account": receipt.get("contractAddress") if deploy else contract, "owner": sender.address,
        "call": call, "tx": txh, "block": int(receipt["blockNumber"], 16), "status": receipt["status"],
        "gasUsed": int(receipt["gasUsed"], 16), "blockGasLimit": int(block["gasLimit"], 16), "observed": [],
    }
    topic = cast("keccak", OBSERVED_SIG)
    for log in receipt["logs"]:
        if log["address"].lower() == CORE_WRITER:
            raw = log["data"][2:]
            offset = int(raw[0:64], 16) * 2
            length = int(raw[offset:offset + 64], 16) * 2
            record["rawActionSender"] = "0x" + log["topics"][1][26:]
            record["rawAction"] = "0x" + raw[offset + 64:offset + 64 + length]
        elif log["topics"] and log["topics"][0] == topic:
            w = words_of(log["data"])
            record["observed"].append({"afterAction": bool(int(w[0], 16)), "asset": int(w[1], 16), "token": int(w[2], 16), "snapshot": decode_snapshot(w[3:])})
    if deploy:
        contract = receipt["contractAddress"]
        record["codeBytes"] = (len(rpc("eth_getCode", [contract, "latest"])) - 2) // 2
    time.sleep(float(os.environ.get("STEP_WAIT", "10")))
    record["snapshotBefore"], record["snapshotAfter"] = snap_before, view_snapshot(contract, asset, token)
    record["before"], record["after"] = before, readback(contract, since)
    raw_dir = os.environ.get("HV_RAW_DIR")
    if raw_dir:
        if os.path.abspath(raw_dir).startswith(ROOT):
            raise SystemExit("HV_RAW_DIR must be outside the repository")
        os.makedirs(raw_dir, exist_ok=True)
        with open(os.path.join(raw_dir, label + ".json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(record, f, indent=1)
    published = testnet_redact.scrub(record)
    for problem in testnet_redact.check(published):
        print("NOT FULLY REDACTED:", problem)
    with open(os.path.join(ROOT, "docs", "testnet-run", label + ".json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(published, f, indent=1)
        f.write("\n")
    print(label, "status", record["status"], "gasUsed", record["gasUsed"], "blockGasLimit", record["blockGasLimit"], "contract", contract)
    print("  rawAction", record.get("rawAction"))
    for o in record["observed"]:
        print("  observed", json.dumps(o))
    print("  snapshot", json.dumps(snap_before), "->", json.dumps(record["snapshotAfter"]))
    if before:
        for section in ("precompiles", "info"):
            for key in before[section]:
                if before[section][key] != record["after"][section][key]:
                    print("  changed:", key, "|", json.dumps(before[section][key])[:300], "->", json.dumps(record["after"][section][key])[:600])


if __name__ == "__main__":
    main()
