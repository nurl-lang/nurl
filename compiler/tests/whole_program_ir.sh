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
#
#  A large module comes in parts (--split=), each of which is machine code by
#  itself, joined by a plain link (AGORA-2085). What a part has to itself is
#  `internal`; and no part calls an `alwaysinline` function that it only
#  declares: one that hands over registers of 32 bytes is marked so because its
#  caller, compiled for a CPU that has them, looks for them in other places than
#  it. Such a program answers as the one that was not cut.
#
#  A method of a `%Trait` object is called by name where the program makes
#  objects of four types at most (AGORA-2132): the vtable's address says which.
#
#  `inline` before a generic function is said of each of its instances
#  (AGORA-2131).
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

# ── Objects of a few types ──
(cd "$ROOT" && "$NURLC" compiler/tests/dyn_few_types.nu > "$WORK/d.ll" && "$NURLC" --whole-program compiler/tests/dyn_few_types.nu > "$WORK/dw.ll") 2> "$WORK/w.err" \
    || { echo "whole_program_ir: compiling dyn_few_types.nu failed:"; cat "$WORK/w.err"; exit 1; }
body() { sed -n "/^define .*@__dync\.$1(/,/^}/p" "$WORK/dw.ll"; }
if grep -q '@__dync\.' "$WORK/d.ll"; then bad "a call through the vtable without the option" "$(grep -m1 '@__dync\.' "$WORK/d.ll")"
else note "a call through the vtable without the option" ok; fi
if [ "$(body 'Shape\.area' | grep -c ' icmp eq i8\* %vt, ')" = 3 ] && [ "$(body 'Shape\.area' | grep -c ' call i64 @__dynm\.Shape\.')" = 4 ] \
    && ! body 'Shape\.area' | grep -q ' load '; then note "four types: three questions, four calls by name" ok
else bad "four types: three questions, four calls by name" "$(body 'Shape\.area' | head -4 | tr '\n' ' ')"; fi
if [ "$(body 'Lone\.only' | grep -c ' call i8\* @__dynm\.Lone\.Text\.only(')" = 1 ] && ! body 'Lone\.only' | grep -qE ' icmp | load '; then note "one type: the call and nothing else" ok
else bad "one type: the call and nothing else" "$(body 'Lone\.only' | head -4 | tr '\n' ' ')"; fi
if body 'Many\.which' | grep -q ' load i8\*, i8\*\* %slot' && body 'Many\.which' | grep -q '^define .* alwaysinline {'; then note "five types: through the vtable" ok
else bad "five types: through the vtable" "$(body 'Many\.which' | head -4 | tr '\n' ' ')"; fi

# ── `inline` on a generic ──
(cd "$ROOT" && "$NURLC" compiler/tests/inline_generic.nu) > "$WORK/g.ll" 2> "$WORK/w.err" \
    || { echo "whole_program_ir: compiling inline_generic.nu failed:"; cat "$WORK/w.err"; exit 1; }
for f in pick__i64 pick__String twice__i64__i64 sum_by__i64 sum_by__String vec_at_loc__i64 vec_at_loc__String; do
    grep -qE "^define .*@__nurl_fn\.$f\(.* alwaysinline" "$WORK/g.ll" || bad "each instance of an inline generic is alwaysinline" "$f"
done
if grep -qE '^define .*@__nurl_fn\.plain__[A-Za-z0-9]+\(.* alwaysinline' "$WORK/g.ll"; then bad "and none of one without the word" "plain"
else note "inline on a generic is said of each instance" ok; fi

# ── In parts ──
(cd "$ROOT" && "$NURLC" --whole-program --split=4 --split-out="$WORK/p" bench/additional/lib.nu) > "$WORK/p.ll" 2> "$WORK/w.err" \
    || { echo "whole_program_ir: compiling in parts failed:"; cat "$WORK/w.err"; exit 1; }
parts=$(ls "$WORK"/p.[0-9].ll 2>/dev/null | wc -l)
if [ "$parts" -eq 5 ]; then note "a module of 3 MB in four parts, and its own" ok; else bad "a module of 3 MB in four parts, and its own" "$parts"; fi
# (Not F of a pair F and F.ctl: that hands over pointers.)
cat "$WORK"/p.[0-9].ll | grep '^define ' | grep -oE '@[A-Za-z0-9_.]+\.ctl\(' | sed 's/\.ctl(/(/' | sort -u > "$WORK/pairs"
cat "$WORK"/p.[0-9].ll | grep '^define .*alwaysinline' | grep -oE '@[A-Za-z0-9_.]+\(' | sort -u | comm -23 - "$WORK/pairs" > "$WORK/inline"
: > "$WORK/apart"; own=0
for f in "$WORK"/p.[0-9].ll; do
    grep '^declare ' "$f" | grep -oE '@[A-Za-z0-9_.]+\(' | sort -u | comm -12 - "$WORK/inline" > "$WORK/only"
    grep -v '^declare ' "$f" | grep ' call ' | grep -oE '@[A-Za-z0-9_.]+\(' | sort -u | comm -12 - "$WORK/only" >> "$WORK/apart"
    n=$(grep -c '^define internal ' "$f"); [ "$n" -gt 0 ] && own=$((own + 1))
done
if [ ! -s "$WORK/inline" ]; then bad "a part has what it must inline" "no function is alwaysinline"
elif [ -s "$WORK/apart" ]; then bad "a part has what it must inline" "$(tr '\n' ' ' < "$WORK/apart")"
else note "a part has what it must inline" ok; fi
if [ "$own" -eq "$parts" ]; then note "what a part has to itself is internal" ok; else bad "what a part has to itself is internal" "in $own of $parts"; fi

# A function that one other names is where that one is: a part with the only copy of
# its caller does not just declare it, but for the large ones (AGORA-2207).
cat > "$WORK/lone.py" <<'EOF'
import glob, re, sys
size, namers, declared, where = {}, {}, {}, {}
for f in glob.glob(sys.argv[1] + '.[0-9].ll'):
    fn = None
    for line in open(f, errors='replace'):
        names = re.findall(r'@([A-Za-z0-9_.]+)', line)
        if line.startswith('define '):
            fn = names[0]
            size[fn] = 0
            where.setdefault(fn, set()).add(f)
        elif line.startswith('declare '):
            declared.setdefault(names[0], set()).add(f)
            continue
        for x in names:
            if x != fn: namers.setdefault(x, set()).add(fn or '')
        if fn: size[fn] += len(line)
        if line.startswith('}'): fn = None
out = []
for x, at in declared.items():
    by = namers.get(x, set())
    if 2400 < size.get(x, 0) < 20000 and len(by) == 1 and '' not in by:
        home = where.get(min(by), set())
        if len(home) == 1 and home <= at: out.append(x)
print(' '.join(sorted(out)[:5]))
EOF
if command -v python3 > /dev/null; then
    apart=$(python3 "$WORK/lone.py" "$WORK/p")
    if [ -z "$apart" ]; then note "a part has what only one function in it names" ok; else bad "a part has what only one function in it names" "$apart"; fi
fi

if [ -x "$ROOT/nurl.sh" ] && [ -f "$ROOT/stdlib/runtime.hot.bc" ]; then
    for o in 0 3; do
        (cd "$ROOT" && NURL_CACHE=0 NURL_SPLIT=$o ./nurl.sh examples/find.nu "$WORK/find$o") > "$WORK/b$o" 2>&1 || { bad "a program in parts is built" "$(tail -3 "$WORK/b$o")"; }
        (cd "$ROOT" && "$WORK/find$o" 'fn [a-z]+' stdlib/core) > "$WORK/o$o" 2>&1
    done
    if ! grep -q '×3' "$WORK/b3" || grep -q '×' "$WORK/b0"; then bad "a program in parts answers as one of one part" "not cut as asked"
    elif cmp -s "$WORK/o0" "$WORK/o3" && [ -s "$WORK/o0" ]; then note "a program in parts answers as one of one part" ok
    else bad "a program in parts answers as one of one part" "$(diff "$WORK/o0" "$WORK/o3" | head -2)"; fi
fi

[ "$fails" -eq 0 ] && echo "whole_program_ir: all checks passed" || { echo "whole_program_ir: $fails check(s) failed"; exit 1; }
