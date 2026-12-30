#!/usr/bin/env bash
# Reruns the whole experiment and rewrites results/.
# Usage: run.sh [script ...], for example `run.sh setup a-today`; without arguments, all scripts in order.
# TOUCHSTONE_EXP_WORK keeps the libraries between calls; by default they go to a temporary directory that is removed at the end.
set -euo pipefail
export EXP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "${TOUCHSTONE_EXP_WORK:-}" ]; then
  TOUCHSTONE_EXP_WORK="$(mktemp -d)"
  trap 'rm -rf "$TOUCHSTONE_EXP_WORK"' EXIT
fi
mkdir -p "$TOUCHSTONE_EXP_WORK" "$EXP_DIR/results"
export TOUCHSTONE_EXP_WORK="$(cd "$TOUCHSTONE_EXP_WORK" && pwd -P)"

# Empty files, not /dev/null: a program that rewrites its configuration would replace the device.
empty="$TOUCHSTONE_EXP_WORK/empty"
mkdir -p "$empty" "$TOUCHSTONE_EXP_WORK/home" "$TOUCHSTONE_EXP_WORK/tmp"
: > "$empty/Rprofile"; : > "$empty/Renviron"; : > "$empty/gitconfig"

# No library and no configuration of the machine takes part, only the library that comes with R.
unset R_LIBS GITHUB_ACTIONS GITHUB_BASE_REF GITHUB_HEAD_REF
export R_LIBS_USER=NULL R_LIBS_SITE=NULL R_PROFILE_USER="$empty/Rprofile" R_ENVIRON_USER="$empty/Renviron"
export HOME="$TOUCHSTONE_EXP_WORK/home" TMPDIR="$TOUCHSTONE_EXP_WORK/tmp" GIT_CONFIG_GLOBAL="$empty/gitconfig"
export NO_COLOR=1 LC_ALL=C.UTF-8 TESTTHAT_PARALLEL=false _R_CHECK_FORCE_SUGGESTS_=false

scripts=("$@")
if [ ${#scripts[@]} -eq 0 ]; then
  scripts=(setup a-today b-namespaces c-old-dependency d-prototype e-clock e-preload f-compat f-tests g-pak)
fi
for s in "${scripts[@]}"; do
  start=$SECONDS
  echo "== $s" >&2
  Rscript --vanilla "$EXP_DIR/$s.R" 2> "$TOUCHSTONE_EXP_WORK/$s.log" |
    sed -e "s|$TOUCHSTONE_EXP_WORK|<work>|g" -e 's|[^ ]*/Rtmp[^/]*/|<tmp>/|g' -e 's/[[:space:]]*$//' > "$EXP_DIR/results/$s.txt" ||
    { tail -n 30 "$TOUCHSTONE_EXP_WORK/$s.log" >&2; exit 1; }
  echo "   $((SECONDS - start)) s" >&2
done
