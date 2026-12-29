#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/fattn_few_test.sh — attention of the few positions a verification
#  of drafts evaluates, together against one at a time, on random rows: heads
#  of 64, 128 and 256, one to six query heads a kv head, f16, q8 and q4 rows.
#
#  Needs a CUDA device; SKIPs without one.
#
#  Run from the package dir:  ./tests/fattn_few_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-fattn.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! env -u LD_LIBRARY_PATH $NURL tests/fattn_few_test.nu "$WORK/fa" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/fattn_few_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi
out=$(env -u LD_LIBRARY_PATH "$WORK/fa" 2>&1); rc=$?
echo "$out" | sed 's/^/    /'
if grep -q '^no CUDA device' <<<"$out"; then echo "  SKIP (no CUDA device)"; exit 0; fi
if [ $rc -eq 0 ] && grep -q '^424 of 424 as one at a time' <<<"$out"; then
    echo "  PASS 424 cases as one position at a time"; echo "== fattn_few tests: PASS=1 FAIL=0"; exit 0
fi
echo "  FAIL cases that differ (exit $rc)"; echo "== fattn_few tests: PASS=0 FAIL=1"; exit 1
