#!/usr/bin/env python3
"""Mutation checks for the symbolic tests.

For each entry below the script changes one expression in the library source, runs the named
Halmos check, records whether the check now fails, and restores the source file. A check that
still passes on the mutated code would be vacuous for that defect ("SURVIVED"). A solver
timeout is recorded as "INCONCLUSIVE".

Usage:  python proofs/mutation_check.py [name-filter]
Output: proofs/mutation-report.txt (rewritten on every full run, appended on filtered runs)
"""

import datetime
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# (name, file, original text, mutated text, test contract, check regex, solver)
MUTATIONS = [
    (
        "codec: swap limitPx and sz in the limit order encoding",
        "src/CoreActionCodec.sol",
        "abi.encode(asset, isBuy, limitPx, sz, reduceOnly, uint8(tif) + 1, cloid)",
        "abi.encode(asset, isBuy, sz, limitPx, reduceOnly, uint8(tif) + 1, cloid)",
        "CodecSymTest",
        "check_limitOrder_layout_roundTrip",
        "cvc5-int",
    ),
    (
        "codec: wrong action id for spot send",
        "src/CoreActionCodec.sol",
        "uint24 internal constant ACTION_SPOT_SEND = 6;",
        "uint24 internal constant ACTION_SPOT_SEND = 14;",
        "CodecSymTest",
        "check_spotSend_layout_roundTrip",
        "cvc5-int",
    ),
    (
        "codec: time-in-force code off by one",
        "src/CoreActionCodec.sol",
        "abi.encode(asset, isBuy, limitPx, sz, reduceOnly, uint8(tif) + 1, cloid)",
        "abi.encode(asset, isBuy, limitPx, sz, reduceOnly, uint8(tif), cloid)",
        "CodecSymTest",
        "check_limitOrder_tifCodes",
        "cvc5-int",
    ),
    (
        "codec: decoder accepts a non-canonical bool",
        "src/CoreActionCodec.sol",
        "        vault = _address(data, 0);\n        isDeposit = _bool(data, 1);",
        "        vault = _address(data, 0);\n        isDeposit = _word(data, 1) != 0;",
        "CodecSymTest",
        "check_vaultTransfer_decode_isCanonical",
        "cvc5-int",
    ),
    (
        "read: position decoder accepts a short response",
        "src/CoreRead.sol",
        "if (!success || r.length < 160) return (false, p);\n        if (!_i64(r, 0)",
        "if (!success || r.length < 128) return (false, p);\n        if (!_i64(r, 0)",
        "ReadSymTest",
        "check_decodePosition_len(128|159)",
        "cvc5-int",
    ),
    (
        "read: position decoder skips the range check of one field",
        "src/CoreRead.sol",
        "if (!_i64(r, 0) || !_u(r, 1, 64) || !_i64(r, 2) || !_u(r, 3, 32) || !_u(r, 4, 1)) return (false, p);",
        "if (!_i64(r, 0) || !_u(r, 1, 64) || !_i64(r, 2) || !_u(r, 4, 1)) return (false, p);",
        "ReadSymTest",
        "check_decodePosition_len160",
        "cvc5-int",
    ),
    (
        "read: wrong precompile address",
        "src/CoreRead.sol",
        "address internal constant BBO = 0x000000000000000000000000000000000000080e;",
        "address internal constant BBO = 0x000000000000000000000000000000000000080b;",
        "ReadSymTest",
        "check_precompileAddresses",
        "cvc5-int",
    ),
    (
        "asset ids: wrong spot offset",
        "src/CoreAssetIds.sol",
        "return SPOT_ASSET_OFFSET + spotIndex;",
        "return SPOT_ASSET_OFFSET + spotIndex + 1;",
        "AssetIdsSymTest",
        "check_spotAssetId",
        "cvc5-int",
    ),
    (
        "units: size conversion truncates to 64 bits instead of reverting",
        "src/CoreUnits.sol",
        "return _toUint64(_mul(lots, _lotUnit(szDecimals)));",
        "return uint64(_mul(lots, _lotUnit(szDecimals)));",
        "UnitsSymTest",
        "check_lotsToWireSz_exact",
        "cvc5-int",
    ),
    (
        "units: perp price scaled with the spot exponent",
        "src/CoreUnits.sol",
        "return _toUint64(_mul(rawPx, _pxUnit(szDecimals, PERP_MAX_DECIMALS)));",
        "return _toUint64(_mul(rawPx, _pxUnit(szDecimals, SPOT_MAX_DECIMALS)));",
        "UnitsSymTest",
        "check_perpPxToWire_exact",
        "cvc5-int",
    ),
    (
        "units: EVM to Core conversion drops the dust",
        "src/CoreUnits.sol",
        "evmDust = evmAmount % scale;",
        "evmDust = 0;",
        "UnitsSymTest",
        "check_evmToCoreWei_decomposition",
        "cvc5-int",
    ),
    (
        "tick rule: six significant figures accepted",
        "src/CoreUnits.sol",
        "uint256 limit = 10 ** MAX_SIGNIFICANT_FIGURES;",
        "uint256 limit = 10 ** (MAX_SIGNIFICANT_FIGURES + 1);",
        "UnitsSymTest",
        "check_isValidWirePx_matchesRulePerMagnitude",
        "cvc5-int",
    ),
    (
        "tick rule: floorWirePx returns its input unchanged (known gap, see docs/REVIEW.md)",
        "src/CoreUnits.sol",
        "return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));",
        "wirePxIncrement(wirePx, szDecimals, isSpot);\n        return wirePx;",
        "UnitsSymTest",
        "check_floorWirePx_(roundsDownWithinIncrement|fixesPricesThatPassIsValid|neverRevertsForValidDecimals)",
        "cvc5-int",
    ),
    (
        "share math: quotient rounds up",
        "src/vault/ShareMath.sol",
        "q = p / d;",
        "q = (p + d - 1) / d;",
        "ShareMathLemmaSymTest",
        "check_mulDivDown_(quotientTimesDivisorAtMostProduct|isQuotientOfProduct)",
        "cvc5-int",
    ),
    (
        "share math: quotient rounds up, second solver",
        "src/vault/ShareMath.sol",
        "q = p / d;",
        "q = (p + d - 1) / d;",
        "ShareMathLemmaSymTest",
        "check_mulDivDown_(quotientTimesDivisorAtMostProduct|isQuotientOfProduct)",
        "yices",
    ),
    (
        "share math: quotient too large by one",
        "src/vault/ShareMath.sol",
        "q = p / d;",
        "q = p / d + 1;",
        "ShareMathLemmaSymTest",
        "check_mulDivDown_(quotientTimesDivisorAtMostProduct|isQuotientOfProduct)",
        "cvc5-int",
    ),
    (
        "share math: deposit ignores the virtual asset in the divisor",
        "src/vault/ShareMath.sol",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + 1);",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES + 1, totalAssets + 1);",
        "ShareMathLemmaSymTest",
        "check_toShares_isMulDivDown",
        "cvc5-int",
    ),
    (
        "share math: redemption pays from a virtual asset",
        "src/vault/ShareMath.sol",
        "return mulDivDown(shares, totalAssets, totalShares + VIRTUAL_SHARES);",
        "return mulDivDown(shares, totalAssets + 1, totalShares + VIRTUAL_SHARES);",
        "ShareMathLemmaSymTest",
        "check_toAssets_isMulDivDown",
        "cvc5-int",
    ),
    (
        "share math: range check removed",
        "src/vault/ShareMath.sol",
        "if (a > MAX_AMOUNT || b > MAX_AMOUNT || c > MAX_AMOUNT) revert AmountOutOfRange();",
        "if (a > MAX_AMOUNT || b > MAX_AMOUNT) revert AmountOutOfRange();",
        "ShareMathRangeSymTest",
        "check_toShares_revertsExactlyOutsideRange",
        "cvc5-int",
    ),
    (
        "share math: deposit rounds up (bounded deposit-then-redeem check)",
        "src/vault/ShareMath.sol",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + 1);",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + 1) + 2 * VIRTUAL_SHARES;",
        "ShareMathSym16Test",
        "check_depositThenRedeem_neverProfits",
        "cvc5-int",
    ),
    (
        "vault: deposit credits one unit too many",
        "src/vault/ReferenceShareVault.sol",
        "        idleAssets += assets;\n        totalSupply += shares;",
        "        idleAssets += assets + 1;\n        totalSupply += shares;",
        "VaultSymTest",
        "check_deposit_effects",
        "yices",
    ),
    (
        "vault: redeem does not reduce the supply",
        "src/vault/ReferenceShareVault.sol",
        "        balanceOf[msg.sender] -= shares;\n        totalSupply -= shares;\n        idleAssets -= assets;",
        "        balanceOf[msg.sender] -= shares;\n        idleAssets -= assets;",
        "VaultSymTest",
        "check_redeem_effects",
        "yices",
    ),
    (
        "vault: redeem pays without reducing idle assets (insolvency)",
        "src/vault/ReferenceShareVault.sol",
        "        totalSupply -= shares;\n        idleAssets -= assets;",
        "        totalSupply -= shares;",
        "VaultSymTest",
        "check_redeem_effects",
        "yices",
    ),
    (
        "vault: total assets read from the token balance (donation moves the price)",
        "src/vault/ReferenceShareVault.sol",
        "return idleAssets + externalAssets;",
        "return asset.balanceOf(address(this)) + externalAssets;",
        "VaultSymTest",
        "check_donation_doesNotMovePrice",
        "yices",
    ),
    (
        "vault: deploy without the manager check",
        "src/vault/ReferenceShareVault.sol",
        "function deploy(uint256 assets) external nonReentrant onlyManager {",
        "function deploy(uint256 assets) external nonReentrant {",
        "VaultSymTest",
        "check_deploy_effects",
        "yices",
    ),
    (
        "vault: report without the total assets cap",
        "src/vault/ReferenceShareVault.sol",
        "        if (idleAssets + newExternalAssets > MAX_TOTAL_ASSETS) revert TotalAssetsCapExceeded();\n        externalAssets = newExternalAssets;",
        "        externalAssets = newExternalAssets;",
        "VaultSymTest",
        "check_report_effects",
        "yices",
    ),
]

ANSI = re.compile(r"\x1b\[[0-9;]*m")


def run_halmos(contract, function, solver):
    env = dict(os.environ, PYTHONUNBUFFERED="1", HALMOS_ALLOW_DOWNLOAD="1")
    cmd = [
        "halmos", "--contract", contract, "--function", function,
        "--solver", solver, "--solver-timeout-assertion", "60s", "--no-status",
    ]
    proc = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True, errors="replace")
    out = ANSI.sub("", proc.stdout + proc.stderr)
    lines = [l for l in out.splitlines() if re.match(r"^\[(PASS|FAIL|TIMEOUT|ERROR)\]", l)]
    build_failed = "Build failed" in out or "Compiler run failed" in out
    return lines, build_failed, out


def classify(lines, build_failed):
    if build_failed:
        return "BUILD-ERROR"
    if not lines:
        return "NO-RESULT"
    if any(l.startswith("[FAIL]") for l in lines):
        return "KILLED"
    if any(l.startswith("[TIMEOUT]") or l.startswith("[ERROR]") for l in lines):
        return "INCONCLUSIVE"
    return "SURVIVED"


def main():
    name_filter = sys.argv[1] if len(sys.argv) > 1 else ""
    selected = [m for m in MUTATIONS if name_filter in m[0]]
    report_path = os.path.join(ROOT, "proofs", "mutation-report.txt")
    mode = "a" if name_filter else "w"
    with open(report_path, mode, encoding="utf-8", newline="\n") as report:
        if not name_filter:
            report.write("Mutation checks\n===============\n")
            report.write("Each entry: one change to the library source, the Halmos check run against it,\n")
            report.write("and the outcome. KILLED means the check failed on the mutated code, as it should.\n\n")
        for name, rel, old, new, contract, function, solver in selected:
            path = os.path.join(ROOT, rel)
            with open(path, encoding="utf-8", newline="") as f:
                original = f.read()
            if original.count(old) != 1:
                verdict, lines = "NOT-APPLIED (pattern not found exactly once)", []
            else:
                try:
                    with open(path, "w", encoding="utf-8", newline="") as f:
                        f.write(original.replace(old, new))
                    lines, build_failed, _ = run_halmos(contract, function, solver)
                    verdict = classify(lines, build_failed)
                finally:
                    with open(path, "w", encoding="utf-8", newline="") as f:
                        f.write(original)
            stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            entry = [f"[{verdict}] {name}", f"  file: {rel}", f"  check: {contract} {function} (solver {solver})", f"  date: {stamp}"]
            entry += [f"  {l}" for l in lines]
            text = "\n".join(entry) + "\n\n"
            report.write(text)
            report.flush()
            print(text, end="", flush=True)


if __name__ == "__main__":
    main()
