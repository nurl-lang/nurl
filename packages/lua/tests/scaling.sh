#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/scaling.sh — what a script of 4n parts costs against one of n, in
#  instructions: no clock, and the same on every run. Linear is 4 times as
#  much; the limit is 4.6, and 5.2 for what sorts. Keys that share a bucket, or
#  an expression asked at each of its operations what it is, take 16.
#
#    tests/scaling.sh LUA
#
#  Needs valgrind.
# ============================================================
set -u
LUA="${1:?usage: tests/scaling.sh LUA}"
command -v valgrind >/dev/null 2>&1 || { echo "scaling: needs valgrind, skipped"; exit 0; }
WORK="$(mktemp -d -t lua-scaling.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

chain() { awk -v n="$1" -v t="$2" 'BEGIN { for (k = 0; k < n; k++) printf "%s", t }'; }
script() { # KIND N
    local n="$2" keys
    case "$1" in
        halves)   keys='i + 0.5' ;;
        thirds)   keys='i / 3' ;;
        shifted)  keys='i << 32' ;;
        far)      keys='i << 44' ;;
        negative) keys='-i' ;;
        names)    keys='"k" .. i' ;;
        tables)   echo "local ks, t = {}, {} for i = 1, $n do ks[i] = {} t[ks[i]] = i end for i = 1, $n do assert(t[ks[i]] == i) end"; return ;;
        sum)      echo "local a = 1 local s = a$(chain "$n" ' + a') assert(s == $n + 1)"; return ;;
        sum_ones) echo "local a = 1 local s = a$(chain "$n" ' + 1') assert(s == $n + 1)"; return ;;
        ones)     echo "local s = 1$(chain "$n" ' + 1') assert(s == $n + 1)"; return ;;
        ands)     echo "local a = 1 local s = a$(chain "$n" ' and a') assert(s == 1)"; return ;;
        ors)      echo "local a = false if a$(chain "$n" ' or a') then error() end"; return ;;
        equals)   echo "local a = false local s = a$(chain "$n" ' == false') assert(s ~= nil)"; return ;;
        fields)   echo "local a = {} a.b = a assert(a$(chain "$n" '.b') == a)"; return ;;
        calls)    echo "local f f = function() return f end assert(f$(chain "$n" '()') == f)"; return ;;
        methods)  echo "local a = {} function a:m() return self end assert(a$(chain "$n" ':m()') == a)"; return ;;
        nameless) echo "local a = {} a.b = a assert(not pcall(function() return a$(chain "$n" '.b').x.y end))"; return ;;
        append)   echo "local t = {} for i = 1, $n do table.insert(t, i) end for i = 1, $n do table.remove(t) end"; return ;;
        near_end) echo "local t = {} for i = 1, $n do t[i] = i end for k = $n, 2, -1 do table.remove(t, k - 1) end assert(#t == 1)"; return ;;
        gsub)     echo "local s = ('ab '):rep($n) assert(select(2, s:gsub('%a+', 'x')) == $n)"; return ;;
        sort)     echo "local t = {} for i = 1, $n do t[i] = i * 7919 % 100003 end table.sort(t)"; return ;;
    esac
    echo "local t = {} for i = 1, $n do t[$keys] = i end for i = 1, $n do assert(t[$keys] == i) end"
}
count() { # FILE: nothing when it fails
    valgrind --tool=callgrind --callgrind-out-file=/dev/null "$LUA" "$1" 2> "$WORK/count" > /dev/null || return 1
    sed -n 's/.*Collected : *//p' "$WORK/count"
}
fails=0
echo 'local a = 1' > "$WORK/one"; base=$(count "$WORK/one") || { echo "FAIL a script of one line does not run"; exit 1; }
for spec in halves thirds shifted far negative names tables sum sum_ones ones ands ors equals fields calls methods nameless append near_end gsub sort:520; do
    IFS=: read -r kind limit <<< "$spec"; limit="${limit:-460}"
    script "$kind" 1000 > "$WORK/n"; script "$kind" 4000 > "$WORK/4n"
    if ! { a=$(count "$WORK/n") && b=$(count "$WORK/4n"); }; then echo "FAIL $kind: does not run"; head -3 "$WORK/count"; fails=$((fails + 1)); continue; fi
    if ! [[ "${base:-} ${a:-} ${b:-}" =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]]; then echo "FAIL $kind: no count"; fails=$((fails + 1)); continue; fi
    if [ $((a - base)) -lt 20000 ]; then echo "FAIL $kind: takes no more than a script of one line ($a, $base instructions)"; fails=$((fails + 1)); continue; fi
    ratio=$(((b - base) * 100 / (a - base)))
    if [ "$ratio" -gt "$limit" ]; then echo "FAIL $kind: 1000 to 4000: $a → $b instructions, x$ratio/100"; fails=$((fails + 1))
    else echo "ok   $kind: 1000 to 4000: $a → $b, x$ratio/100"; fi
done
[ "$fails" = 0 ] || { echo "scaling: $fails failure(s)"; exit 1; }
echo "scaling: 21 shapes linear"
