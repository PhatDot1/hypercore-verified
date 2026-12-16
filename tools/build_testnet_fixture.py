#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Builds the fixtures test/fixtures/testnet-run-*.json from the records in docs/testnet-run/.

One entry per record of a step whose transaction was sent: label, action id, sender and the
payload of the RawAction log. Records of steps that sent nothing are skipped. Records whose
file name starts with a digit go to the fixture of the first two sessions, records whose name
starts with "b" to the fixture of the builder-dex session, records whose name starts with "c"
to the fixture of the contract-sender session. The fixtures are read by
test/unit/TestnetRunFixture.t.sol, test/unit/TestnetBuilderDexFixture.t.sol and
test/unit/TestnetContractFixture.t.sol, which recompute every payload with the library encoders
from the parameters of the run.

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


FIXTURES = (
    # (first character of the record file names, fixture file, note)
    (
        "0123456789",
        "testnet-run-2026-12-15.json",
        "Payloads of the RawAction logs of the testnet run, as emitted except for these substitutions: "
        "the sending account, the spot-send recipient, the API wallet and the builder are replaced by "
        "placeholder addresses 0x1000...0001 to 0x1000...0004; client order ids by 1 to 5; the order id "
        "of the cancel-by-oid step by 1; the API wallet name by a neutral name of the same length. "
        "Transaction hashes and block positions are withheld.",
    ),
    (
        "b",
        "testnet-run-builder-dex-2026-12-15.json",
        "Payloads of the RawAction logs of the builder-dex testnet session, as emitted except that the "
        "sending account is replaced by the placeholder address 0x1000...0001. Transaction hashes and "
        "block positions are withheld.",
    ),
    (
        "c",
        "testnet-run-contract-2026-12-16.json",
        "Payloads of the RawAction logs of the contract-sender testnet session, as emitted except that "
        "the sending contract is replaced by the placeholder address 0x1000...0007 and its owner by "
        "0x1000...0001. Transaction hashes and block positions are withheld.",
    ),
)


def build(mapping, first_chars, name, note):
    steps = []
    for path in sorted(glob.glob(os.path.join(ROOT, "docs", "testnet-run", "*.json"))):
        if os.path.basename(path)[0] not in first_chars:
            continue
        with open(path, encoding="utf-8") as f:
            rec = testnet_redact.scrub(json.load(f), mapping)
        problems = testnet_redact.check(rec)
        if problems:
            raise SystemExit(f"{os.path.basename(path)}: not fully redacted: {problems}")
        if not rec.get("txSent") or not rec.get("rawAction"):
            continue
        steps.append(
            {
                # Records of the contract session carry no action id field: it is the 24-bit
                # big-endian number after the version byte of the payload.
                "actionId": rec.get("actionId") or str(int(rec["rawAction"][4:10], 16)),
                "label": rec["label"],
                "rawAction": rec["rawAction"],
                "sender": rec["rawActionSender"],
            }
        )
    out = os.path.join(ROOT, "test", "fixtures", name)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"chainId": 998, "count": len(steps), "note": note, "steps": steps}, f, indent=2)
        f.write("\n")
    print(name, len(steps), "steps written")


def main():
    mapping = testnet_redact.load_map()
    for first_chars, name, note in FIXTURES:
        build(mapping, first_chars, name, note)


if __name__ == "__main__":
    main()
