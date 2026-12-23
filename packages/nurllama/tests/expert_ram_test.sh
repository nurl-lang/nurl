#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/expert_ram_test.sh — the bookkeeping of the expert cache's second
#  level (src/experts.nu, XcRam) over random routings, without a device:
#  an expert taken for present in RAM is the one whose bytes are there, a
#  slot is given up only when its expert has a copy or is copied out first,
#  no place is held twice, and no expert of a running step is evicted.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/expert_ram_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-expert-ram.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! env -u LD_LIBRARY_PATH $NURL tests/expert_ram_test.nu "$WORK/er" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/expert_ram_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi
out=$(env -u LD_LIBRARY_PATH "$WORK/er" 2>&1); rc=$?
echo "$out" | sed 's/^/    /' | tail -12
if [ $rc -eq 0 ] && grep -q "^PASS 180 runs" <<<"$out"; then
    echo "  PASS the tables of 180 runs"; PASS=1
else
    echo "  FAIL the tables (exit $rc)"; FAIL=1
fi
echo "== expert_ram tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
