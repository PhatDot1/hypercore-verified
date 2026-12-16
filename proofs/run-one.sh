#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Runs the Halmos checks of one test contract, optionally restricted to a name prefix.
# Usage: proofs/run-one.sh <Contract> [function-prefix] [solver] [timeout]
set -u
contract="$1"; prefix="${2:-check_}"; solver="${3:-cvc5-int}"; timeout="${4:-60s}"
export PYTHONUNBUFFERED=1 HALMOS_ALLOW_DOWNLOAD=1
halmos --contract "$contract" --function "$prefix" --solver "$solver" \
  --solver-timeout-assertion "$timeout" --no-status 2>&1 \
  | sed 's/\x1b\[[0-9;]*m//g' | grep -E "^Running|^\[(PASS|FAIL|TIMEOUT|ERROR)\]|^Symbolic test result|Counterexample|^\s+p_|WARNING|ERROR"
