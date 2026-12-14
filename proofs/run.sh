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
#            integers), except for VaultSymTest, which uses bitwuzla. The arithmetic checks
#            are not decided by a bit-vector solver within the timeout, and the vault checks
#            (storage mappings keyed by symbolic addresses) are not decided by cvc5-int. yices,
#            the Halmos default, decides every vault check except check_redeem_toVault_effects.
#   TIMEOUT  per-assertion solver timeout (default 60s)
#   LOOP     bound on repeated symbolic branches (default 300, see halmos.toml)
#
# The exit status is non-zero if any check in the contracts that were run did not pass.
set -u
cd "$(dirname "$0")/.."

REQUIRED="CodecSymTest ReadSymTest ReadDynamicSymTest AssetIdsSymTest UnitsSymTest ShareMathLemmaSymTest ShareMathRangeSymTest ShareMathSym16Test ShareMathSym32Test VaultSymTest"
SOLVER="${SOLVER:-}"
TIMEOUT="${TIMEOUT:-60s}"
LOOP="${LOOP:-300}"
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
  local contract="$1" log="proofs/logs/$1.txt" tmp status solver
  solver="$SOLVER"
  if [ -z "$solver" ]; then
    case "$contract" in
      VaultSymTest) solver=bitwuzla ;;
      *) solver=cvc5-int ;;
    esac
  fi
  tmp="$(mktemp)"
  halmos --contract "$contract" --function check_ --solver "$solver" \
    --solver-timeout-assertion "$TIMEOUT" --loop "$LOOP" --no-status > "$tmp" 2>&1
  status=$?
  {
    echo "## $contract"
    echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "tool: $(halmos --version 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | head -1)"
    echo "command: halmos --contract $contract --function check_ --solver $solver --solver-timeout-assertion $TIMEOUT --loop $LOOP --no-status"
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
