#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/ple_test.sh — the rows of qwen4exp's PLE table (src/ple.nu)
#  over a small table, without a device: the hash picks the rows the
#  reference's form of it picks, and a reader thread brings those rows, in
#  order, from anywhere in a sequence, with chunks passed over and with the
#  reader dropped at any point of its work.
#
#  Needs nothing outside the repository.
#
#  Run from the package dir:  ./tests/ple_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-ple.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! env -u LD_LIBRARY_PATH $NURL tests/ple_test.nu "$WORK/er" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/ple_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi
out=$(env -u LD_LIBRARY_PATH "$WORK/er" "$WORK/t.gguf" 2>&1); rc=$?
echo "$out" | sed 's/^/    /' | tail -12
if [ $rc -eq 0 ] && grep -q "^PASS 200 readers" <<<"$out"; then
    echo "  PASS the rows of 200 readers"; PASS=1
else
    echo "  FAIL the rows (exit $rc)"; FAIL=1
fi
echo "== ple tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
