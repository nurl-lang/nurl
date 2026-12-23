#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/chunk_kernels_test.sh — a prefill chunk's sort of its picks by
#  expert (lk_moe_sort) against the host's, and the f32 matvec and the
#  Gated DeltaProduct of a batch against its positions one at a time, to the
#  bit; a LayerNorm against a plain sum from first to last. Runs
#  tests/chunk_kernels_test.nu on the CPU backend and, when there is one,
#  the GPU.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/chunk_kernels_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-chunk.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the test"
if ! env -u LD_LIBRARY_PATH $NURL tests/chunk_kernels_test.nu "$WORK/ck" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/chunk_kernels_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/2] every case as expected"
backends="cpu"
[ "${NURL_GPU:-}" != cpu ] && backends="cpu default"
for be in $backends; do
    if [ "$be" = cpu ]; then out=$(env -u LD_LIBRARY_PATH NURL_GPU=cpu "$WORK/ck" 2>&1); rc=$?; else out=$(env -u LD_LIBRARY_PATH "$WORK/ck" 2>&1); rc=$?; fi
    echo "$out" | sed 's/^/    /'
    if [ $rc -eq 0 ] && [ "$(grep -c '  PASS ' <<<"$out")" = 20 ]; then
        echo "  PASS $be"; PASS=$((PASS+1))
    else
        echo "  FAIL $be (exit $rc)"; FAIL=$((FAIL+1))
    fi
done
echo "== chunk_kernels tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
