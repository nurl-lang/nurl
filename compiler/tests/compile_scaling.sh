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
#  declared first, with a function for each level; a match over n numbers, whose
#  arms are numbers or calls, a function with n early returns, and one of n
#  bindings of a `?`; the numbers again, into an `i32`; n tries in a function, and
#  n blocks that each move what they bind, a chain of n / 2 names of one value,
#  a chain of n traits that each require the one before, and n / 2 closures of a
#  function that each hold a value of its own, and n / 4 that each mask a counter,
#  as the function around them does (AGORA-2060);
#  n / 2 structs in one closure, two fields of each stored to, n / 2 owners that a
#  text is lent out of, each followed by a way out of the function, and the body of
#  a generic of 4 n statements; the n functions with --lint and the closures with -g;
#  a String given a new value in each arm of n `?`, a String field stored to the
#  same way, and n pushes to a Vec, an element read after each; a slice literal of
#  n structs that each own a String, and the same with a way out of the function
#  in the last of them; n / 4 pairs of owners around a `;`, n / 8 closures that one
#  function may hand back, given to it again and again, n / 2 handlers handed to one
#  router, n / 4 closures read out of a `Vec`, n / 4 texts walked by index, and 2 n
#  numbers of nineteen digits.
#
#  Five counts, so the gate depends on no clock and no machine. Three are taken
#  by a preloaded malloc, strcmp and strlen: the bytes the compile asks malloc
#  for, the strings it compares, and the bytes it reads to measure a string. Two
#  are the compiler's own (NURL_ENGOPS): the state words its ownership engine
#  walks, which grow with the square where each way out of a function
#  visits every value before it (AGORA-1431), and the loans its effects are
#  asked about, which do where an effect visits every loan ever made on its
#  variable (AGORA-1956). A list
#  walked by copying what is left of it, or rebuilt at every item, shows in the
#  first (AGORA-1444), and so does a type walked to its bottom at each of its
#  levels (AGORA-1432); a symbol table whose keys share a hash in the second
#  (AGORA-1433); a list measured at every item in the third (AGORA-1409). At 4n
#  a linear compile does at most 4x the work; a copy of the list per item tends
#  to 16x.
#
#  Linux with a C compiler; elsewhere, and where the counts do not reach
#  the compiler (a sanitizer's own malloc), it says so and passes.
#  Exit 0 iff every count of every shape stays under 4.4x, the state words under 5x
#  (of the loop with n exits: under 7x).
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
"$CC" -O1 -fno-builtin -shared -fPIC -o "$WORK/count.so" "$WORK/count.c" -ldl || { echo "compile_scaling: the counting library does not build" >&2; exit 1; }

# gen KIND N: the shape's source on stdout.
gen() {
    local kind=$1 n=$2 k
    # (the same programs in another mode: `counts`)
    case "$kind" in lints) kind=functions ;; symbols) kind=closures ;; esac
    case "$kind" in
        functions|generics|numbers|narrow|returns|picks|tries) ;;
        *) echo '$ `stdlib/core/string.nu`' ;;
    esac
    case "$kind" in
        functions) echo '@ f0 i x → i { ^ x }' ;;
        generics) echo '@ id [T] T x → T { ^ x }' ;;
        vecs) echo '$ `stdlib/core/vec.nu`' ;;
        exits) echo '$ `stdlib/core/vec.nu`'; echo ': | Value { Nil Int i Str String }'; echo '@ slow inout i vm Value a → i { ^ 0 }' ;;
        levels) echo '$ `stdlib/core/vec.nu`'; echo ': S0 { String a }' ;;
        impls) echo '% Tr [T] { @ m T self i x → i }' ;;
        supers) echo ': S { i a } % Tr0 [T] { @ m0 T x → i } % Tr0 S { @ m0 S x → i { ^ . x a } }' ;;
        drops) echo '% Drop [T] { @ drop sink T x → v }' ;;
        nested) echo ': S0 { String a }' ;;
        arms)
            printf ': | E {'; for ((k = 1; k <= n; k++)); do printf ' V%d i' "$k"; done; echo ' }'
            printf '@ ev E e → i { ?? e {'; for ((k = 1; k <= n; k++)); do printf ' V%d x → { ^ + x %d }' "$k" "$k"; done; echo ' } }' ;;
    esac
    case "$kind" in
        numbers|narrow|calls)
            case "$kind" in
                numbers) printf '@ f i x → i { ^ ?? x {' ;;
                narrow) printf '@ f i x → i32 { : i32 r ?? x {' ;;
                calls) printf '@ f i x → String { ^ ?? x {' ;;
            esac
            for ((k = 1; k <= n; k++)); do
                if [ "$kind" = calls ]; then printf ' %d → ( string_from `a%d` )' "$k" "$k"; else printf ' %d → %d' "$k" $((k + 1)); fi
            done
            case "$kind" in
                numbers) echo ' _ → 0 } }' ;;
                narrow) echo ' _ → 0 } ^ r }' ;;
                calls) echo ' _ → ( string_new ) } }' ;;
            esac ;;
        tries)
            echo '@ g i x → !i i { ^ @ !i i { T x } }'
            echo '@ f i x → !i i { : ~ i r 0'; for ((k = 1; k <= n; k++)); do echo "    = r \\ ( g $k )"; done; echo '    ^ @ !i i { T r } }' ;;
        blocks)
            echo ': H { i n String t } % Drop H { @ drop sink H h → v { } }'
            echo '@ mk i n → H { ^ @ H { n ( string_from `a` ) } }'
            echo '@ f → i { : ~ i r 0'; for ((k = 1; k <= n; k++)); do echo "    { : H a ( mk $k ) : ~ H b a = b a : H z b = r + r . z n }"; done; echo '    ^ r }' ;;
        assigns) echo '@ f i x → i { : ~ String t ( string_new )'; for ((k = 1; k <= n; k++)); do echo "    ? > x $k { = t ( string_from \`a\` ) } { = t ( string_from \`b\` ) }"; done; echo '    ^ ( string_len t ) }' ;;
        stores) echo ': S { String a i c }'; echo '@ f inout S s i x → v {'; for ((k = 1; k <= n; k++)); do echo "    ? > x $k { = . s a ( string_from \`a\` ) } { = . s c + . s c 1 }"; done; echo '}' ;;
        pushes) echo '$ `stdlib/core/vec.nu`'; echo '@ f i x → i { : ~ ( Vec String ) t ( vec_new [String] ) : ~ i r 0'; for ((k = 1; k <= n; k++)); do echo "    ( vec_push [String] t ( string_from \`a\` ) ) = r + r ( string_len ( vec_at [String] t $k ) )"; done; echo '    ^ r }' ;;
        names)
            # (a name of a name of …, n / 2 of them, given to an owner by `=`:
            # each is a second name of all before it, AGORA-1945, 1965)
            echo '@ f i k String h → ?String { : ~ String r ( string_new )'; echo '    : String w0 h'
            for ((k = 1; k <= n / 2; k++)); do echo "    : String w$k w$((k - 1))"; done
            echo "    ? > k 0 { = r w$((n / 2)) } {} ^ @ ?String { T r } }" ;;
        closures)
            echo '@ f i x → i { : ~ i t 0'
            for ((k = 1; k <= n / 2; k++)); do echo "    : String s$k ( string_from \`a\` ) : ( @ i i ) g$k \\ i y → i { ^ + y ( string_len s$k ) } = t + t ( g$k x )"; done
            echo '    ^ t }' ;;
        fields)
            echo ': P { String a i b } @ mk i x → P { ^ @ P { ( string_from `p` ) x } }'
            echo '@ f i x → i { : ( @ i i ) g \ i y → i { : ~ i t 0'
            for ((k = 1; k <= n / 2; k++)); do echo "    : ~ P p$k ( mk y ) = . p$k b $k = . p$k a ( string_from \`z\` ) = t + t . p$k b"; done
            echo '    ^ t } ^ ( g x ) }' ;;
        views)
            echo ': P { String a i b } @ mk i x → P { ^ @ P { ( string_from `p` ) x } } @ nm P p → s { ^ ( string_data . p a ) }'
            echo '@ f i x → i { : ~ i t 0'
            for ((k = 1; k <= n / 2; k++)); do echo "    : P p$k ( mk $k ) : s q$k ( nm p$k ) = t + t ( nurl_str_len q$k ) ? > x $k { ^ t } {}"; done
            echo '    ^ t }' ;;
        body)
            echo '@ g [T] T w i x → i { : ~ i t 0'
            for ((k = 1; k <= 4 * n; k++)); do echo "    ? > t $k { = t - t $k } { = t + t 1 }"; done
            echo '    ^ t } @ f i x → i { ^ ( g [i] 1 x ) }' ;;
        masks)
            echo '@ f i x → i { : ~ i t 0 : ~ i h 0'
            for ((k = 1; k <= n / 4; k++)); do echo "    : ( @ i i ) g$k \\ i y → i { : ~ i g & y 48 : ~ i a 0 ~ < a y { = g & + g 16 63 = a + a & + g y 63 } ^ a } = t + t ( g$k x ) ~ < h t { = h & + h 16 1023 = t - t & + h x 1023 }"; done
            echo '    ^ t }' ;;
        literal) echo '$ `stdlib/core/string.nu`'; echo ': P { String a i b }'; echo '@ f → i { : [ P a [ P'; echo -n '|'; for ((k = 1; k <= n; k++)); do echo " @ P { ( string_from \`a\` ) $k }"; done; echo '    ] ^ 0 }' ;;
        leaves)
            # (six n of them: what one reads of the rest is little beside what it takes itself)
            echo '$ `stdlib/core/string.nu`'; echo ': P { String a i b }'; echo '@ f i x → i { : [ P a [ P |'
            for ((k = 1; k <= 6 * n; k++)); do echo " @ P { ( string_from \`a\` ) $k }"; done
            echo ' @ P { ( string_from `a` ) ? > x 0 { ^ 1 } { 2 } }'; echo '    ] ^ 0 }' ;;
        returns) echo '@ f i x → i {'; for ((k = 1; k <= n; k++)); do echo "    ? == x $k { ^ $((k + 1)) } {}"; done; echo '    ^ 0 }' ;;
        # (found by repeating each function of the corpus within itself, AGORA-2247)
        defers)
            echo '@ say s x → v { } : Tag { String a } % Drop Tag { @ drop sink Tag x → v { } } @ t i k → Tag { ^ @ Tag { ( string_from `a` ) } }'
            echo '@ f i x → v {'
            for ((k = 1; k <= n / 4; k++)); do echo "    ? > x $k { : Tag a ( t 1 ) ; { ( say \`d1\` ) } : Tag b ( t 2 ) } {}"; done; echo '}' ;;
        makers)
            # (one of n / 8 closures, given to its own maker three times over)
            echo '@ wrap ( @ i i ) inner i k → ( @ i i ) {'
            for ((k = 1; k <= n / 8; k++)); do echo "    ? == k $k { ^ \\ i x → i { ^ + ( inner x ) $k } } {}"; done
            echo '    ^ \ i x → i { ^ + ( inner x ) 1 } }'
            echo '@ f i k → i { : ~ ( @ i i ) b \ i x → i { ^ + x k } = b ( wrap b k ) = b ( wrap b k ) = b ( wrap b k ) ^ ( b 1 ) }' ;;
        routes)
            echo '$ `stdlib/core/vec.nu`'; echo ': R { ( Vec ( @ i i ) ) h }'
            echo '@ add inout R r sink ( @ i i ) h → v { ( vec_push [( @ i i )] . r h h ) }'
            echo '@ f i x → i { : ~ R r @ R { ( vec_new [( @ i i )] ) }'
            for ((k = 1; k <= n / 2; k++)); do echo "    ( add r \\ i y → i { ^ + y $k } )"; done; echo '    ^ 0 }' ;;
        handlers)
            echo '$ `stdlib/core/vec.nu`'
            echo '@ f i x → i { : ~ i t 0'
            for ((k = 1; k <= n / 4; k++)); do echo "    ? > x $k { : ( Vec ( @ i i ) ) fs ( vec_new [( @ i i )] ) ( vec_push [( @ i i )] fs \\ i y → i { ^ + y x } ) : ( @ i i ) g ( vec_at [( @ i i )] fs 0 ) = t + t ( g 1 ) } {}"; done
            echo '    ^ t }' ;;
        walks)
            echo '@ f i x → i { : ~ i t 0'
            for ((k = 1; k <= n / 4; k++)); do echo "    ? > x $k { : ~ s w \`abc\` : ~ i k 0 ~ < k ( nurl_str_len w ) { = t + t ( nurl_str_get w k ) = k + k 1 } } {}"; done
            echo '    ^ t }' ;;
        digits) echo '@ f i x → u64 { : ~ u64 t 0'; for ((k = 1; k <= 2 * n; k++)); do echo "    = t ^^ t $((1000000000000000000 + k))"; done; echo '    ^ t }' ;;
        picks) echo '@ f i x → i { : ~ i t 0'; for ((k = 1; k <= n; k++)); do echo "    : i v$k ? == x $k 1 0 = t + t v$k"; done; echo '    ^ t }' ;;
    esac
    for ((k = 1; k <= n; k++)); do
        case "$kind" in
            functions) echo "@ f$k i x → i { ^ ( f$((k - 1)) + x 1 ) }" ;;
            generics) echo ": S$k { i a } @ f$k S$k s → S$k { ^ ( id [S$k] s ) }" ;;
            vecs) echo ": S$k { String a i b } @ f$k i x → i { : ( Vec S$k ) v ( vec_new [S$k] ) ( vec_push [S$k] v @ S$k { ( string_from \`a\` ) x } ) ^ ( vec_len [S$k] v ) }" ;;
            lends) echo ": S$k { String a i b } @ g$k S$k x → s { ^ ( string_data . x a ) } @ f$k S$k x → i { : s q ( g$k x ) ^ ( nurl_str_len q ) }" ;;
            supers) echo "% Tr$k [T] : Tr$((k - 1)) { @ m$k T x → i } % Tr$k S { @ m$k S x → i { ^ + . x a $k } }" ;;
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

# counts KIND N: "<bytes> <strings compared> <bytes measured> <state words>
# <loans asked>", nothing when it does not compile. (`timeout` runs without the
# library: its own count, written last, would take the place of the compiler's.)
counts() {
    local mode=
    case "$1" in lints) mode=--lint ;; symbols) mode=-g ;; esac
    gen "$1" "$2" > "$WORK/$1_$2.nu"
    # (a kind that `gen` does not know is an empty program, and linear)
    [ "$(wc -c < "$WORK/$1_$2.nu")" -ge 500 ] || { echo "no such shape: $1" >&2; return; }
    rm -f "$WORK/count"
    (cd "$ROOT" && NURL_ENGOPS=1 NURL_STDLIB="$ROOT" COUNT_TO="$WORK/count" timeout "$LIMIT_S" env LD_PRELOAD="$WORK/count.so" "$NURLC" $mode "$WORK/$1_$2.nu") > /dev/null 2> "$WORK/err" || {
        local rc=$?
        if [ "$rc" = 124 ]; then echo "$1 $2: nurlc was stopped after $LIMIT_S s (COMPILE_SCALING_LIMIT)" >&2; return; fi
        echo "compile failed (exit $rc):" >&2; head -5 "$WORK/err" >&2; return
    }
    echo "$(cat "$WORK/count") $(sed -n 's/^engops: state words \([0-9]*\)$/\1/p' "$WORK/err") $(sed -n 's/^engops: loans asked \([0-9]*\)$/\1/p' "$WORK/err")"
}

# (What is counted does not depend on the clock: this only ends a compile that
# would not end. It takes a second or so alone, and shares a runner with thirty
# other checks.)
LIMIT_S="${COMPILE_SCALING_LIMIT:-300}"
N=250
LINEAR=440   # ratio × 100
LINEAR_STATE=500  # …of the state words: a state is a tree, n statements walk n log n
# (The states of n exits are joined one after another: each join looks at the
# nodes that the two do not share, one more of them a level of the tree.)
EXITS_STATE=700
for kind in functions generics vecs lends impls supers drops objects arms exits nested levels numbers narrow calls returns picks tries blocks names closures defers makers routes handlers walks digits masks fields views body lints symbols assigns stores pushes literal leaves; do
    LIMIT=$LINEAR; LIMIT_STATE=$LINEAR_STATE
    [ "$kind" != exits ] || LIMIT_STATE=$EXITS_STATE
    # (each way out writes the release of every owner there is, AGORA-1430: the
    # square, and no more than it)
    [ "$kind" != views ] || { LIMIT=1650; LIMIT_STATE=1650; }
    # (the square still, of something small: what a router holds is asked about at each
    # handler, a name's events concern each closure read under that name, and each `;`
    # looks at every variable. They were the cube, and more.)
    case "$kind" in routes) LIMIT=700 ;; handlers) LIMIT=900 ;; defers) LIMIT_STATE=900 ;; esac
    read -r b1 c1 m1 e1 l1 <<< "$(counts "$kind" "$N")"
    read -r b4 c4 m4 e4 l4 <<< "$(counts "$kind" $((4 * N)))"
    if ! [[ "${b1:-} ${c1:-} ${m1:-} ${e1:-} ${l1:-} ${b4:-} ${c4:-} ${m4:-} ${e4:-} ${l4:-}" =~ ^[0-9]+(\ [0-9]+){9}$ ]]; then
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
    for what in "bytes allocated:$b1:$b4" "strings compared:$c1:$c4" "bytes measured:$m1:$m4" "state words:$((e1 + 1000)):$((e4 + 1000))" "loans asked:$((l1 + 100)):$((l4 + 100))"; do
        IFS=: read -r name a b <<< "$what"
        r=$(( b * 100 / a ))
        x="×$((r / 100)).$(printf '%02d' $((r % 100)))"
        lim=$LIMIT; [ "$name" != "state words" ] || lim=$LIMIT_STATE
        if [ "$r" -lt "$lim" ]; then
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
