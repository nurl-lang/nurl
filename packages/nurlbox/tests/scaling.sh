#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/scaling.sh — what an applet costs on 4n of something against n of it,
#  in instructions: no clock, and the same on every run. Linear is 4 times as
#  much; the limit is 4.6, and 5.2 for what sorts. A list walked for every
#  variable, a text measured again for every number in it or a pattern tried
#  on every prefix takes 16. And what a command costs may not depend on what
#  lies around it: the files in the directory it runs in.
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

WORK="$(mktemp -d -t nurlbox-scaling.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
BIN="${1:-}"
if [ -z "$BIN" ]; then
    BIN="$WORK/nurlbox"
    (cd "$REPO_ROOT" && $NURL "$OLDPWD/src/main.nu" "$BIN") >/dev/null 2>"$WORK/err" || { echo "FAIL src/main.nu does not build"; tail -5 "$WORK/err"; exit 1; }
fi

# rep N FORMAT [SEPARATOR]: FORMAT for each k below N, every %d in it k.
rep() { awk -v n="$1" -v f="$2" -v sep="${3-}" 'BEGIN { for (k = 0; k < n; k++) { t = f; gsub(/%d/, k, t); printf "%s%s", (k ? sep : ""), t } }'; }

# args KIND N: the arguments, one a line of $WORK/args (a NUL after each), and
# the input in $WORK/in.
args() {
    local kind="$1" n="$2"
    : > "$WORK/in"
    case "$kind" in
        cut_prefix)  set -- sh -c "x=$(rep "$n" ab); echo \${#x} \${x#*z} \${x##*b} \${x##*a*b*z}" ;;
        cut_suffix)  set -- sh -c "x=$(rep "$n" ab); echo \${#x} \${x%z*} \${x%%a*} \${x%%z*a*b*}" ;;
        case_stars)  set -- sh -c "case $(rep "$n" a) in *a*a*a*a*b) echo yes;; esac" ;;
        brackets)    set -- sh -c "x=$(rep "$n" '['); case b\$x in \$x) echo yes;; *) echo no;; esac; echo \${x%\$x}" ;;
        variables)   set -- sh -c "$(rep "$n" 'v%d=1' ';'); $(rep "$n" ': $v%d' ';')" ;;
        functions)   set -- sh -c "$(rep "$n" 'f%d() { :; }' ';'); $(rep "$n" 'f%d' ';')" ;;
        arithmetic)  set -- sh -c "echo \$(($(rep "$n" 1 +)))" ;;
        elif)        set -- sh -c "if false; then :; $(rep "$n" 'elif false; then :;' ' ') fi" ;;
        document)    set -- sh -c "cat <<X
$(rep "$n" 'line %d of $HOME' '
')
X" ;;
        redirections) rep "$n" ': %d 2>&1
' > "$WORK/script"; set -- sh "$WORK/script" ;;
        sed_script)  rep "$n" 's/word%d/other%d/
' > "$WORK/script"; echo hello > "$WORK/in"; set -- sed -f "$WORK/script" ;;
        commands)    set -- sh -c "$(rep "$n" true ';')" ;;
        parameters)  set -- sh -c "set -- $(rep "$n" a ' '); for i in \"\$@\"; do :; done; echo \$# \$*" ;;
        fields)      set -- sh -c "x='$(rep "$n" a ' ')'; for i in \$x; do :; done" ;;
        cut_list)    rep "$((8 * n))" a > "$WORK/in"; set -- cut -c "$(awk -v n="$n" 'BEGIN { for (k = n; k > 0; k--) printf "%d%s", 2 * k, (k > 1 ? "," : "") }')" ;;
        grep_only)   rep "$((8 * n))" 'ab ' > "$WORK/in"; set -- grep -o ab ;;
        sort_number) awk -v n="$((4 * n))" 'BEGIN { for (k = 0; k < n; k++) print (k * 7919) % 100003 }' > "$WORK/in"; set -- sort -n ;;
        sort_alike)  awk -v n="$n" -v p="$(rep 400 x)" 'BEGIN { for (k = 0; k < n; k++) print p (k * 7919) % 100003 }' > "$WORK/in"; set -- sort ;;
    esac
    printf '%s\0' "$@" > "$WORK/args"
}
count() { # nothing when the applet fails
    local a=()
    mapfile -d '' -t a < "$WORK/args"
    HOME=/h valgrind --tool=callgrind --callgrind-out-file=/dev/null "$BIN" "${a[@]}" < "$WORK/in" 2>"$WORK/count" >"$WORK/out" || return 1
    # (a child that a command runs in counts for itself)
    sed -n 's/.*Collected : *//p' "$WORK/count" | sort -n | tail -1
}
fails=0
args commands 1; base=$(count) || { echo "FAIL sh does not run"; exit 1; }
for spec in cut_prefix:1000 cut_suffix:1000 case_stars:1000 brackets:1000 variables:300 functions:300 arithmetic:1000 elif:200 \
            document:300 commands:500 parameters:1000 fields:1000 cut_list:1000 grep_only:500 redirections:3000 sed_script:3000 \
            sort_number:500:520 sort_alike:300:520; do
    IFS=: read -r kind n limit <<< "$spec"; limit="${limit:-460}"
    if ! { args "$kind" "$n" && a=$(count) && args "$kind" $((4 * n)) && b=$(count); }; then echo "FAIL $kind: does not run"; head -3 "$WORK/count"; fails=$((fails + 1)); continue; fi
    if ! [[ "${base:-} ${a:-} ${b:-}" =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]]; then echo "FAIL $kind: no count"; fails=$((fails + 1)); continue; fi
    if [ $((a - base)) -lt 20000 ]; then echo "FAIL $kind: $n of them take no more than one command ($a, $base instructions)"; fails=$((fails + 1)); continue; fi
    ratio=$(((b - base) * 100 / (a - base)))
    if [ "$ratio" -gt "$limit" ]; then echo "FAIL $kind: $n to $((4 * n)): $a → $b instructions, x$ratio/100"; fails=$((fails + 1))
    else echo "ok   $kind: $n to $((4 * n)): $a → $b, x$ratio/100"; fi
done
# A command that names no file reads no directory (`[` alone is no pattern).
mkdir "$WORK/none" "$WORK/many"; (cd "$WORK/many" && rep 1000 ': > f%d' ';' > ../make && sh ../make)
printf '%s\0' sh -c 'i=0; while [ $i -lt 100 ]; do i=$((i+1)); x="[$i"; : a[b $x "*"; done' > "$WORK/args"; : > "$WORK/in"
a=$(cd "$WORK/none" && count) || a=0; b=$(cd "$WORK/many" && count) || b=0
if [ "${a:-0}" -gt 100000 ] && [ "$b" -gt 0 ] && [ $((b * 100 / a)) -lt 110 ]; then echo "ok   surroundings: in an empty directory and among 1000 files: $a, $b"
else echo "FAIL surroundings: in an empty directory and among 1000 files: $a, $b instructions"; fails=$((fails + 1)); fi
[ "$fails" = 0 ] || { echo "scaling: $fails failure(s)"; exit 1; }
echo "scaling: 18 shapes linear"
