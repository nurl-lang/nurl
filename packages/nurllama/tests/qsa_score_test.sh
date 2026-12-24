#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/qsa_score_test.sh — lk_qsa_score writes each past-budget
#  position's block scores (Σ_h relu(q·pool) / √dhi), leaving
#  within-budget positions untouched, on random queries and pools with
#  negative entries, at positions below, at and past the budget, one
#  position and batches, several nhi·dhi shapes. The CPU backend runs
#  the serial body, CUDA the shared-memory block body; both must match
#  the host recomputation within an FMA tolerance.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/qsa_score_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-qsa-score.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the score test"
if ! env -u LD_LIBRARY_PATH $NURL tests/qsa_score_test.nu "$WORK/qs" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/qsa_score_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/2] every case against the host recomputation"
backends="cpu"
[ "${NURL_GPU:-}" != cpu ] && backends="cpu default"
for be in $backends; do
    if [ "$be" = cpu ]; then out=$(env -u LD_LIBRARY_PATH NURL_GPU=cpu "$WORK/qs" 2>&1); rc=$?; else out=$(env -u LD_LIBRARY_PATH "$WORK/qs" 2>&1); rc=$?; fi
    echo "$out" | sed 's/^/    /'
    if [ $rc -eq 0 ] && grep -q "scores: 34 of 34" <<<"$out"; then
        echo "  PASS $be"; PASS=$((PASS+1))
    else
        echo "  FAIL $be (exit $rc)"; FAIL=$((FAIL+1))
    fi
done
echo "== qsa_score tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
