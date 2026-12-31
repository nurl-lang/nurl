#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/split_edits_ir.sh — which parts of a program in parts an edit
#  changes (AGORA-2124).
#
#  nurl.sh keeps the object of each part `nurlc --split=` writes under a hash of
#  the part's text, so a part that an edit leaves as it was costs a copy of a
#  file, and any other one its whole compile. A part therefore says what its own
#  code names and nothing else, counts its private names itself, and the
#  program's own file is a part of its own. Here a program over three modules of
#  the library is edited in eight ways, and the parts that differ are counted:
#  none for a function that nobody calls, the program's own for all others. (A
#  function of the library that nothing named before is a line more in its part.)
#
#  Each part that is written has to be whole, too: what it names is in it.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (A relative override names a path from where the script was started.)
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
[ -x "$NURLC" ] || { echo "split_edits_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-44s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

# program <declarations> <statements at the start of main>
program() {
    printf '$ `stdlib/core/vec.nu`\n$ `stdlib/core/string.nu`\n$ `stdlib/ext/json.nu`\n\n%s\n' "$1"
    # (Types whose names begin as the compiler's own values do, `%r24`.)
    printf ': Inner { i a i b }\n: r24_t { Inner x i y }\n\n@ pair r24_t v → i { ^ + . . v x a . v y }\n\n'
    printf '@ count s t → i {\n    : ~ i n 0\n    ?? ( json_parse t ) { T j → { = n ( string_len ( json_stringify j ) ) } F _ → { = n -1 } }\n    ^ n\n}\n\n'
    printf '@ main → i {\n%s\n    : ( Vec i ) v ( vec_new [i] )\n    ( vec_push [i] v ( pair @ r24_t { @ Inner { ( count `{"a": [1, 2.5, "x"]}` ) 2 } 3 } ) )\n' "$2"
    printf '    : ~ i k 0\n    ~ < k ( vec_len [i] v ) { ( nurl_println ( nurl_str_int ( vec_at [i] v k ) ) ) = k + k 1 }\n    ^ 0\n}\n'
}
# parts <name> <declarations> <statements>: that program in parts, $WORK/<name>.<k>.ll
parts() {
    program "$2" "$3" > "$WORK/p.nu"
    (cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --whole-program --split=4 --split-min=1 --split-out="$WORK/$1" "$WORK/p.nu") > "$WORK/$1.ll" 2> "$WORK/err" \
        || { echo "split_edits_ir: \"$1\" does not compile"; head -5 "$WORK/err"; exit 1; }
}
own() { local f; for f in "$WORK/$1".[0-9].ll; do grep -q '^define .*@_nurl_main(' "$f" && basename "$f" | cut -d. -f2; done; }

parts was "" ""
n=$(ls "$WORK"/was.[0-9].ll 2>/dev/null | wc -l)
if [ "$n" -eq 5 ]; then note "four parts, and one of the program's own" ok; else bad "four parts, and one of the program's own" "$n parts"; fi
# (…and the instances of generics that it asked for: `vec_push` of an `i`.)
# (…and copies: `internal`, of the library's small ones, and of larger ones that a
# single function names. AGORA-2207. So a large one that several name is none of them.)
defs=$(awk '/^define /{n = $0; sub(/^[^@]*@/, "", n); sub(/\(.*/, "", n); lines = 0; skip = /linkonce/; line = $0; sub(/^[^@]*@[A-Za-z0-9_.]+/, "", line)}
    !/^define /{line = $0}
    n != "" {lines++; while (match(line, /@[A-Za-z0-9_.]+/)) {x = substr(line, RSTART + 1, RLENGTH - 1); line = substr(line, RSTART + RLENGTH)
        if (x != n && !((x, n) in by)) {by[x, n] = 1; names[x]++}}}
    /^}/ {if (!skip) {order[++k] = n; size[n] = lines}; n = ""}
    END {for (i = 1; i <= k; i++) {f = order[i]; if (f ~ /pair$|count$|main$/ || (size[f] > 120 && names[f] > 1)) print f}}' "$WORK/was.$(own was).ll" | grep -v '__i64$')
if [ "$(echo $defs)" = "__nurl_fn.pair __nurl_fn.count _nurl_main main" ]; then note "…which has its functions, and no library's that several name" ok; else bad "…which has its functions, and no library's that several name" "$(echo $defs)"; fi
if grep -q '^define [^@]*@__nurl_fn.vec_push__i64(' "$WORK/was.$(own was).ll"; then note "…and the instance its loop calls" ok; else bad "…and the instance its loop calls" "vec_push__i64 is not there"; fi

# What a part names, it defines or declares; and it has no line for what it does not name.
for f in "$WORK"/was.[0-9].ll; do
    # (a text's bytes are no names)
    sed 's/ c"[^"]*"//' "$f" > "$WORK/text"
    grep -E '^(define|declare) ' "$WORK/text" | grep -oE '@[A-Za-z0-9_.$]+' | sort -u > "$WORK/there"
    grep -oE '^@[A-Za-z0-9_.$]+' "$WORK/text" >> "$WORK/there"
    sort -u "$WORK/there" -o "$WORK/there"
    grep -oE '@[A-Za-z0-9_.$]+' "$WORK/text" | sort -u | comm -23 - "$WORK/there" >> "$WORK/missing"
    grep -oE '^%[A-Za-z0-9_.$]+ = type' "$WORK/text" | cut -d' ' -f1 | sort -u > "$WORK/types"
    # (Of the names with a `%` those that another part calls a type.)
    cat "$WORK"/was.[0-9].ll | grep -oE '^%[A-Za-z0-9_.$]+ = type' | cut -d' ' -f1 | sort -u > "$WORK/alltypes"
    grep -oE '%[A-Za-z0-9_.$]+' "$WORK/text" | sort -u | comm -12 - "$WORK/alltypes" | comm -23 - "$WORK/types" >> "$WORK/missing"
    grep -vE '^(declare|@[^ ]* = (private|external)) ' "$WORK/text" | sed -E 's/^@[^ ]+ //; s/^define [^@]*@[^(]*//' | grep -oE '@[A-Za-z0-9_.$]+' | sort -u > "$WORK/used"
    grep -E '^(declare |@[^ ]* = (private|external) )' "$WORK/text" > "$WORK/said"
    grep -oE '^@[^ ]+|^declare [^@]*@[A-Za-z0-9_.$]+' "$WORK/said" | grep -oE '@.*' | sort -u | comm -23 - "$WORK/used" > "$WORK/idle0"
    # (One that only another one's text names.)
    while IFS= read -r nm; do [ "$(grep -cF -- "$nm" "$WORK/text")" -gt 1 ] || echo "$nm" >> "$WORK/idle"; done < "$WORK/idle0"
done
if [ ! -s "$WORK/missing" ]; then note "a part has what it names" ok; else bad "a part has what it names" "$(head -3 "$WORK/missing" | tr '\n' ' ')"; fi
if [ ! -s "$WORK/idle" ]; then note "and nothing else" ok; else bad "and nothing else" "$(head -3 "$WORK/idle" | tr '\n' ' ')"; fi

# edit <label> <parts that may differ beside the own one; none: no part may> <declarations> <statements>
edit() {
    local label="$1" more="$2" k d="" o
    rm -f "$WORK"/now.*.ll
    parts now "$3" "$4"
    o=$(own now)
    for k in 0 1 2 3 4; do cmp -s "$WORK/was.$k.ll" "$WORK/now.$k.ll" || d="$d $k"; done
    if [ "$more" = none ]; then
        if [ -z "$d" ]; then note "$label" "ok (none)"; else bad "$label" "parts$d differ"; fi
        return
    fi
    local other=0
    for k in $d; do [ "$k" = "$o" ] || other=$((other + 1)); done
    case " $d " in *" $o "*) ;; *) bad "$label" "the program's own part is as it was"; return ;; esac
    if [ "$other" -le "$more" ]; then note "$label" "ok (part$d)"; else bad "$label" "parts$d differ, the program's own is $o"; fi
}
edit "a function nobody calls" none '@ idle i a → i { ^ + a 1 }' ''
edit "a constant" 0 '' '    ? > ( nurl_argc ) 77 { ^ 3 } {}'
edit "a text" 0 '' '    ? > ( nurl_argc ) 77 { ( nurl_print `a new text` ) } {}'
edit "a function that is called" 0 '@ more i a → i { ( nurl_print `in it` ) ^ * a 3 }' '    ? > ( nurl_argc ) 77 { ^ ( more 4 ) } {}'
edit "a closure" 0 '' '    ? > ( nurl_argc ) 77 { : ( @ i i ) f \ i a → i { ^ + a 9 } ^ ( f 3 ) } {}'
edit "a global" 0 ': ~ i seen 5' '    ? > ( nurl_argc ) 77 { = seen + seen 1 ^ seen } {}'
edit "a struct" 0 ': Pair { s a String b }' '    ? > ( nurl_argc ) 77 { : Pair p @ Pair { `a` ( string_new ) } ^ ( string_len . p b ) } {}'
edit "an instance of a generic" 0 '' '    ? > ( nurl_argc ) 77 { : ( Vec i32 ) w ( vec_new [i32] ) ( vec_push [i32] w # i32 1 ) } {}'

[ "$fails" -eq 0 ] && echo "split_edits_ir: all checks passed" || { echo "split_edits_ir: $fails check(s) failed"; exit 1; }
