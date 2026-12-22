#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/qsa_select_test.sh — lk_qsa_select keeps exactly the blocks the
#  counting rule keeps (the topkb largest scores, ties to the lower index)
#  and writes their tokens in ascending order with the tail after them, on
#  random scores from widely spread down to one distinct value, at positions
#  below, at and past the budget, empty and non-empty tails, one position
#  and batches, on the idx row (mask 0) and the f32 cache's sel row (mask 1).
#  The CPU backend runs the serial quickselect, CUDA the block-parallel
#  selection; both must match the rule, so the two paths agree. Prints the
#  time a launch takes at decode and prefill shapes.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/qsa_select_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-qsa.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the selection test"
if ! env -u LD_LIBRARY_PATH $NURL tests/qsa_select_test.nu "$WORK/qsa" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/qsa_select_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/2] every case against the counting rule"
backends="cpu"
[ "${NURL_GPU:-}" != cpu ] && backends="cpu default"
for be in $backends; do
    if [ "$be" = cpu ]; then out=$(env -u LD_LIBRARY_PATH NURL_GPU=cpu "$WORK/qsa" 2>&1); rc=$?; else out=$(env -u LD_LIBRARY_PATH "$WORK/qsa" 2>&1); rc=$?; fi
    echo "$out" | sed 's/^/    /'
    if [ $rc -eq 0 ] && grep -q "of 76 cases as the rule" <<<"$out" && grep -q "selections: 76 of 76" <<<"$out"; then
        echo "  PASS $be"; PASS=$((PASS+1))
    else
        echo "  FAIL $be (exit $rc)"; FAIL=$((FAIL+1))
    fi
done
echo "== qsa_select tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
