#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Runs the Halmos checks and writes the result lines to proofs/logs/<Contract>.txt, then
# assembles proofs/halmos-report.txt from those files.
#
# Usage:
#   proofs/run.sh                 run the required set (every check in it is expected to pass)
#   proofs/run.sh <Contract>...   run the named test contracts only
#   proofs/run.sh --assemble      only rebuild halmos-report.txt from the existing logs
#
# Environment:
#   SOLVER   solver passed to Halmos. Default: cvc5-int (cvc5 with bit-vectors translated to
#            integers), except for VaultSymTest and ReadSymTest, which use bitwuzla. The checks
#            with division or remainder are not decided by a bit-vector solver within the
#            timeout. The vault checks (storage mappings keyed by symbolic addresses) and the
#            read-decoder checks are run with bitwuzla.
#   TIMEOUT  per-assertion solver timeout (default 240s; the CI job uses the same value)
#   LOOP     bound on repeated symbolic branches. Default: 300 for the three contracts with
#            "every length" checks, 20 otherwise (see halmos.toml)
#
# The exit status is non-zero if any check in the contracts that were run did not pass.
set -u
cd "$(dirname "$0")/.."

REQUIRED="CodecSymTest ReadSymTest ReadDynamicSymTest AssetIdsSymTest UnitsSymTest ShareMathLemmaSymTest ShareMathRangeSymTest ShareMathSym16Test ShareMathSym32Test VaultSymTest"
SOLVER="${SOLVER:-}"
TIMEOUT="${TIMEOUT:-240s}"
LOOP="${LOOP:-}"
export PYTHONUNBUFFERED=1 HALMOS_ALLOW_DOWNLOAD=1

assemble() {
  {
    echo "Halmos report"
    echo "============="
    echo "Each section below is the output of Halmos for one test contract, as written by"
    echo "proofs/run.sh. Lines are the result lines printed by Halmos, with terminal colour codes"
    echo "removed. The checks run on the bytecode of the test contracts (which include the"
    echo "library code and, for VaultSymTest, VaultHarness and MockERC20) as compiled with the"
    echo "settings of foundry.toml."
    echo
    echo "assembled: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "commit: $(git rev-parse HEAD 2>/dev/null) $(git diff --quiet HEAD -- src test foundry.toml halmos.toml 2>/dev/null && echo '(src/, test/ and the build settings as committed)' || echo '(src/, test/ or the build settings differ from that commit)')"
    echo "halmos: $(halmos --version 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | tail -1)"
    echo "forge: $(forge --version 2>&1 | head -1)"
    echo "compiler settings: $(grep -E '^(solc_version|evm_version|optimizer|optimizer_runs) ' foundry.toml | tr -d '"' | tr '\n' ';' | sed 's/;$//; s/;/, /g')"
    for exe in "$HOME"/.halmos/solvers/*; do
      [ -e "$exe" ] || continue
      echo "solver binary: $(basename "$exe") sha256 $(sha256sum "$exe" | cut -d' ' -f1) ($("$exe" --version 2>&1 | head -1 | tr -d '\r'))"
    done
    echo "contracts: $(ls proofs/logs/*.txt 2>/dev/null | wc -l | tr -d ' '), checks passed: $(cat proofs/logs/*.txt 2>/dev/null | grep -c '^\[PASS\]'), not passed: $(cat proofs/logs/*.txt 2>/dev/null | grep -cE '^\[(FAIL|TIMEOUT|ERROR)\]')"
    echo
    for f in proofs/logs/*.txt; do
      [ -e "$f" ] || continue
      cat "$f"
      echo
    done
  } > proofs/halmos-report.txt
}

run_one() {
  local contract="$1" log="proofs/logs/$1.txt" tmp status solver loop
  loop="$LOOP"
  if [ -z "$loop" ]; then
    case "$contract" in
      CodecSymTest|ReadSymTest|ReadDynamicSymTest) loop=300 ;;
      *) loop=20 ;;
    esac
  fi
  solver="$SOLVER"
  if [ -z "$solver" ]; then
    case "$contract" in
      VaultSymTest|ReadSymTest) solver=bitwuzla ;;
      *) solver=cvc5-int ;;
    esac
  fi
  tmp="$(mktemp)"
  halmos --contract "$contract" --function check_ --solver "$solver" \
    --solver-timeout-assertion "$TIMEOUT" --loop "$loop" --no-status > "$tmp" 2>&1
  status=$?
  {
    echo "## $contract"
    echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "tool: $(halmos --version 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | head -1)"
    echo "command: halmos --contract $contract --function check_ --solver $solver --solver-timeout-assertion $TIMEOUT --loop $loop --no-status"
    echo "exit status: $status"
    sed 's/\x1b\[[0-9;]*m//g' "$tmp" \
      | grep -E "^Running|^\[(PASS|FAIL|TIMEOUT|ERROR)\]|^Symbolic test result|^Counterexample|^\s+p_|^WARNING|^ERROR|^Error|loop unrolling bound"
  } > "$log"
  rm -f "$tmp"
  cat "$log"
  return $status
}

mkdir -p proofs/logs
case "${1:-}" in
  --assemble) assemble; exit 0 ;;
  "") set -- $REQUIRED ;;
esac

failed=0
for c in "$@"; do
  run_one "$c" || failed=1
done
assemble
exit $failed
