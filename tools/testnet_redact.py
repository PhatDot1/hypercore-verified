#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Redaction of testnet step records before they are published.

A step record written by tools/testnet_step.py identifies the account that sent the action:
it holds the account address, transaction hashes, block numbers, order ids, timestamps and the
addresses the account dealt with. `scrub` removes or replaces all of that:

  * Withheld (the value becomes the string "withheld"): transaction hash, block, any `hash`,
    `time`, `timestamp`, `statusTimestamp`, `lockedUntilTimestamp`, `validUntil`, `nonce`,
    `oid`, `tid`, `l1Block`, and the raw outputs of the precompiles whose response contains a timestamp or
    a block number (0x802, 0x804, 0x809).
  * Substituted consistently, also inside payload bytes: the addresses, client order ids,
    order ids and names listed in a private map, each by a neutral value.

The map is a JSON file outside the repository, named by the environment variable
HV_REDACT_MAP:

  {"addresses": {"<real address>": "<placeholder address>", ...},
   "cloids":    {"<real cloid, decimal>": "<neutral cloid, decimal>", ...},
   "oids":      {"<real order id, decimal>": "<neutral order id, decimal>", ...},
   "strings":   {"<real name>": "<neutral name of the same length>", ...}}

Without a map only the structural part is applied. `check` reports what still looks
identifying, so that a record cannot be published half redacted by accident.

Usage:  python tools/testnet_redact.py            scrub every record in docs/testnet-run in place
"""

import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WITHHELD = "withheld"
PLACEHOLDER_ACCOUNT = "0x1000000000000000000000000000000000000001"
PLACEHOLDER = re.compile(r"^0x10{38}[0-9a-f]$")
WITHHELD_KEYS = {
    "tx", "block", "hash", "time", "timestamp", "statusTimestamp", "lockedUntilTimestamp", "validUntil",
    "nonce", "oid", "tid", "l1Block",
}
WITHHELD_PRECOMPILES = ("0x802", "0x804", "0x809")


def load_map():
    path = os.environ.get("HV_REDACT_MAP")
    if not path:
        return {"addresses": {}, "cloids": {}, "oids": {}, "strings": {}}
    with open(path, encoding="utf-8") as f:
        m = json.load(f)
    m = {k: m.get(k, {}) for k in ("addresses", "cloids", "oids", "strings")}
    for real, neutral in m["strings"].items():
        if len(real.encode()) != len(neutral.encode()):
            raise SystemExit("a substituted name must keep its length, or the payload layout changes")
    return m


def _word(n):
    return format(int(n), "064x")


def _payload(raw, mapping):
    """Replaces client order ids and order ids in the last word of actions 1, 10 and 11."""
    if not isinstance(raw, str) or len(raw) < 10 + 64:
        return raw
    action = int(raw[4:10], 16)
    last = int(raw[-64:], 16)
    if action in (1, 11) and str(last) in mapping["cloids"]:
        return raw[:-64] + _word(mapping["cloids"][str(last)])
    if action == 10 and str(last) in mapping["oids"]:
        return raw[:-64] + _word(mapping["oids"][str(last)])
    return raw


def _walk(x, mapping):
    if isinstance(x, dict):
        out = {}
        for k, v in x.items():
            if k in WITHHELD_KEYS and v is not None:
                out[k] = WITHHELD
            elif k.startswith(WITHHELD_PRECOMPILES):
                out[k] = WITHHELD
            elif k == "cloid" and isinstance(v, str) and v.startswith("0x") and str(int(v, 16)) in mapping["cloids"]:
                out[k] = "0x" + format(int(mapping["cloids"][str(int(v, 16))]), "032x")
            elif k in ("HV_CLOID",) and str(v) in mapping["cloids"]:
                out[k] = str(mapping["cloids"][str(v)])
            elif k in ("HV_CANCEL_OID",) and str(v) in mapping["oids"]:
                out[k] = str(mapping["oids"][str(v)])
            elif k == "rawAction":
                out[k] = _payload(v, mapping)
            else:
                out[k] = _walk(v, mapping)
        return out
    if isinstance(x, list):
        return [_walk(v, mapping) for v in x]
    return x


def _addresses(text, mapping):
    """Replaces every listed address, in any letter case, with or without 0x, also inside hex."""
    for real, placeholder in mapping["addresses"].items():
        real_hex, place_hex = real.lower().replace("0x", ""), placeholder.lower().replace("0x", "")
        text = re.sub("0x" + real_hex, placeholder, text, flags=re.IGNORECASE)
        text = re.sub(real_hex, place_hex, text, flags=re.IGNORECASE)
    for real, neutral in mapping.get("strings", {}).items():
        text = text.replace(real, neutral)
        text = re.sub(real.encode().hex(), neutral.encode().hex(), text, flags=re.IGNORECASE)
    return text


def scrub(record, mapping=None):
    mapping = mapping or load_map()
    sent = bool(record.get("tx")) or record.get("txSent") is True
    out = _walk(record, mapping)
    out["txSent"] = sent
    out["rawActionLogSeen"] = bool(record.get("rawAction"))
    out["redacted"] = True
    return json.loads(_addresses(json.dumps(out), mapping))


def check(record):
    """Returns a list of things in a scrubbed record that still look identifying."""
    text = json.dumps(record)
    problems = []
    sender = record.get("rawActionSender")
    if sender and not PLACEHOLDER.match(sender):
        problems.append("the sender is not a placeholder account (no map given?)")
    if not PLACEHOLDER.match(record.get("account") or PLACEHOLDER_ACCOUNT):
        problems.append("the account is not a placeholder account")
    if re.search(r"\b1[6-9]\d{11}\b", text):
        problems.append("a millisecond timestamp remains")
    # A 32-byte value with few leading zero digits is a hash, not a small encoded number.
    if any(len(h) - len(h.lstrip("0")) < 16 for h in re.findall(r'"0x([0-9a-fA-F]{64})"', text)):
        problems.append("a 32-byte hash remains")
    return problems


def main():
    mapping = load_map()
    for path in sorted(glob.glob(os.path.join(ROOT, "docs", "testnet-run", "*.json"))):
        with open(path, encoding="utf-8") as f:
            record = json.load(f)
        record = scrub(record, mapping)
        problems = check(record)
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(record, f, indent=2)
            f.write("\n")
        print(os.path.basename(path), "ok" if not problems else problems)


if __name__ == "__main__":
    main()
