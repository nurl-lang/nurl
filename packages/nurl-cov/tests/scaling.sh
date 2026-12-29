#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/scaling.sh — what the coverage of a program of 4n parts costs to read
#  and report against one of n, in instructions: no clock, and the same on
#  every run. Linear is 4 times as much; the limit is 4.6.
#
#    tests/scaling.sh NURL_COV      (NURL: the build driver, "nurl" by default)
#
#  Needs valgrind.
# ============================================================
set -u
COV="${1:?usage: tests/scaling.sh NURL_COV}"
case "$COV" in /*) ;; */*) COV="$PWD/$COV" ;; esac
NURL="${NURL:-nurl}"
command -v valgrind >/dev/null 2>&1 || { echo "scaling: needs valgrind, skipped"; exit 0; }
WORK="$(mktemp -d -t nurl-cov-scaling.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

program() { # KIND N, into the current directory
    case "$1" in
        # n functions, called once each
        functions) awk -v n="$2" 'BEGIN {
            for (i = 0; i < n; i++) printf "@ f%d i x → i {\n    ? > x %d {\n        ^ + x 1\n    } {}\n    ^ x\n}\n", i, i
            print "@ main → i {\n    : ~ i s 0"; for (i = 0; i < n; i++) printf "    = s + s ( f%d 3 )\n", i; print "    ^ 0\n}" }' > t.nu ;;
        # n instances of one generic function: all their blocks are on its lines
        instances) awk -v n="$2" 'BEGIN {
            print "@ g [T] T x i k → i { : ~ i j 0 ~ < j k { ? > j 2 { = j + j 2 } { = j + j 1 } } ^ j }"
            for (i = 0; i < n; i++) printf ": S%d { i a }\n", i
            print "@ main → i {\n    : ~ i s 0"; for (i = 0; i < n; i++) printf "    = s + s ( g [S%d] @ S%d { 1 } 3 )\n", i, i; print "    ^ 0\n}" }' > t.nu ;;
        # n source files
        files) mkdir -p src; awk -v n="$2" 'BEGIN {
            for (i = 0; i < n; i++) { f = "src/a" i ".nu"; printf "@ f%d i x → i {\n    ^ + x 1\n}\n", i > f; close(f); printf "$ `src/a%d.nu`\n", i }
            print "@ main → i {\n    : ~ i s 0"; for (i = 0; i < n; i++) printf "    = s + s ( f%d 3 )\n", i; print "    ^ 0\n}" }' > t.nu ;;
        # n loops, one after the other on one line
        loops) awk -v n="$2" 'BEGIN { printf "@ main → i { "; for (i = 0; i < n; i++) printf ": ~ i a%d 0 ~ < a%d 3 { = a%d + a%d 1 } ", i, i, i, i; print "^ 0 }" }' > t.nu ;;
    esac
}
count() { # KIND N: nothing when it fails
    mkdir -p "$WORK/$1$2" && cd "$WORK/$1$2" || return 1
    program "$1" "$2"
    { $NURL --coverage --no-dce -O0 t.nu t && ./t; } > build.log 2>&1 || return 1
    valgrind --tool=callgrind --callgrind-out-file=/dev/null "$COV" report . --all --lcov o.info --json o.json --html o.html > out.log 2> count.log || return 1
    sed -n 's/.*Collected : *//p' count.log
}
fails=0
for spec in functions:250 instances:250 files:60 loops:150; do
    IFS=: read -r kind n <<< "$spec"
    a=$(count "$kind" "$n"); b=$(count "$kind" $((4 * n)))
    if ! [[ "$a $b" =~ ^[0-9]+\ [0-9]+$ ]]; then echo "FAIL $kind: no count"; tail -3 "$WORK/$kind"*/*.log 2>/dev/null; fails=$((fails + 1)); continue; fi
    ratio=$((b * 100 / a))
    if [ "$ratio" -gt 460 ]; then echo "FAIL $kind: $n to $((4 * n)): $a → $b instructions, x$ratio/100"; fails=$((fails + 1))
    else echo "ok   $kind: $n to $((4 * n)): $a → $b, x$ratio/100"; fi
done
[ "$fails" = 0 ] || { echo "scaling: $fails failure(s)"; exit 1; }
echo "scaling: 4 shapes linear"
