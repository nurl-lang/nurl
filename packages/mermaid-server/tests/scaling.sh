#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/scaling.sh — what a diagram of 4n nodes costs against one of n, in
#  instructions: no clock, and the same on every run. A shape that takes more
#  than 4.4 times as much is superlinear, and whoever sends a diagram decides
#  how large it is.
#
#    tests/scaling.sh [BINARY]
#
#  Needs valgrind.
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
command -v valgrind >/dev/null 2>&1 || { echo "scaling: needs valgrind, skipped"; exit 0; }

WORK="$(mktemp -d -t mermaid-scaling.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
BIN="${1:-}"
if [ -z "$BIN" ]; then
    BIN="$WORK/mermaid-server"
    $NURL src/main.nu "$BIN" >/dev/null 2>"$WORK/err" || { echo "FAIL src/main.nu does not build"; tail -5 "$WORK/err"; exit 1; }
fi
export MERMAID_TEMPLATES="$PWD/.templates"

N=300
LIMIT=440 # ratio × 100
shape() { # KIND n
    awk -v kind="$1" -v n="$2" 'BEGIN {
        print "graph TD"
        for (k = 0; k < n; k++) {
            if (kind == "nodes")  print "a" k "[x]"
            if (kind == "chain" || kind == "cycle" || kind == "skips") print "n" k " --> n" (k + 1)
            if (kind == "star")   print "r --> n" k
            if (kind == "tree")   print "n" int(k / 2) " --> n" (k + 1)
            if (kind == "pairs")  print "a" k " --> b" k
            if (kind == "same")   print "a -->|x" k "| b"
            # (each passes nine layers)
            if (kind == "skips" && k % 10 == 0) print "n" k " --> n" (k + 10)
        }
        if (kind == "cycle") print "n" n " --> n0"
    }'
}
count() { # FILE: nothing where it is not drawn
    valgrind --tool=callgrind --callgrind-out-file=/dev/null "$BIN" render "$1" 2>"$WORK/count" >"$WORK/svg" || return 1
    grep -q '</svg>' "$WORK/svg" || return 1
    sed -n 's/.*Collected : *//p' "$WORK/count"
}
fails=0
shape chain 1 > "$WORK/one"; base=$(count "$WORK/one") || { echo "FAIL a diagram of one link is not drawn"; exit 1; }
for kind in nodes chain cycle star tree pairs same skips; do
    shape "$kind" "$N" > "$WORK/n"; shape "$kind" $((4 * N)) > "$WORK/4n"
    if ! { a=$(count "$WORK/n") && b=$(count "$WORK/4n"); }; then echo "FAIL $kind: not drawn"; fails=$((fails + 1)); continue; fi
    if ! [[ "${base:-} ${a:-} ${b:-}" =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]]; then echo "FAIL $kind: no count"; fails=$((fails + 1)); continue; fi
    if [ "$a" -le "$base" ]; then echo "FAIL $kind: $N of them take no more than one link ($a, $base instructions)"; fails=$((fails + 1)); continue; fi
    r=$(((b - base) * 100 / (a - base)))
    if [ "$r" -le "$LIMIT" ]; then echo "ok   $kind: ×$((r / 100)).$(printf %02d $((r % 100)))"
    else echo "FAIL $kind: ×$((r / 100)).$(printf %02d $((r % 100))) from n=$N to 4n ($a → $b instructions)"; fails=$((fails + 1)); fi
done
[ "$fails" -eq 0 ] || { echo "scaling: $fails shape(s) superlinear"; exit 1; }
echo "scaling: every shape in proportion to its size"
