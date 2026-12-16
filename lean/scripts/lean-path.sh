# SPDX-License-Identifier: MIT
# Sourced by check.sh in local mode. Builds LEAN_PATH from the package build directories of an
# existing project that already has mathlib built (HV_MATHLIB_FROM), plus this project's own
# build directory. Nothing is written outside this project.
pk="$HV_MATHLIB_FROM/.lake/packages"
lp="$(pwd -W 2>/dev/null || pwd)/.lake/build/lib/lean"
for d in "$pk"/*/; do
  lib="${d}.lake/build/lib/lean"
  [ -d "$lib" ] && lp="$lp;$(cd "$lib" && (pwd -W 2>/dev/null || pwd))"
done
export LEAN_PATH="$lp"
