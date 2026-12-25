#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/compile_scaling.sh — what a compile does grows linearly
#  with the program, not with its square.
#
#  Generated programs, each at n and 4n: n functions, n instances of a
#  generic, n element types of a Vec, n structs lent out of, n impls of one
#  trait, n destructors, n traits called through an object, a match over an
#  enum of n variants, a loop over such a match whose arms leave by `break`
#  and `continue`, structs nested n deep, and the same through a Vec, all
#  declared first, with a function for each level.
#
#  Three counts, taken by a preloaded malloc, strcmp and strlen, so the gate
#  depends on no clock and no machine: the bytes the compile asks malloc for,
#  the strings it compares, and the bytes it reads to measure a string. A list
#  walked by copying what is left of it, or rebuilt at every item, shows in the
#  first (AGORA-1444), and so does a type walked to its bottom at each of its
#  levels (AGORA-1432); a symbol table whose keys share a hash in the second
#  (AGORA-1433); a list measured at every item in the third (AGORA-1409). At 4n
#  a linear compile does at most 4x the work; a copy of the list per item tends
#  to 16x.
#
#  Linux with a C compiler; elsewhere, and where the counts do not reach
#  the compiler (a sanitizer's own malloc), it says so and passes.
#  Exit 0 iff every count of every shape stays under 4.4x (the loop with n
#  exits: under 10x).
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (the compiles run from the root: a relative override is the caller's path)
case "$NURLC" in /*) ;; *) NURLC="$PWD/$NURLC" ;; esac
CC="${CC:-${CLANG:-cc}}"

[ -x "$NURLC" ] || { echo "compile_scaling: $NURLC not found — run ./build.sh" >&2; exit 2; }
if [ "$(uname -s)" != Linux ] || ! command -v "$CC" > /dev/null; then
    echo "compile_scaling: skipped (needs Linux and a C compiler)"; exit 0
fi

WORK="$(mktemp -d)" && [ -n "$WORK" ] || { echo "compile_scaling: no temporary directory" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-58s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

cat > "$WORK/count.c" <<'EOF'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned long long bytes, cmps, measured;
static void *(*real_malloc)(size_t);
static void *(*real_realloc)(void *, size_t);
static void find(void) {
    real_malloc = (void *(*)(size_t))dlsym(RTLD_NEXT, "malloc");
    real_realloc = (void *(*)(void *, size_t))dlsym(RTLD_NEXT, "realloc");
}
void *malloc(size_t n) { if (!real_malloc) find(); bytes += n; return real_malloc(n); }
void *realloc(void *p, size_t n) { if (!real_realloc) find(); bytes += n; return real_realloc(p, n); }
int strcmp(const char *a, const char *b) {
    cmps++;
    while (*a && *a == *b) { a++; b++; }
    return (unsigned char)*a - (unsigned char)*b;
}
size_t strlen(const char *s) {
    const char *e = s;
    while (*e) e++;
    measured += (size_t)(e - s) + 1;
    return (size_t)(e - s);
}
__attribute__((destructor)) static void done(void) {
    const char *f = getenv("COUNT_TO");
    FILE *o = f ? fopen(f, "w") : NULL;
    if (o) { fprintf(o, "%llu %llu %llu\n", bytes, cmps, measured); fclose(o); }
}
EOF
"$CC" -O1 -fno-builtin -shared -fPIC -o "$WORK/count.so" "$WORK/count.c" -ldl || { echo "compile_scaling: the counting library does not build" >&2; exit 1; }

# gen KIND N: the shape's source on stdout.
gen() {
    local kind=$1 n=$2 k
    case "$kind" in
        functions|generics) ;;
        *) echo '$ `stdlib/core/string.nu`' ;;
    esac
    case "$kind" in
        functions) echo '@ f0 i x → i { ^ x }' ;;
        generics) echo '@ id [T] T x → T { ^ x }' ;;
        vecs) echo '$ `stdlib/core/vec.nu`' ;;
        exits) echo '$ `stdlib/core/vec.nu`'; echo ': | Value { Nil Int i Str String }'; echo '@ slow inout i vm Value a → i { ^ 0 }' ;;
        levels) echo '$ `stdlib/core/vec.nu`'; echo ': S0 { String a }' ;;
        impls) echo '% Tr [T] { @ m T self i x → i }' ;;
        drops) echo '% Drop [T] { @ drop sink T x → v }' ;;
        nested) echo ': S0 { String a }' ;;
        arms)
            printf ': | E {'; for ((k = 1; k <= n; k++)); do printf ' V%d i' "$k"; done; echo ' }'
            printf '@ ev E e → i { ?? e {'; for ((k = 1; k <= n; k++)); do printf ' V%d x → { ^ + x %d }' "$k" "$k"; done; echo ' } }' ;;
    esac
    for ((k = 1; k <= n; k++)); do
        case "$kind" in
            functions) echo "@ f$k i x → i { ^ ( f$((k - 1)) + x 1 ) }" ;;
            generics) echo ": S$k { i a } @ f$k S$k s → S$k { ^ ( id [S$k] s ) }" ;;
            vecs) echo ": S$k { String a i b } @ f$k i x → i { : ( Vec S$k ) v ( vec_new [S$k] ) ( vec_push [S$k] v @ S$k { ( string_from \`a\` ) x } ) ^ ( vec_len [S$k] v ) }" ;;
            lends) echo ": S$k { String a i b } @ g$k S$k x → s { ^ ( string_data . x a ) } @ f$k S$k x → i { : s q ( g$k x ) ^ ( nurl_str_len q ) }" ;;
            impls) echo ": S$k { String a i b } % Tr S$k { @ m S$k d i x → i { ^ + . d b x } }" ;;
            drops) echo ": S$k { i a } % Drop S$k { @ drop sink S$k x → v { } }" ;;
            nested) echo ": S$k { S$((k - 1)) a i b }" ;;
            levels) echo ": S$k { ( Vec S$((k - 1)) ) a i b }" ;;
            objects) echo "% Tr$k [T] { @ m$k T self i x → i } : D$k { String a i b } % Tr$k D$k { @ m$k D$k d i x → i { ^ + . d b x } } @ f$k %Tr$k o → i { ^ ( m$k o 1 ) }" ;;
        esac
    done
    # (an interpreter's loop: every exit carries on what it knows of where
    # each loan ended, AGORA-1781)
    if [ "$kind" = exits ]; then
        printf ': | Op {'; for ((k = 1; k <= n; k++)); do printf ' O%d' "$k"; done; echo ' }'
        echo '@ run inout i vm ( Vec Value ) st Op op → i { ~ T { ?? op {'
        for ((k = 1; k <= n; k++)); do
            echo "O$k → { ?? ( vec_at [Value] st 0 ) { Int x → { ( vec_put [Value] st 1 @ Value { Int + x $k } ) continue } _ → {} } : Value y ( mem_dup ( vec_at [Value] st 1 ) ) ? != 0 ( slow vm y ) { break } {} }"
        done
        echo '} } ^ 0 }'
    fi
    # (the functions after the types: a declaration between them makes the
    # compiler forget what it answered about types, AGORA-1539)
    [ "$kind" != levels ] || for ((k = 1; k <= n; k++)); do echo "@ f$k S$k v → i { ^ . v b }"; done
    [ "$kind" != nested ] || echo "@ use S$n v → i { ^ . v b } @ mk → S0 { ^ @ S0 { ( string_from \`a\` ) } }"
    echo '@ main → i { ^ 0 }'
}

# counts KIND N: "<bytes> <strings compared> <bytes measured>", nothing when it
# does not compile.
counts() {
    gen "$1" "$2" > "$WORK/$1_$2.nu"
    rm -f "$WORK/count"
    (cd "$ROOT" && NURL_STDLIB="$ROOT" COUNT_TO="$WORK/count" LD_PRELOAD="$WORK/count.so" "$NURLC" "$WORK/$1_$2.nu") > /dev/null 2> "$WORK/err" || {
        echo "compile failed:" >&2; head -5 "$WORK/err" >&2; return
    }
    cat "$WORK/count"
}

N=250
LINEAR=440   # ratio × 100
# (Of n exits, each carries the state of the path that leaves, which knows of
# up to n loans: n^2, a small constant. 4n: up to 16x.)
SQUARE=1000
for kind in functions generics vecs lends impls drops objects arms exits nested levels; do
    LIMIT=$LINEAR; [ "$kind" != exits ] || LIMIT=$SQUARE
    read -r b1 c1 m1 <<< "$(counts "$kind" "$N")"
    read -r b4 c4 m4 <<< "$(counts "$kind" $((4 * N)))"
    if ! [[ "${b1:-} ${c1:-} ${m1:-} ${b4:-} ${c4:-} ${m4:-}" =~ ^[0-9]+(\ [0-9]+){5}$ ]]; then
        bad "$kind: n=$N and 4n" "no count"
        continue
    fi
    # (a compile asks for megabytes; less is a malloc this one does not reach.
    # What failed before is still a failure.)
    if [ "$b1" -lt 100000 ] || [ "$c1" -lt 1000 ] || [ "$m1" -lt 1000 ]; then
        echo "compile_scaling: the counting malloc does not reach $NURLC"
        [ "$fails" -eq 0 ] || break
        echo "compile_scaling: skipped"; exit 0
    fi
    for what in "bytes allocated:$b1:$b4" "strings compared:$c1:$c4" "bytes measured:$m1:$m4"; do
        IFS=: read -r name a b <<< "$what"
        r=$(( b * 100 / a ))
        x="×$((r / 100)).$(printf '%02d' $((r % 100)))"
        if [ "$r" -lt "$LIMIT" ]; then
            note "$kind: $name at 4n / at n" "ok ($a → $b, $x)"
        else
            bad "$kind: $name at 4n / at n" "$x ($a → $b): superlinear"
        fi
    done
done

if [ "$fails" -ne 0 ]; then
    echo "compile_scaling: $fails check(s) failed"
    exit 1
fi
echo "compile_scaling: every shape within its limit"
