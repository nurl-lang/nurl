#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/whole_program_ir.sh — what `nurlc --whole-program` says of
#  a module's functions (AGORA-2032).
#
#  The module is compiled by itself, once. Its functions are `internal` but for
#  `main` and what is exported; one that is large, has a loop and is called in
#  none is not taken into its caller, which LLVM would do to any that is called
#  in one place, and then optimise the caller again with all of it; nor is what
#  makes room in a Vec. Without the option none of this is in the module.
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# A relative override names a path from where the script was started: resolve
# it before the compile runs from the repository root.
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac

[ -x "$NURLC" ] || { echo "whole_program_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-52s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

{
    printf '$ `stdlib/core/vec.nu`\n\n'
    printf '@ small i x → i { ^ + * x 3 1 }\n\n'
    for f in large looped straight; do
        printf '@ %s i x → i {\n    : ~ i y x\n    : ~ i k 0\n' "$f"
        [ "$f" = straight ] || printf '    ~ < k 9 {\n'
        for k in $(seq 1 120); do printf '    = y ^^ * y %d >> y %d\n' "$((2 * k + 3))" "$((k % 31 + 1))"; done
        printf '    = k + k 1\n'
        [ "$f" = straight ] || printf '    }\n'
        printf '    ^ y\n}\n\n'
    done
    # (Its return type has a `(` of its own.)
    printf '@ closing i x → ( @ i i ) {\n    : ~ i y x\n    : ~ i k 0\n    ~ < k 9 {\n'
    for k in $(seq 1 120); do printf '    = y ^^ * y %d >> y %d\n' "$((2 * k + 3))" "$((k % 31 + 1))"; done
    printf '    = k + k 1\n    }\n    : i got y\n    ^ \\ i z → i { ^ + z got }\n}\n\n'
    printf '@ main → i {\n    : ( Vec i ) v ( vec_new [i] )\n'
    for k in $(seq 1 120); do printf '    ( vec_push [i] v ( small %d ) )\n' "$k"; done
    printf '    : ~ i z ( large ( vec_at [i] v 7 ) )\n'
    printf '    ~ < z 100 {\n        : ( @ i i ) g ( closing z )\n        = z + + z & 3 ( looped z ) & 3 ( g 1 )\n        = z + z 1\n    }\n'
    printf '    ^ & ( straight z ) 1\n}\n'
} > "$WORK/w.nu"

for o in "" --whole-program; do
    (cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" $o "$WORK/w.nu") > "$WORK/w$o.ll" 2> "$WORK/w.err" \
        || { echo "whole_program_ir: compiling failed:"; cat "$WORK/w.err"; exit 1; }
done

# head <function> — its header in the whole program.
head_of() { grep -E "^define .*@$1\\(" "$WORK/w--whole-program.ll"; }

n=$(grep '^define ' "$WORK/w--whole-program.ll" | grep -v '^define internal ' | grep -vc '@main(')
if [ -z "$(head_of main)" ] || head_of main | grep -q internal; then bad "every function is internal but main" "main: $(head_of main)"
elif [ "$n" -eq 0 ]; then note "every function is internal but main" ok
else bad "every function is internal but main" "$n are not"; fi

# says <label> <function> <attribute>, and lacks.
says() { case "$(head_of "$2")" in "") bad "$1" "no $2";; *" $3 {"*) note "$1" ok;; *) bad "$1" "$(head_of "$2")";; esac; }
lacks() { case "$(head_of "$2")" in "") bad "$1" "no $2";; *" $3 {"*) bad "$1" "$(head_of "$2")";; *) note "$1" ok;; esac; }
says "a large function with a loop stays by itself" __nurl_fn.large noinline
lacks "one that a loop calls may be inlined" __nurl_fn.looped noinline
lacks "nor one that returns a closure" __nurl_fn.closing noinline
lacks "one without a loop may be inlined" __nurl_fn.straight noinline
lacks "a small one may be inlined" __nurl_fn.small noinline
lacks "the program's main goes into main" _nurl_main noinline
says "what makes room in a Vec is cold" '__nurl_fn\.__vec_grow(_to)?__[a-z0-9_]*' cold

if ! grep -q '^define .*@main(' "$WORK/w.ll" || ! grep -q '^define .*@__nurl_fn.large(' "$WORK/w.ll"; then bad "nothing of it without the option" "no main, or no large"
elif grep -qE '^define .*(noinline| cold) \{' "$WORK/w.ll"; then bad "nothing of it without the option" "$(grep -m1 -E '^define .*(noinline| cold) \{' "$WORK/w.ll")"
else note "nothing of it without the option" ok; fi

[ "$fails" -eq 0 ] && echo "whole_program_ir: all checks passed" || { echo "whole_program_ir: $fails check(s) failed"; exit 1; }
