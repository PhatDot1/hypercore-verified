#!/usr/bin/env bash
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
#            timeout. The vault checks (storage mappings keyed by symbolic addresses) are not
#            decided by cvc5-int; yices, the Halmos default, decides every vault check except
#            check_redeem_toVault_effects. The read-decoder checks pass with cvc5-int too, but
#            among the several thousand queries of the "every length" checks one or two hit the
#            timeout in each of two full runs (different checks each time); bitwuzla decides
#            all of them.
#   TIMEOUT  per-assertion solver timeout (default 60s)
#   LOOP     bound on repeated symbolic branches. Default: 300 for the three contracts with
#            "every length" checks, 20 otherwise (see halmos.toml)
#
# The exit status is non-zero if any check in the contracts that were run did not pass.
set -u
cd "$(dirname "$0")/.."

REQUIRED="CodecSymTest ReadSymTest ReadDynamicSymTest AssetIdsSymTest UnitsSymTest ShareMathLemmaSymTest ShareMathRangeSymTest ShareMathSym16Test ShareMathSym32Test VaultSymTest"
SOLVER="${SOLVER:-}"
TIMEOUT="${TIMEOUT:-60s}"
LOOP="${LOOP:-}"
export PYTHONUNBUFFERED=1 HALMOS_ALLOW_DOWNLOAD=1

assemble() {
  {
    echo "Halmos report"
    echo "============="
    echo "Each section below is the output of one invocation of proofs/run.sh for one test contract."
    echo "Lines are the result lines printed by Halmos, with terminal colour codes removed."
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
