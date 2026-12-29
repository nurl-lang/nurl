#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/pbf_test.sh — f16 weights made from bf16, packed without loss
#  (src/pbf.nu, tests/pbf_test.nu): every value of a matrix comes back to
#  the bit through each kernel that reads the format, values it has no
#  code for by way of the list, and products are the f16 weight's. On
#  the best CUDA device, and on a second one where there is one (a card
#  without tensor cores takes other kernels).
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/pbf_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-pbf.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the test"
if ! env -u LD_LIBRARY_PATH "$NURL" tests/pbf_test.nu "$WORK/qs" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/pbf_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/2] every value, every kernel"
for dev in 0 1; do
    out=$(env -u LD_LIBRARY_PATH -u CUDA_DEVICE_ORDER NURL_GPU_DEVICE=$dev "$WORK/qs" 2>&1); rc=$?
    echo "$out" | sed 's/^/  /'
    if grep -q 'SKIP' <<<"$out"; then
        # (a device that is there and does not open is no skip)
        if [ -z "${CUDA_VISIBLE_DEVICES+x}" ] && [ "${NURL_GPU:-}" != cpu ] && command -v nvidia-smi >/dev/null && [ "$(nvidia-smi -L 2>/dev/null | grep -c '^GPU')" -gt $dev ]; then echo "  FAIL device $dev is there and did not open"; FAIL=$((FAIL+1)); fi
        continue
    fi
    if [ $rc -eq 0 ] && [ "$(grep -c PASS <<<"$out")" = 36 ]; then echo "  PASS device $dev"; PASS=$((PASS+1)); else echo "  FAIL device $dev (exit $rc)"; FAIL=$((FAIL+1)); fi
done
echo "== pbf tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
