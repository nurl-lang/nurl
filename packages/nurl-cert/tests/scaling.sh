#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/scaling.sh — what `translate` and `fmodel` cost on one function of n, 2n
#  and 4n parts, by counts that depend on no clock and no machine: the bytes
#  asked of malloc, the strings compared, and the bytes read to measure a string
#  (a malloc, a strcmp and a strlen loaded before the C library's, as in
#  compiler/tests/compile_scaling.sh). The second step is twice the first where the
#  cost is linear, whatever a run costs before the first part; the limit is 2.4. A
#  walk over the function for each variable of it, a walk over a variable's lines for
#  each of them, or the term of all that follows copied into each binding around it,
#  comes to 3 to 4 (AGORA-2073).
#
#    tests/scaling.sh [BINARY]
#
#  Linux with a C compiler; elsewhere it says so and passes.
# ============================================================
set -u
# (the caller's paths, before the script leaves the caller's directory)
case "${1:-/}" in /*) ;; *) set -- "$PWD/$1" ;; esac
case "${NURLC:-/}" in /*) ;; *) NURLC="$PWD/$NURLC" ;; esac
cd "$(dirname "$0")/.." || exit 1
REPO_ROOT="$(cd ../.. && pwd)"
export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}"
NURLC="${NURLC:-$REPO_ROOT/build/nurlc}"
CC="${CC:-${CLANG:-cc}}"
if [ "$(uname -s)" != Linux ] || ! command -v "$CC" >/dev/null 2>&1; then echo "scaling: skipped (needs Linux and a C compiler)"; exit 0; fi
[ -x "$NURLC" ] || { echo "scaling: $NURLC is not there"; exit 1; }

WORK="$(mktemp -d -t nurl-cert-scaling.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
BIN="${1:-}"
if [ -z "$BIN" ]; then
    BIN="$WORK/nurl-cert"
    "$REPO_ROOT/nurl.sh" src/main.nu "$BIN" >"$WORK/err" 2>&1 || { echo "FAIL src/main.nu does not build"; tail -5 "$WORK/err"; exit 1; }
fi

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
// (what cutting a piece out of a string measures: as far as the piece's end)
size_t strnlen(const char *s, size_t n) {
    size_t k = 0;
    while (k < n && s[k]) k++;
    measured += k;
    return k;
}
__attribute__((destructor)) static void done(void) {
    const char *f = getenv("COUNT_TO");
    FILE *o = f ? fopen(f, "w") : NULL;
    if (o) { fprintf(o, "%llu %llu %llu\n", bytes, cmps, measured); fclose(o); }
}
EOF
"$CC" -O1 -fno-builtin -shared -fPIC -o "$WORK/count.so" "$WORK/count.c" -ldl || { echo "scaling: the counting library does not build"; exit 1; }

# rep N TEXT: TEXT for each k below N, every % in it k. (Not by `-v`, which takes a `\` for its own.)
rep() { TEXT="$2" awk -v n="$1" 'BEGIN { for (k = 0; k < n; k++) { t = ENVIRON["TEXT"]; gsub(/%/, k, t); print t } }'; }

# program KIND N: a function of N parts of one kind.
program() {
    local top="" head='@ main → i {' first="" each="" last="" tail="" n="$2"
    case "$1" in
        strings)  each='    : String s% ( string_from `text` )  = a + a ( string_len s% )' ;;
        sinks)    top='@ eat sink String s → i { ^ ( string_len s ) }'; each='    : String s% ( string_from `text` )  = a + a ( eat s% )' ;;
        structs)  top=': P { String s i k }'; each='    : P p% @ P { ( string_from `t` ) % }  = a + a . p% k' ;;
        fields)   top=': P { String s i k }'; first='    : P p @ P { ( string_from `t` ) 1 }'; each='    = a + a . p k' ;;
        vectors)  first='    : ( Vec i ) v ( vec_new [i] )'; each='    ( vec_push [i] v % )  = a + a ( vec_at [i] v % )' ;;
        closures) each='    : ( @ i i ) f% \ i x → i { ^ + x a }  = a ( f% % )' ;;
        temporaries) each='    = a + a ( string_len ( string_from `text` ) )' ;;
        branches) each='    ? > a % { : String s ( string_from `x` ) = a + a ( string_len s ) } {}' ;;
        options)  first='    : ( Vec i ) v ( vec_new [i] )'; each='    ?? ( vec_get [i] v % ) { T x → { = a + a x } F _ → {} }' ;;
        loops)    each='    : ~ i k% 0  ~ < k% 3 { = a + a k% = k% + k% 1 }' ;;
        numbers)  each='    : i x% + a %  = a + a x%' ;;
        calls)    top='@ g i x i y → i { ^ + x * y 2 }'; each='    = a ( g a % )' ;;
        texts)    each='    : s x% `text`  = a + a ( nurl_str_len x% )' ;;
        joins)    each='    : s x% ? > a % `x` `y`  = a + a ( nurl_str_len x% )' ;;
        elements) first='    : ( Vec String ) v ( vec_new [String] )  ( vec_push [String] v ( string_from `a` ) )'; each='    = a + a ( string_len ( vec_at [String] v 0 ) )' ;;
        lent)     top='@ same String x → String { ^ x }'; first='    : String t ( string_from `abc` )'; each='    = a + a ( string_len ( same t ) )' ;;
        either)   head='@ part String t → i {'; tail='@ main → i { : String d ( string_from `abc` ) ^ ( part d ) }'
                  each='    : ~ String b% t  ? > a % { : String o% ( string_from `ab` ) = b% o% } {}  = a + a ( string_len b% )' ;;
        appends)  first='    : String t ( string_new )'; each='    ( string_push_str t `abc` )' ;;
        stores)   top=': P { ( Vec i ) x i y }'; first='    : ~ P p @ P { ( vec_new [i] ) 0 }'; each='    ( vec_push [i] . p x % )  = . p y %' ;;
        captures) each='    : String t% ( string_from `abc` )  : ( @ i i ) f% \ i x → i { ^ + x ( string_len t% ) }  = a ( f% % )' ;;
        # (a quarter as many: nurlc takes no program nested deeper than 1,000 levels)
        nested)   n=$((n / 4)); each='    ? > a % { : String s% ( string_from `x` ) = a + a ( string_len s% )'; last='    } {}' ;;
        owners)   each='    : ( Vec i ) v% ( vec_new [i] )  ( vec_push [i] v% % )  = a + a ( vec_len [i] v% )' ;;
    esac
    printf '$ `stdlib/core/vec.nu`\n$ `stdlib/core/string.nu`\n%s\n%s\n    : ~ i a 0\n%s\n' "$top" "$head" "$first"
    rep "$n" "$each"
    [ -z "$last" ] || rep "$n" "$last"
    printf '    ^ a\n}\n%s\n' "$tail"
}
# count COMMAND KIND N: the three counts and the term's length; nothing where it does not translate.
count() {
    local core=--emit-core
    [ "$1" = fmodel ] && core=--emit-core=values
    program "$2" "$3" > "$WORK/p.nu"
    "$NURLC" "$core" "$WORK/p.nu" > "$WORK/p.core" 2> "$WORK/out" || return 1
    rm -f "$WORK/counts"
    # (each takes well under a second; a walk gone wrong is stopped, not waited for)
    timeout 30 env LD_PRELOAD="$WORK/count.so" COUNT_TO="$WORK/counts" "$BIN" "$1" "$WORK/p.core" > "$WORK/term" 2> "$WORK/out" || return 1
    # (and the term must grow with the function: one that left it out would cost nothing)
    echo "$(cat "$WORK/counts") $(wc -c < "$WORK/term")"
}
fails=0 shapes=0
for cmd in translate fmodel; do
    kinds="strings sinks structs fields vectors closures temporaries branches options loops numbers calls owners texts joins elements lent either appends stores captures nested"
    # (fmodel has no model of text, closures and options.)
    [ "$cmd" = fmodel ] && kinds="structs fields vectors loops numbers calls owners"
    for kind in $kinds; do
        shapes=$((shapes + 1))
        if ! { a=$(count "$cmd" "$kind" 200) && b=$(count "$cmd" "$kind" 400) && c=$(count "$cmd" "$kind" 800); }; then echo "FAIL $cmd, $kind: does not run, or takes more than 30 s"; head -3 "$WORK/out"; fails=$((fails + 1)); continue; fi
        read -r -a a <<< "$a"; read -r -a b <<< "$b"; read -r -a c <<< "$c"
        said="" bad=""
        [ "${b[3]:-0}" -gt $((${a[3]:-0} + 2000)) ] && [ "${c[3]:-0}" -gt $((${b[3]:-0} + 4000)) ] || bad="; the term does not grow: ${a[3]:-none}, ${b[3]:-none}, ${c[3]:-none} bytes"
        for i in 0 1 2; do
            what=("bytes asked for" "strings compared" "bytes measured")
            first=$((${b[i]:-0} - ${a[i]:-0})) second=$((${c[i]:-0} - ${b[i]:-0}))
            # (each part takes some of each, or the counter did not reach the program)
            if [ "$first" -lt 1000 ]; then bad="$bad; ${what[i]}: ${a[i]:-none}, then ${b[i]:-none}"; continue; fi
            ratio=$((second * 100 / first)); said="$said, ${what[i]} x$ratio/100"
            [ "$ratio" -le 240 ] || bad="$bad; ${what[i]}: ${a[i]}, ${b[i]}, ${c[i]}, x$ratio/100"
        done
        if [ -n "$bad" ]; then echo "FAIL $cmd, $kind, 200, 400 and 800 parts$bad"; fails=$((fails + 1))
        else echo "ok   $cmd, $kind: ${said#, }"; fi
    done
done
[ "$fails" = 0 ] || { echo "scaling: $fails failure(s)"; exit 1; }
echo "scaling: $shapes shapes linear"
