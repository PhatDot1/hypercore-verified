#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Mutation checks for the symbolic tests and for the unit tests.

For each entry below the script changes the library source (one replacement, or several that
together make one defect), runs the named check, records whether the check now fails, and
restores the source file. The check is a Halmos check, or, when the solver column is "forge",
a set of Foundry tests (`forge test --match-contract <contract> --match-test <regex>`). A check
that still passes on the mutated code does not detect that defect ("SURVIVED"). A solver timeout
is recorded as "INCONCLUSIVE".

Four defects appear in two runs each: for three of them, one run where a weaker set of checks
or the default solver does not detect the defect and one with the check or solver that does;
for the fourth, a Halmos check and a unit test. The summary at the end of a full run counts
distinct defects and how many were killed by at least one run.

A tool invocation that produces no result within RUN_TIMEOUT seconds is stopped with its
child processes and repeated, up to three attempts; the entry is "NO-RESULT" if none completes.

Usage:  python proofs/mutation_check.py [name-filter]
Output: proofs/mutation-report.txt (rewritten on every full run, appended on filtered runs)

With HV_MUTATION_RESUME=1 a full run keeps the entries already recorded in the report for the
same commit (same defect, check and solver) and runs the remaining ones.
"""

import datetime
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# (name, file, original text, mutated text, test contract, check regex, solver)
# The two text fields are strings, or lists of equal length for a defect made of several
# replacements. Solver "forge" runs Foundry tests instead of Halmos.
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
        "if (!success || r.length != 160) return (false, p);\n        if (!_i64(r, 0)",
        "if (!success || r.length > 160) return (false, p);\n        if (!_i64(r, 0)",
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
        "read: position decoder accepts a 200-byte response (a length not among the five listed)",
        "src/CoreRead.sol",
        "if (!success || r.length != 160) return (false, p);\n        if (!_i64(r, 0)",
        "if (!success || (r.length != 160 && r.length != 200)) return (false, p);\n        if (!_i64(r, 0)",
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
        "asset ids: builder perp asset id accepts the default dex",
        "src/CoreAssetIds.sol",
        "        if (perpDexIndex == 0) revert IndexOutOfRange(perpDexIndex);\n",
        "",
        "AssetIdsSymTest",
        "check_builderPerp(Index|AssetId_revertsExactly)",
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
        "tick rule: floorWirePx returns its input unchanged (correspondence check)",
        "src/CoreUnits.sol",
        "return uint64(wirePx - (wirePx % wirePxIncrement(wirePx, szDecimals, isSpot)));",
        "wirePxIncrement(wirePx, szDecimals, isSpot);\n        return wirePx;",
        "UnitsSymTest",
        "check_floorWirePx_matchesFormulaPerMagnitude",
        "cvc5-int",
    ),
    (
        "tick rule: increment takes the smaller of the two units (correspondence check)",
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
        "notional: wire notional divided by the wrong scale (correspondence check)",
        "src/CoreUnits.sol",
        "return _mul(wirePx, wireSz) / WIRE_ONE;",
        "return _mul(wirePx, wireSz) / (WIRE_ONE / 10);",
        "UnitsSymTest",
        "check_wireNotionalDown_isQuotientOfProduct",
        "cvc5-int",
    ),
    (
        "notional: perp notional off by one (correspondence check)",
        "src/CoreUnits.sol",
        "    function perpNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {\n        return _mul(lots, rawPx);",
        "    function perpNotional(uint64 lots, uint64 rawPx) internal pure returns (uint256) {\n        return _mul(lots, rawPx) + 1;",
        "UnitsSymTest",
        "check_rawNotional_isProduct",
        "cvc5-int",
    ),
    (
        "notional: spot notional uses the price twice (correspondence check)",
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
        "share math: deposit without the virtual asset in the divisor (correspondence check)",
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
        "share math: virtual shares constant reduced to 1 (correspondence check)",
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
        "        if (newExternalAssets > MAX_TOTAL_ASSETS - idleAssets) revert TotalAssetsCapExceeded();\n        externalAssets = newExternalAssets;",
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
        "vault: redeem accepts the vault itself as receiver",
        "src/vault/ReferenceShareVault.sol",
        "        if (receiver == address(this)) revert ReceiverIsVault();\n        _requireFreshReport();\n        if (shares > balanceOf[msg.sender])",
        "        _requireFreshReport();\n        if (shares > balanceOf[msg.sender])",
        "VaultSymTest",
        "check_re(deem_effects|ceiverIsVault_reverts)",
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
    (
        "vault: staleness check removed from deposit and redeem",
        "src/vault/ReferenceShareVault.sol",
        ["        _requireFreshReport();\n        uint256 assetsBefore", "        _requireFreshReport();\n        if (shares > balanceOf"],
        ["        uint256 assetsBefore", "        if (shares > balanceOf"],
        "VaultSymTest",
        "check_(deposit|redeem)_staleness",
        "bitwuzla",
    ),
    (
        "vault: staleness compares with >= instead of >",
        "src/vault/ReferenceShareVault.sol",
        "block.timestamp - lastReportAt > maxReportAge",
        "block.timestamp - lastReportAt >= maxReportAge",
        "VaultSymTest",
        "check_(deposit|redeem)_staleness",
        "bitwuzla",
    ),
    (
        "vault: staleness applies also when nothing is held outside",
        "src/vault/ReferenceShareVault.sol",
        "            externalAssets != 0 && block.timestamp > lastReportAt\n",
        "            block.timestamp > lastReportAt\n",
        "VaultSymTest",
        "check_(deposit|redeem)_staleness",
        "bitwuzla",
    ),
    (
        "vault: assets and supply swapped in the four conversions",
        "src/vault/ReferenceShareVault.sol",
        ["return ShareMath.toShares(assets, totalAssets(), totalSupply);", "shares = ShareMath.toShares(assets, assetsBefore, totalSupply);", "return ShareMath.toAssets(shares, totalAssets(), totalSupply);", "assets = ShareMath.toAssets(shares, totalAssets(), totalSupply);"],
        ["return ShareMath.toShares(assets, totalSupply, totalAssets());", "shares = ShareMath.toShares(assets, totalSupply, assetsBefore);", "return ShareMath.toAssets(shares, totalSupply, totalAssets());", "assets = ShareMath.toAssets(shares, totalSupply, totalAssets());"],
        "VaultSymTest",
        "check_(deposit|redeem)_effects",
        "bitwuzla",
    ),
    (
        "vault: redeem pays all idle assets for any shares, in preview and action",
        "src/vault/ReferenceShareVault.sol",
        ["return ShareMath.toAssets(shares, totalAssets(), totalSupply);", "assets = ShareMath.toAssets(shares, totalAssets(), totalSupply);"],
        ["return idleAssets;", "assets = idleAssets;"],
        "VaultSymTest",
        "check_redeem_effects",
        "bitwuzla",
    ),
    (
        "vault: every deploy restarts the report clock",
        "src/vault/ReferenceShareVault.sol",
        "if (externalAssets == 0) lastReportAt = block.timestamp;",
        "lastReportAt = block.timestamp;",
        "VaultSymTest",
        "check_deploy_effects",
        "bitwuzla",
    ),
    (
        "vault: every deploy restarts the report clock (unit test)",
        "src/vault/ReferenceShareVault.sol",
        "if (externalAssets == 0) lastReportAt = block.timestamp;",
        "lastReportAt = block.timestamp;",
        "VaultDesignTest",
        "test_deploy_restartsClockOnlyFromZeroExternal",
        "forge",
    ),
    (
        "vault: reentrancy guard removed",
        "src/vault/ReferenceShareVault.sol",
        "        if (_entered) revert Reentrancy();\n",
        "",
        "VaultReentrancyTest",
        "test_",
        "forge",
    ),
    (
        "vault: recall does not credit idle assets",
        "src/vault/ReferenceShareVault.sol",
        "        externalAssets -= assets;\n        idleAssets += assets;",
        "        externalAssets -= assets;",
        "VaultSymTest",
        "check_recall_effects",
        "bitwuzla",
    ),
    (
        "vault: recall without the manager check",
        "src/vault/ReferenceShareVault.sol",
        "function recall(uint256 assets) external nonReentrant onlyManager {",
        "function recall(uint256 assets) external nonReentrant {",
        "VaultSymTest",
        "check_recall_effects",
        "bitwuzla",
    ),
    (
        "vault: redeem burns shares for a zero payment",
        "src/vault/ReferenceShareVault.sol",
        "        if (assets == 0) revert ZeroAssets();\n",
        "",
        "VaultSymTest",
        "check_redeem_effects",
        "bitwuzla",
    ),
    (
        "vault: minimum-shares bound ignored",
        "src/vault/ReferenceShareVault.sol",
        "        if (shares < minShares) revert SlippageExceeded();\n",
        "",
        "VaultSymTest",
        "check_depositMin_respectsMinimum",
        "bitwuzla",
    ),
    (
        "vault: minimum-assets bound ignored",
        "src/vault/ReferenceShareVault.sol",
        "        if (assets < minAssets) revert SlippageExceeded();\n",
        "",
        "VaultSymTest",
        "check_redeemMin_respectsMinimum",
        "bitwuzla",
    ),
    (
        "vault: share transfer to the vault accepted",
        "src/vault/ReferenceShareVault.sol",
        "        if (to == address(this)) revert ReceiverIsVault();\n",
        "",
        "VaultSymTest",
        "check_(transfer_effects|receiverIsVault_reverts)",
        "bitwuzla",
    ),
    (
        "vault: token call returning false accepted",
        "src/vault/ReferenceShareVault.sol",
        "abi.decode(ret, (uint256)) != 1",
        "abi.decode(ret, (uint256)) > 1",
        "VaultAssetCallsTest",
        "test_",
        "forge",
    ),
    (
        "vault: failed token call accepted",
        "src/vault/ReferenceShareVault.sol",
        "if (!success || (ret.length != 0",
        "if ((ret.length != 0",
        "VaultAssetCallsTest",
        "test_",
        "forge",
    ),
    (
        "vault: short return data from the token accepted",
        "src/vault/ReferenceShareVault.sol",
        "(ret.length < 32 || abi.decode(ret, (uint256)) != 1)",
        "(ret.length >= 32 && abi.decode(ret, (uint256)) != 1)",
        "VaultAssetCallsTest",
        "test_",
        "forge",
    ),
    (
        "vault: received amount not compared with the requested amount",
        "src/vault/ReferenceShareVault.sol",
        "        if (asset.balanceOf(address(this)) - balanceBefore != amount) revert UnexpectedAssetAmount();\n",
        "",
        "VaultDesignTest",
        "test_feeOnTransferAsset_depositReverts",
        "forge",
    ),
    (
        "vault: report age bound removed from the constructor",
        "src/vault/ReferenceShareVault.sol",
        "        if (maxReportAge_ == 0 || maxReportAge_ > MAX_REPORT_AGE) revert ReportAgeOutOfRange();\n",
        "",
        "VaultDesignTest",
        "test_constructor_boundsMaxReportAge",
        "forge",
    ),
    (
        "vault: deposit cap check removed (typed error)",
        "src/vault/ReferenceShareVault.sol",
        "        if (assets > MAX_TOTAL_ASSETS - assetsBefore) revert TotalAssetsCapExceeded();\n",
        "",
        "VaultSymTest",
        "check_deposit_effects",
        "bitwuzla",
    ),
    (
        "sender: wrong CoreWriter address",
        "src/CoreActionSender.sol",
        "address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;",
        "address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333334;",
        "CoreActionSenderTest",
        "test_",
        "forge",
    ),
    (
        "sender: class transfer direction inverted",
        "src/CoreActionSender.sol",
        "sendRaw(CoreActionCodec.encodeUsdClassTransfer(ntl, toPerp));",
        "sendRaw(CoreActionCodec.encodeUsdClassTransfer(ntl, !toPerp));",
        "CoreActionSenderTest",
        "test",
        "forge",
    ),
    (
        "sender: dex USDC transfer names another account",
        "src/CoreActionSender.sol",
        "CoreActionCodec.encodeDexUsdcTransfer(address(this), sourceDex, destinationDex, usd)",
        "CoreActionCodec.encodeDexUsdcTransfer(msg.sender, sourceDex, destinationDex, usd)",
        "ExampleCoreAccountTest",
        "test_actions_emitEncoderBytesAsTheContract",
        "forge",
    ),
    (
        "sender: checked order skips the price check",
        "src/CoreActionSender.sol",
        "        if (!CoreUnits.isValidWirePx(limitPx, szDecimals, isSpot)) {\n            revert InvalidLimitPx(limitPx);\n        }\n",
        "",
        "CheckedSendAndBoundedReadTest",
        "test_limitOrderChecked",
        "forge",
    ),
    (
        "sender: checked order skips the size check",
        "src/CoreActionSender.sol",
        "        if (sz == 0 || !CoreUnits.isValidWireSz(sz, szDecimals)) revert InvalidSz(sz);\n",
        "",
        "CheckedSendAndBoundedReadTest",
        "test_limitOrderChecked",
        "forge",
    ),
    (
        "sender: checked order accepts a zero size",
        "src/CoreActionSender.sol",
        "if (sz == 0 || !CoreUnits.isValidWireSz(sz, szDecimals))",
        "if (!CoreUnits.isValidWireSz(sz, szDecimals))",
        "CheckedSendAndBoundedReadTest",
        "test_limitOrderChecked",
        "forge",
    ),
    (
        "example trader: oracle price read with the asset id instead of the perp index",
        "src/examples/ExampleCoreTrader.sol",
        "CoreRead.oraclePxOfAsset(asset)",
        "CoreRead.oraclePx(asset)",
        "UnitsIdsBoundariesTest",
        "test_exampleTrader",
        "forge",
    ),
    (
        "example trader: asset info read with the asset id instead of the perp index",
        "src/examples/ExampleCoreTrader.sol",
        "CoreRead.perpAssetInfoOfAsset(asset)",
        "CoreRead.perpAssetInfo(asset)",
        "UnitsIdsBoundariesTest",
        "test_exampleTrader",
        "forge",
    ),
    (
        "example trader: slippage subtracted on a buy",
        "src/examples/ExampleCoreTrader.sol",
        "(10_000 + slippageBps)",
        "(10_000 - slippageBps)",
        "ExampleCoreTraderTest",
        "test_buyAtOracle_emitsValidOrder",
        "forge",
    ),
    (
        "example trader: owner check removed",
        "src/examples/ExampleCoreTrader.sol",
        "        if (msg.sender != owner) revert NotOwner();\n",
        "",
        "ExampleCoreTraderTest",
        "test_onlyOwner",
        "forge",
    ),
    (
        "example account: owner check removed",
        "src/examples/ExampleCoreAccount.sol",
        "        if (msg.sender != owner) revert NotOwner();\n",
        "",
        "ExampleCoreAccountTest",
        "test_onlyOwner",
        "forge",
    ),
    (
        "example account: margin summary read from the default dex",
        "src/examples/ExampleCoreAccount.sol",
        "CoreRead.accountMarginSummary(dex, self)",
        "CoreRead.accountMarginSummary(0, self)",
        "ExampleCoreAccountTest",
        "test_snapshot_readsBuilderMarketAtItsIndexAndDex",
        "forge",
    ),
    (
        "read: fixed-size word decoders accept a longer response",
        "src/CoreRead.sol",
        "if (r.length != 32 * words) return false;",
        "if (r.length < 32 * words) return false;",
        "ReadSymTest",
        "check_decode(SpotBalance_len128|UserVaultEquity_len96|DelegatorSummary_len160|Bbo_len96|BorrowLendUserState_len160|BorrowLendReserveState_len288|Uint64_len64)",
        "bitwuzla",
    ),
    (
        "read: margin summary decoder accepts a longer response",
        "src/CoreRead.sol",
        "r.length != 128",
        "r.length < 128",
        "ReadSymTest",
        "check_decodeAccountMarginSummary_len160",
        "bitwuzla",
    ),
    (
        "read: outcome status decoder accepts a longer response",
        "src/CoreRead.sol",
        "r.length != 96)",
        "r.length < 96)",
        "ReadSymTest",
        "check_decodeOutcomeStatus_len128",
        "bitwuzla",
    ),
    (
        "read: bool decoder accepts a longer response",
        "src/CoreRead.sol",
        "r.length != 32 ||",
        "r.length < 32 ||",
        "ReadSymTest",
        "check_decodeBool_len64",
        "bitwuzla",
    ),
    (
        "read: bool decoder accepts any byte value",
        "src/CoreRead.sol",
        "r.length != 32 || !_u(r, 0, 1)",
        "r.length != 32 || !_u(r, 0, 8)",
        "ReadSymTest",
        "check_decodeBool_len32",
        "bitwuzla",
    ),
    (
        "read: uint64 range check compares against 65 bits",
        "src/CoreRead.sol",
        "            if (!_u(r, i, 64)) return false;",
        "            if (!_u(r, i, 65)) return false;",
        "ReadSymTest",
        "check_decode(Uint64_len32|Bbo_len64|SpotBalance_len96)",
        "bitwuzla",
    ),
    (
        "read: int64 check accepts any 64-bit pattern without sign extension",
        "src/CoreRead.sol",
        "return v >= type(int64).min && v <= type(int64).max;",
        "return v >= type(int128).min && v <= type(int128).max;",
        "ReadSymTest",
        "check_decode(Position_len160|AccountMarginSummary_len128)",
        "bitwuzla",
    ),
    (
        "read: bounded read ignores the bound",
        "src/CoreRead.sol",
        "switch gt(size, maxResponseBytes)",
        "switch gt(size, not(0))",
        "CheckedSendAndBoundedReadTest",
        "test_rawReadBounded",
        "forge",
    ),
    (
        "read: bounded read does not advance the free memory pointer",
        "src/CoreRead.sol",
        "                mstore(0x40, and(add(add(response, 0x20), add(size, 0x1f)), not(0x1f)))\n",
        "",
        "CheckedSendAndBoundedReadTest",
        "test_rawReadBounded",
        "forge",
    ),
    (
        "read: asset info by asset id reads with the asset id",
        "src/CoreRead.sol",
        "return perpAssetInfo(CoreAssetIds.perpIndexOfAssetId(assetId));",
        "return perpAssetInfo(assetId);",
        "CheckedSendAndBoundedReadTest",
        "test_perpAssetInfoOfAsset_readsWithPerpIndex",
        "forge",
    ),
    (
        "codec: cancel by cloid accepts cloid 0",
        "src/CoreActionCodec.sol",
        "        if (cloid == NO_CLOID) revert ZeroCloid();\n        return",
        "        return",
        "CodecSymTest",
        "check_cancelByCloid_layout_roundTrip",
        "cvc5-int",
    ),
    (
        "codec: USDC dex transfer accepts a zero amount",
        "src/CoreActionCodec.sol",
        "        if (usd == 0) revert ZeroAmount();\n",
        "",
        "CodecSymTest",
        "check_dexUsdcTransfer",
        "cvc5-int",
    ),
    (
        "tick rule: ceilWirePx moves a valid price up by one increment",
        "src/CoreUnits.sol",
        "        if (remainder == 0) return wirePx;\n",
        "",
        "UnitsSymTest",
        "check_ceilWirePx_matchesFormulaPerMagnitude",
        "cvc5-int",
    ),
    (
        "tick rule: ceilWirePx rounds down",
        "src/CoreUnits.sol",
        "return _toUint64(uint256(wirePx) - remainder + increment);",
        "return _toUint64(uint256(wirePx) - remainder);",
        "UnitsIdsBoundariesTest",
        "test(Fuzz)?_ceil",
        "forge",
    ),
    (
        "tick rule: ceilWirePx accepts zero",
        "src/CoreUnits.sol",
        "        if (wirePx == 0) revert ZeroPrice();\n",
        "        if (wirePx == 0) return 0;\n",
        "UnitsSymTest",
        "check_ceilWirePx_zeroReverts",
        "cvc5-int",
    ),
    (
        "asset ids: HYPE token mapped to the general system address",
        "src/CoreAssetIds.sol",
        "        if (tokenIndex == hypeTokenIndex) return HYPE_SYSTEM_ADDRESS;\n",
        "",
        "AssetIdsSymTest",
        "check_tokenSystemAddress_withHype",
        "cvc5-int",
    ),
    (
        "asset ids: inverse accepts the general-form address of the HYPE token index",
        "src/CoreAssetIds.sol",
        "        if (tokenIndex == hypeTokenIndex) revert NotATokenSystemAddress(account);\n",
        "",
        "UnitsIdsBoundariesTest",
        "test_systemAddress_hype",
        "forge",
    ),
]

ANSI = re.compile(r"\x1b\[[0-9;]*m")
RUN_TIMEOUT = 900


def run_tool(cmd, env=None):
    """Runs a command and returns its combined output, or None if it did not finish in time."""
    proc = subprocess.Popen(
        cmd, cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        stdin=subprocess.DEVNULL, text=True, errors="replace",
    )
    try:
        out, _ = proc.communicate(timeout=RUN_TIMEOUT)
        return out
    except subprocess.TimeoutExpired:
        if os.name == "nt":
            subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)], capture_output=True)
        else:
            proc.kill()
        try:
            proc.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            pass
        return None


def run_halmos(contract, function, solver):
    env = dict(os.environ, PYTHONUNBUFFERED="1", HALMOS_ALLOW_DOWNLOAD="1")
    loop = "300" if contract in ("CodecSymTest", "ReadSymTest", "ReadDynamicSymTest") else "20"
    cmd = [
        "halmos", "--contract", contract, "--function", function,
        "--solver", solver, "--solver-timeout-assertion", "60s", "--loop", loop, "--no-status",
    ]
    out = ANSI.sub("", run_tool(cmd, env) or "")
    lines = [l for l in out.splitlines() if re.match(r"^\[(PASS|FAIL|TIMEOUT|ERROR)\]", l)]
    build_failed = "Build failed" in out or "Compiler run failed" in out
    return lines, build_failed, out


def run_forge(contract, function):
    cmd = ["forge", "test", "--match-contract", "^" + contract + "$", "--match-test", function]
    out = ANSI.sub("", run_tool(cmd) or "")
    build_failed = "Compiler run failed" in out or "Build failed" in out
    lines = []
    for l in out.splitlines():
        m = re.match(r"^\[(PASS|FAIL)[^\]]*\]\s+(\w+)", l)
        if m:
            lines.append(f"[{m.group(1)}] {m.group(2)}")
    return sorted(set(lines)), build_failed, out


def git_head():
    try:
        head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        dirty = subprocess.run(["git", "status", "--porcelain", "--", "src", "test"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        return head + (" (src/ or test/ differ from that commit)" if dirty else " (src/ and test/ as committed)")
    except OSError:
        return "unknown"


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
    head = git_head()
    recorded = {}
    resume = bool(os.environ.get("HV_MUTATION_RESUME")) and not name_filter and os.path.exists(report_path)
    if resume:
        with open(report_path, encoding="utf-8") as f:
            previous = f.read()
        if f"commit: {head}\n" in previous and "(src/ and test/ as committed)" in head:
            for block in previous.split("\n\n"):
                m = re.match(r"\[([A-Z-]+)\] (.*)\n  file: .*\n  check: (.*)\n", block + "\n")
                if m and m.group(1) in ("KILLED", "SURVIVED", "INCONCLUSIVE"):
                    recorded[(m.group(2), m.group(3))] = block.strip("\n").split("\n")
        else:
            resume = False
    mode = "a" if name_filter else "w"
    with open(report_path, mode, encoding="utf-8", newline="\n") as report:
        if not name_filter:
            report.write("Mutation checks\n===============\n")
            report.write("Each entry: one defect introduced into the library source, the check run against it\n")
            report.write("(a Halmos check, or Foundry tests where the entry says forge test), and the outcome.\n")
            report.write("KILLED means the check failed on the mutated code.\n")
            report.write(f"commit: {head}\n\n")
        results = []
        for name, rel, old, new, contract, function, solver in selected:
            path = os.path.join(ROOT, rel)
            with open(path, encoding="utf-8", newline="") as f:
                original = f.read()
            olds = old if isinstance(old, list) else [old]
            news = new if isinstance(new, list) else [new]
            how = "forge test" if solver == "forge" else f"solver {solver}"
            kept = recorded.get((name, f"{contract} {function} ({how})"))
            if kept:
                text = "\n".join(kept) + "\n\n"
                report.write(text)
                report.flush()
                print(text, end="", flush=True)
                results.append(((rel, str(old), str(new)), re.match(r"\[([A-Z-]+)\]", kept[0]).group(1)))
                continue
            if any(original.count(o) != 1 for o in olds):
                verdict, lines = "NOT-APPLIED (pattern not found exactly once)", []
            elif os.environ.get("HV_MUTATION_DRY_RUN"):
                verdict, lines = "APPLIES", []
            else:
                try:
                    mutated = original
                    for o, n in zip(olds, news):
                        mutated = mutated.replace(o, n)
                    with open(path, "w", encoding="utf-8", newline="") as f:
                        f.write(mutated)
                    for _attempt in range(3):
                        if solver == "forge":
                            lines, build_failed, _ = run_forge(contract, function)
                        else:
                            lines, build_failed, _ = run_halmos(contract, function, solver)
                        verdict = classify(lines, build_failed)
                        if verdict != "NO-RESULT":
                            break
                finally:
                    with open(path, "w", encoding="utf-8", newline="") as f:
                        f.write(original)
            stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            entry = [f"[{verdict}] {name}", f"  file: {rel}", f"  check: {contract} {function} ({how})", f"  date: {stamp}"]
            entry += [f"  {l}" for l in lines]
            text = "\n".join(entry) + "\n\n"
            report.write(text)
            report.flush()
            print(text, end="", flush=True)
            results.append(((rel, str(old), str(new)), verdict))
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
