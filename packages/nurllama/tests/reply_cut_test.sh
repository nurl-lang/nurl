#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/reply_cut_test.sh — what a stream sends of a reply while it grows
#  (src/api.nu: the reasoning apart from the answer, stop sequences and the
#  start of a call held back) is what the text so far says, read from its
#  start: 100,000 replies of random tokens in four dialects. And a token
#  costs the same however long the reply before it: the instructions for 4n
#  tokens against those for n (needs valgrind; skipped without it).
#
#  Needs no model and nothing outside the repository.
#
#  Run from the package dir:  ./tests/reply_cut_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-cut.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in $(sed -n 's/^\([a-z][a-z0-9-]*\) = { path.*/\1/p' nurl.toml); do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/3] build the test"
if ! $NURL tests/reply_cut_test.nu "$WORK/cut" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/reply_cut_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[2/3] read as it grows, and read anew"
got=$("$WORK/cut" check 100000 1) && ok "100,000 replies ($got)" || bad "100,000 replies: $got"

echo "[3/3] the cost of a token"
if command -v valgrind >/dev/null 2>&1; then
    count() { valgrind --tool=callgrind --callgrind-out-file=/dev/null "$WORK/cut" flow "$1" "$2" 2>&1 >/dev/null | sed -n 's/.*Collected : *//p'; }
    for kind in answer reasoning blank call; do
        a=$(count $kind 1000); b=$(count $kind 4000)
        if ! [[ "$a $b" =~ ^[0-9]+\ [0-9]+$ ]]; then bad "$kind: no count"
        elif [ $((b * 100 / a)) -gt 420 ]; then bad "$kind: 1,000 to 4,000 tokens, $a to $b instructions"
        else ok "$kind: 1,000 to 4,000 tokens, $a to $b instructions"; fi
    done
else
    echo "  skipped: needs valgrind"
fi
echo "== reply cut tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
