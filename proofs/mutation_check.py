#!/usr/bin/env python3
"""Mutation checks for the symbolic tests.

For each entry below the script changes one expression in the library source, runs the named
Halmos check, records whether the check now fails, and restores the source file. A check that
still passes on the mutated code would be vacuous for that defect ("SURVIVED"). A solver
timeout is recorded as "INCONCLUSIVE".

Three defects appear in two runs each: one where a weaker set of checks or the default solver
does not detect the defect, and one with the check or solver that does. The summary at the end
of a full run counts distinct defects and how many were killed by at least one run.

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
        "bitwuzla",
    ),
    (
        "read: position decoder skips the range check of one field",
        "src/CoreRead.sol",
        "if (!_i64(r, 0) || !_u(r, 1, 64) || !_i64(r, 2) || !_u(r, 3, 32) || !_u(r, 4, 1)) return (false, p);",
        "if (!_i64(r, 0) || !_u(r, 1, 64) || !_i64(r, 2) || !_u(r, 4, 1)) return (false, p);",
        "ReadSymTest",
        "check_decodePosition_len160",
        "bitwuzla",
    ),
    (
        "read: position decoder rejects a well-formed 200-byte response (a length not among the five listed)",
        "src/CoreRead.sol",
        "if (!success || r.length < 160) return (false, p);\n        if (!_i64(r, 0)",
        "if (!success || r.length < 160 || r.length == 200) return (false, p);\n        if (!_i64(r, 0)",
        "ReadSymTest",
        "check_decodePosition_everyLengthUpTo256",
        "bitwuzla",
    ),
    (
        "read: variable-size readers accept a 40-byte response",
        "src/CoreRead.sol",
        "if (!success || r.length < 64) revert PrecompileReadFailed(precompile);",
        "if (!success || r.length < 40) revert PrecompileReadFailed(precompile);",
        "ReadDynamicSymTest",
        "check_dynamicReaders_revertOnShortResponse",
        "cvc5-int",
    ),
    (
        "read: variable-size readers ignore a failed call",
        "src/CoreRead.sol",
        "if (!success || r.length < 64) revert PrecompileReadFailed(precompile);",
        "if (success && r.length < 64) revert PrecompileReadFailed(precompile);",
        "ReadDynamicSymTest",
        "check_dynamicReaders_revertOnFailedCall",
        "cvc5-int",
    ),
    (
        "read: perpAssetInfo reads the spot info precompile",
        "src/CoreRead.sol",
        "abi.decode(_readDynamic(PERP_ASSET_INFO, abi.encode(perp)), (PerpAssetInfo));",
        "abi.decode(_readDynamic(SPOT_INFO, abi.encode(perp)), (PerpAssetInfo));",
        "ReadDynamicSymTest",
        "check_perpAssetInfo_returnsEncodedValue",
        "cvc5-int",
    ),
    (
        "codec: add API wallet decoder skips the padding check for names longer than 96 bytes",
        "src/CoreActionCodec.sol",
        "if (w & padMask != 0) revert NonCanonicalString();",
        "if (len <= 96 && w & padMask != 0) revert NonCanonicalString();",
        "CodecSymTest",
        "check_addApiWallet_decode_isCanonical_everyLengthUpTo128",
        "cvc5-int",
    ),
    (
        "read: wrong precompile address",
        "src/CoreRead.sol",
        "address internal constant BBO = 0x000000000000000000000000000000000000080e;",
        "address internal constant BBO = 0x000000000000000000000000000000000000080b;",
        "ReadSymTest",
        "check_precompileAddresses",
        "bitwuzla",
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
        "asset ids: perp index of a builder perp keeps the 100000 offset",
        "src/CoreAssetIds.sol",
        "return assetId - BUILDER_PERP_OFFSET;",
        "return assetId;",
        "AssetIdsSymTest",
        "check_perpIndexOfAssetId",
        "cvc5-int",
    ),
    (
        "asset ids: perp index accepts the unused range 100000 to 109999",
        "src/CoreAssetIds.sol",
        "if (assetId < BUILDER_PERP_OFFSET + BUILDER_PERP_DEX_SPAN || assetId >= OUTCOME_ASSET_OFFSET) {",
        "if (assetId < BUILDER_PERP_OFFSET || assetId >= OUTCOME_ASSET_OFFSET) {",
        "AssetIdsSymTest",
        "check_perpIndexOfAssetId",
        "cvc5-int",
    ),
    (
        "asset ids: builder perp index accepts the default dex",
        "src/CoreAssetIds.sol",
        "if (perpDexIndex == 0) revert IndexOutOfRange(perpDexIndex);\n        return builderPerpAssetId(perpDexIndex, indexInMeta) - BUILDER_PERP_OFFSET;",
        "return builderPerpAssetId(perpDexIndex, indexInMeta) - BUILDER_PERP_OFFSET;",
        "AssetIdsSymTest",
        "check_builderPerpIndex",
        "cvc5-int",
    ),
    (
        "asset ids: asset id of a perp index may enter the outcome range",
        "src/CoreAssetIds.sol",
        "if (perpIndex >= OUTCOME_ASSET_OFFSET - BUILDER_PERP_OFFSET) revert NotAPerpIndex(perpIndex);",
        "if (perpIndex >= OUTCOME_ASSET_OFFSET) revert NotAPerpIndex(perpIndex);",
        "AssetIdsSymTest",
        "check_assetIdOfPerpIndex",
        "cvc5-int",
    ),
    (
        "asset ids: dex of an asset id splits at the wrong span",
        "src/CoreAssetIds.sol",
        "return (perpIndex / BUILDER_PERP_DEX_SPAN, perpIndex % BUILDER_PERP_DEX_SPAN);",
        "return (perpIndex / 1000, perpIndex % 1000);",
        "AssetIdsSymTest",
        "check_perpDexOfAssetId",
        "cvc5-int",
    ),
    (
        "codec: USDC dex transfer sends perp units as wei (factor 1 instead of 100)",
        "src/CoreActionCodec.sol",
        "uint64 internal constant USDC_WEI_PER_PERP_USD_UNIT = 100;",
        "uint64 internal constant USDC_WEI_PER_PERP_USD_UNIT = 1;",
        "CodecSymTest",
        "check_dexUsdcTransfer",
        "cvc5-int",
    ),
    (
        "codec: USDC dex transfer accepts equal source and destination",
        "src/CoreActionCodec.sol",
        "        if (sourceDex == destinationDex) revert SameSourceAndDestination(sourceDex);\n",
        "",
        "CodecSymTest",
        "check_dexUsdcTransfer",
        "cvc5-int",
    ),
    (
        "codec: USDC dex transfer swaps source and destination",
        "src/CoreActionCodec.sol",
        "return encodeSendAsset(account, address(0), sourceDex, destinationDex, USDC_TOKEN, uint64(weiAmount));",
        "return encodeSendAsset(account, address(0), destinationDex, sourceDex, USDC_TOKEN, uint64(weiAmount));",
        "CodecSymTest",
        "check_dexUsdcTransfer",
        "cvc5-int",
    ),
    (
        "codec: USDC dex transfer truncates the wei amount instead of reverting",
        "src/CoreActionCodec.sol",
        "        if (weiAmount > type(uint64).max) revert AmountTooLarge(weiAmount);\n",
        "",
        "CodecSymTest",
        "check_dexUsdcTransfer",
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
        "tick rule: floorWirePx returns its input unchanged (survives the three direct checks)",
        "src/CoreUnits.sol",
        "return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));",
        "wirePxIncrement(wirePx, szDecimals, isSpot);\n        return wirePx;",
        "UnitsSymTest",
        "check_floorWirePx_(roundsDownWithinIncrement|fixesPricesThatPassIsValid|neverRevertsForValidDecimals)",
        "cvc5-int",
    ),
    (
        "tick rule: floorWirePx returns its input unchanged (Lean bridge check)",
        "src/CoreUnits.sol",
        "return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));",
        "wirePxIncrement(wirePx, szDecimals, isSpot);\n        return wirePx;",
        "UnitsSymTest",
        "check_floorWirePx_matchesFormulaPerMagnitude",
        "cvc5-int",
    ),
    (
        "tick rule: increment takes the smaller of the two units (Lean bridge check)",
        "src/CoreUnits.sol",
        "return figureUnit > decimalUnit ? figureUnit : decimalUnit;",
        "return figureUnit > decimalUnit ? decimalUnit : figureUnit;",
        "UnitsSymTest",
        "check_floorWirePx_matchesFormulaPerMagnitude",
        "cvc5-int",
    ),
    (
        "tick rule: floorWirePx maps zero to a non-zero price",
        "src/CoreUnits.sol",
        "return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));",
        "if (wirePx == 0) return 1;\n        return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));",
        "UnitsSymTest",
        "check_floorWirePx_zero",
        "cvc5-int",
    ),
    (
        "notional: wire notional divided by the wrong scale (Lean bridge check)",
        "src/CoreUnits.sol",
        "return _mul(wirePx, wireSz) / WIRE_ONE;",
        "return _mul(wirePx, wireSz) / (WIRE_ONE / 10);",
        "UnitsSymTest",
        "check_wireNotionalDown_isQuotientOfProduct",
        "cvc5-int",
    ),
    (
        "notional: perp notional off by one (Lean bridge check)",
        "src/CoreUnits.sol",
        "    function perpNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {\n        return _mul(lots, rawPx);",
        "    function perpNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {\n        return _mul(lots, rawPx) + 1;",
        "UnitsSymTest",
        "check_rawNotional_isProduct",
        "cvc5-int",
    ),
    (
        "notional: spot notional uses the price twice (Lean bridge check)",
        "src/CoreUnits.sol",
        "    function spotNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {\n        return _mul(lots, rawPx);",
        "    function spotNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {\n        return _mul(rawPx, rawPx);",
        "UnitsSymTest",
        "check_rawNotional_isProduct",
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
        "share math: deposit without the virtual asset in the divisor (Lean bridge check)",
        "src/vault/ShareMath.sol",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + 1);",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets == 0 ? 1 : totalAssets);",
        "ShareMathLemmaSymTest",
        "check_toShares_isMulDivDown",
        "cvc5-int",
    ),
    (
        "share math: deposit without the virtual asset in the divisor, second solver",
        "src/vault/ShareMath.sol",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets + 1);",
        "return mulDivDown(assets, totalShares + VIRTUAL_SHARES, totalAssets == 0 ? 1 : totalAssets);",
        "ShareMathLemmaSymTest",
        "check_toShares_isMulDivDown",
        "yices",
    ),
    (
        "share math: virtual shares constant reduced to 1 (Lean bridge check)",
        "src/vault/ShareMath.sol",
        "uint256 internal constant VIRTUAL_SHARES = 1e6;",
        "uint256 internal constant VIRTUAL_SHARES = 1;",
        "ShareMathLemmaSymTest",
        "check_toShares_isMulDivDown|check_toAssets_isMulDivDown",
        "cvc5-int",
    ),
    (
        "share math: supported range widened to 128 bits (no-wrap premise of the Lean proof)",
        "src/vault/ShareMath.sol",
        "uint256 internal constant MAX_AMOUNT = type(uint128).max >> 1;",
        "uint256 internal constant MAX_AMOUNT = type(uint128).max;",
        "ShareMathRangeSymTest",
        "check_maxAmountConstant",
        "cvc5-int",
    ),
    (
        "vault: deposit credits one unit too many",
        "src/vault/ReferenceShareVault.sol",
        "        idleAssets += assets;\n        totalSupply += shares;",
        "        idleAssets += assets + 1;\n        totalSupply += shares;",
        "VaultSymTest",
        "check_deposit_effects",
        "bitwuzla",
    ),
    (
        "vault: redeem does not reduce the supply",
        "src/vault/ReferenceShareVault.sol",
        "        balanceOf[msg.sender] -= shares;\n        totalSupply -= shares;\n        idleAssets -= assets;",
        "        balanceOf[msg.sender] -= shares;\n        idleAssets -= assets;",
        "VaultSymTest",
        "check_redeem_effects",
        "bitwuzla",
    ),
    (
        "vault: redeem pays without reducing idle assets (insolvency)",
        "src/vault/ReferenceShareVault.sol",
        "        totalSupply -= shares;\n        idleAssets -= assets;",
        "        totalSupply -= shares;",
        "VaultSymTest",
        "check_redeem_effects",
        "bitwuzla",
    ),
    (
        "vault: total assets read from the token balance (donation moves the price)",
        "src/vault/ReferenceShareVault.sol",
        "return idleAssets + externalAssets;",
        "return asset.balanceOf(address(this)) + externalAssets;",
        "VaultSymTest",
        "check_donation_doesNotMovePrice",
        "bitwuzla",
    ),
    (
        "vault: deploy without the manager check",
        "src/vault/ReferenceShareVault.sol",
        "function deploy(uint256 assets) external nonReentrant onlyManager {",
        "function deploy(uint256 assets) external nonReentrant {",
        "VaultSymTest",
        "check_deploy_effects",
        "bitwuzla",
    ),
    (
        "vault: report without the total assets cap",
        "src/vault/ReferenceShareVault.sol",
        "        if (idleAssets + newExternalAssets > MAX_TOTAL_ASSETS) revert TotalAssetsCapExceeded();\n        externalAssets = newExternalAssets;",
        "        externalAssets = newExternalAssets;",
        "VaultSymTest",
        "check_report_effects",
        "bitwuzla",
    ),
    (
        "vault: deposit without the share supply cap (Lean invariant supply_le_max)",
        "src/vault/ReferenceShareVault.sol",
        "        if (totalSupply + shares > ShareMath.MAX_AMOUNT) revert ShareSupplyCapExceeded();\n",
        "",
        "VaultSymTest",
        "check_deposit_effects",
        "bitwuzla",
    ),
    (
        "vault: total assets cap raised (constant used by the Lean model)",
        "src/vault/ReferenceShareVault.sol",
        "uint256 public constant MAX_TOTAL_ASSETS = type(uint112).max;",
        "uint256 public constant MAX_TOTAL_ASSETS = type(uint128).max;",
        "VaultSymTest",
        "check_initialState",
        "bitwuzla",
    ),
    (
        "vault: redeem to the vault itself skips the idle-asset reduction",
        "src/vault/ReferenceShareVault.sol",
        "        totalSupply -= shares;\n        idleAssets -= assets;",
        "        totalSupply -= shares;\n        if (receiver != address(this)) idleAssets -= assets;",
        "VaultSymTest",
        "check_redeem_toVault_effects",
        "bitwuzla",
    ),
    (
        "vault: transfer does not debit the sender",
        "src/vault/ReferenceShareVault.sol",
        "        balanceOf[msg.sender] -= shares;\n        balanceOf[to] += shares;",
        "        balanceOf[to] += shares;",
        "VaultSymTest",
        "check_transfer_effects",
        "bitwuzla",
    ),
]

ANSI = re.compile(r"\x1b\[[0-9;]*m")


def run_halmos(contract, function, solver):
    env = dict(os.environ, PYTHONUNBUFFERED="1", HALMOS_ALLOW_DOWNLOAD="1")
    loop = "300" if contract in ("CodecSymTest", "ReadSymTest", "ReadDynamicSymTest") else "20"
    cmd = [
        "halmos", "--contract", contract, "--function", function,
        "--solver", solver, "--solver-timeout-assertion", "60s", "--loop", loop, "--no-status",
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
        results = []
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
            results.append(((rel, old, new), verdict))
        if not name_filter:
            # A defect (one change to one file) can be the subject of several runs, with
            # different checks or solvers. It counts as detected if any of its runs killed it.
            defects = {}
            for key, verdict in results:
                defects.setdefault(key, []).append(verdict)
            killed = sum(1 for v in defects.values() if "KILLED" in v)
            count = lambda x: sum(1 for _, v in results if v == x)
            summary = (
                "Summary\n-------\n"
                f"runs: {len(results)} (KILLED {count('KILLED')}, INCONCLUSIVE {count('INCONCLUSIVE')}, "
                f"SURVIVED {count('SURVIVED')}, other {len(results) - count('KILLED') - count('INCONCLUSIVE') - count('SURVIVED')})\n"
                f"distinct defects: {len(defects)}\n"
                f"defects killed by at least one run: {killed}\n"
                f"defects not killed by any run: {len(defects) - killed}\n"
            )
            report.write(summary)
            print(summary, end="", flush=True)


if __name__ == "__main__":
    main()
