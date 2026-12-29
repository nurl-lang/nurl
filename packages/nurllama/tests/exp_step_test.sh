#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/exp_step_test.sh — a decode step's q8_0 experts in two launches
#  (kernels.nu: lk_experts_glu, lk_experts_down; tests/exp_step_test.nu):
#  the bits of the four launches they stand in for, on random weights of
#  Qwen4-35B-A3B's shape and others. On the best CUDA device, and on a
#  second one where there is one.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/exp_step_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-expstep.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the test"
if ! env -u LD_LIBRARY_PATH $NURL tests/exp_step_test.nu "$WORK/es" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/exp_step_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/2] the same bits"
for dev in 0 1; do
    out=$(env -u LD_LIBRARY_PATH -u CUDA_DEVICE_ORDER NURL_GPU_DEVICE=$dev "$WORK/es" 2>&1); rc=$?
    echo "$out" | sed 's/^/  /'
    if grep -q 'SKIP' <<<"$out"; then continue; fi
    if [ $rc -eq 0 ] && [ "$(grep -c PASS <<<"$out")" = 6 ]; then echo "  PASS device $dev"; PASS=$((PASS+1)); else echo "  FAIL device $dev (exit $rc)"; FAIL=$((FAIL+1)); fi
done
echo "== exp_step tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
