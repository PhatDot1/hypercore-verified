#!/usr/bin/env python3
"""Builds test/fixtures/testnet-run-2026-12-15.json from the records in docs/testnet-run/.

One entry per record of a step whose transaction was sent: label, action id, sender and the
payload of the RawAction log. Records of steps that sent nothing are skipped. The fixture is
read by test/unit/TestnetRunFixture.t.sol, which recomputes every payload with the library
encoders from the parameters of the run.

Every record passes through tools/testnet_redact.py first, so the fixture never holds a
transaction hash, a block number or an unredacted address: the structural redaction is always
applied, the substitutions of the private map are applied when HV_REDACT_MAP names one, and
the script stops if a record still looks identifying (for example a record that was written
without a map and whose sender is therefore not the placeholder account).

Usage:  python tools/build_testnet_fixture.py
"""

import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import testnet_redact  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    mapping = testnet_redact.load_map()
    steps = []
    for path in sorted(glob.glob(os.path.join(ROOT, "docs", "testnet-run", "*.json"))):
        with open(path, encoding="utf-8") as f:
            rec = testnet_redact.scrub(json.load(f), mapping)
        problems = testnet_redact.check(rec)
        if problems:
            raise SystemExit(f"{os.path.basename(path)}: not fully redacted: {problems}")
        if not rec.get("txSent") or not rec.get("rawAction"):
            continue
        steps.append(
            {
                "actionId": rec["actionId"],
                "label": rec["label"],
                "rawAction": rec["rawAction"],
                "sender": rec["rawActionSender"],
            }
        )
    out = os.path.join(ROOT, "test", "fixtures", "testnet-run-2026-12-15.json")
    note = (
        "Payloads of the RawAction logs of the testnet run, as emitted except for these substitutions: "
        "the sending account, the spot-send recipient, the API wallet and the builder are replaced by "
        "placeholder addresses 0x1000...0001 to 0x1000...0004; client order ids by 1 to 5; the order id "
        "of the cancel-by-oid step by 1; the API wallet name by a neutral name of the same length. Transaction hashes and block positions are withheld."
    )
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"chainId": 998, "count": len(steps), "note": note, "steps": steps}, f, indent=2)
        f.write("\n")
    print(len(steps), "steps written")


if __name__ == "__main__":
    main()
