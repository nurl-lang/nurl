#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/topk_test.sh — lk_topk picks a row's top-k by (logit desc, id
#  asc), writes -1 when a row runs out of candidates, and flags a row
#  holding a NaN logit with -2 in its first slot, on hand-written rows
#  (plain, ties, running out, NaN first/last, all-NaN, several rows at
#  once). Runs tests/topk_test.nu on the CPU backend and, when there is
#  one, the GPU; both must agree.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/topk_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-topk.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the top-k test"
if ! env -u LD_LIBRARY_PATH $NURL tests/topk_test.nu "$WORK/tk" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/topk_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/2] every case as expected"
backends="cpu"
[ "${NURL_GPU:-}" != cpu ] && backends="cpu default"
for be in $backends; do
    if [ "$be" = cpu ]; then out=$(env -u LD_LIBRARY_PATH NURL_GPU=cpu "$WORK/tk" 2>&1); rc=$?; else out=$(env -u LD_LIBRARY_PATH "$WORK/tk" 2>&1); rc=$?; fi
    echo "$out" | sed 's/^/    /'
    if [ $rc -eq 0 ] && grep -q "of 6 cases as expected" <<<"$out" && grep -q "picks: 6 of 6" <<<"$out"; then
        echo "  PASS $be"; PASS=$((PASS+1))
    else
        echo "  FAIL $be (exit $rc)"; FAIL=$((FAIL+1))
    fi
done
echo "== topk tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
