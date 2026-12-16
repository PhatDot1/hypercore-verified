#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Builds the Lean library, checks that no proof is skipped, and prints the axiom report.
#
# Two ways to build:
#
#   bash lean/scripts/check.sh
#       Standard: `lake build`. Lake fetches mathlib at the tag pinned in lakefile.toml and
#       lake-manifest.json (several GB once built, or use `lake exe cache get`).
#
#   HV_MATHLIB_FROM=/path/to/a/project/with/mathlib/built bash lean/scripts/check.sh
#       Local: no download. Each file is compiled with `lean` directly, with LEAN_PATH pointing
#       at the package build directories of that other project (same toolchain, same mathlib
#       tag) and with the options of lakefile.toml. Nothing is written outside this directory.
#
# Exit status is non-zero if the build fails, if `sorry`, `admit`, `native_decide` or an
# `axiom` declaration appears in the sources, or if an audited theorem depends on an axiom other
# than propext, Classical.choice and Quot.sound.
set -u
cd "$(dirname "$0")/.."
export PATH="$HOME/.elan/bin:$PATH"
status=0
MODULES="ShareMath Tick Units Vault"
OPTS="-D autoImplicit=false -D relaxedAutoImplicit=false"

echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "commit: $(git rev-parse HEAD 2>/dev/null) $(git diff --quiet HEAD -- . 2>/dev/null && echo '(lean/ unchanged since that commit)' || echo '(lean/ has changes not in that commit)')"
echo
echo "== toolchain =="
cat lean-toolchain
lean --version
echo "mathlib: $(grep -B2 -A3 '"name": "mathlib"' lake-manifest.json | grep -E '"rev"|"inputRev"' | tr -d ' ",' | tr '\n' ' ')"

echo
if [ -n "${HV_MATHLIB_FROM:-}" ]; then
  echo "== build (local mode: lean with LEAN_PATH, prebuilt mathlib from another project) =="
  . scripts/lean-path.sh
  out=".lake/build/lib/lean"
  mkdir -p "$out/HyperCoreVerified"
  for m in $MODULES; do
    if lean $OPTS -o "$out/HyperCoreVerified/$m.olean" "HyperCoreVerified/$m.lean"; then
      echo "ok   HyperCoreVerified/$m.lean"
    else
      echo "FAIL HyperCoreVerified/$m.lean"; exit 1
    fi
  done
  if lean $OPTS -o "$out/HyperCoreVerified.olean" HyperCoreVerified.lean; then
    echo "ok   HyperCoreVerified.lean"
  else
    echo "FAIL HyperCoreVerified.lean"; exit 1
  fi
  run_lean() { lean $OPTS "$@"; }
else
  echo "== build (lake build) =="
  if ! lake build; then echo "FAIL: lake build failed"; exit 1; fi
  run_lean() { lake env lean "$@"; }
fi

echo
echo "== forbidden tokens (sorry / admit / axiom / native_decide) =="
if grep -rnE '\b(sorry|admit|native_decide)\b|^\s*axiom\b' HyperCoreVerified HyperCoreVerified.lean; then
  echo "FAIL: forbidden token found"; status=1
else
  echo "none found"
fi

echo
echo "== every theorem is audited =="
# Compared by name: the public theorems declared in the sources and the theorems named in
# scripts/Axioms.lean must be the same set.
declared_names="$(grep -hE '^theorem ' HyperCoreVerified/*.lean | sed -E 's/^theorem +([A-Za-z0-9_.]+).*/\1/' | sort)"
audited_names="$(grep -E '^#print axioms' scripts/Axioms.lean | sed -E 's/^#print axioms +(HyperCoreVerified\.)?([A-Za-z0-9_.]+).*/\2/' | tr -d '\r' | sort)"
declared="$(echo "$declared_names" | grep -c .)"
audited="$(echo "$audited_names" | grep -c .)"
echo "public theorems declared: $declared, audited: $audited"
if [ "$declared_names" != "$audited_names" ]; then
  echo "FAIL: the audit list and the declared theorems differ:"
  diff <(echo "$declared_names") <(echo "$audited_names")
  status=1
else
  echo "the two lists contain the same names"
fi

echo
echo "== axiom report =="
report="$(run_lean scripts/Axioms.lean 2>&1)"
rc=$?
echo "$report"
if [ $rc -ne 0 ]; then echo "FAIL: axiom audit file did not compile"; status=1; fi
if echo "$report" | grep -q 'sorryAx'; then echo "FAIL: sorryAx present"; status=1; fi
bad="$(echo "$report" | tr -d '\r' | tr '\n' ' ' \
  | grep -oE "depends on axioms: \[[^]]*\]" \
  | sed -E 's/depends on axioms: \[//; s/\]//' | tr ',' '\n' | sed -E 's/^ +| +$//g' \
  | grep -vE '^(propext|Classical\.choice|Quot\.sound)$' | sort -u)"
reported_names="$(echo "$report" | tr -d '\r' | grep -oE "^'[^']+' (depends on axioms|does not depend on any axioms)" \
  | sed -E "s/^'(HyperCoreVerified\.)?([^']+)'.*/\2/" | sort)"
seen="$(echo "$reported_names" | grep -c .)"
echo
echo "audited theorems: $audited, reports received: $seen"
if [ "$audited_names" != "$reported_names" ]; then
  echo "FAIL: the reports received do not name the audited theorems"; status=1
fi
if [ -n "$bad" ]; then
  echo "FAIL: non-standard axioms: $bad"; status=1
else
  echo "axioms used: subset of {propext, Classical.choice, Quot.sound}"
fi

echo
if [ $status -eq 0 ]; then echo "CHECK PASSED"; else echo "CHECK FAILED"; fi
exit $status
