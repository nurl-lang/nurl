#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/core_ir.sh — `nurlc --emit-core` lowers every construct
#  to the core IR (docs/dev/CORE_IR.md, AGORA-858).
#
#  core_ir_shapes.nu has one function per construct. Each is checked for
#  the statements it must become: a producer bound to a temporary before
#  its consumer, a join's arms assigning one temporary, places with their
#  paths, arguments in parameter order. Then the two properties the IR is
#  only useful with:
#
#    * nothing is left `opaque` — in the shapes, and in the compiler's own
#      source, the largest program there is;
#    * the flag changes nothing else — the LLVM IR of the shapes is the
#      same bytes with the builder's hooks idle, and `--emit-core` prints
#      no LLVM IR.
#
#  POSITIVE markers are counted (a gate that only looks for the absence
#  of `opaque` passes when nothing was printed at all).
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
SRC="compiler/tests/core_ir_shapes.nu"

[ -x "$NURLC" ] || { echo "core_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-58s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --emit-core "$SRC") > "$WORK/a.core" 2> "$WORK/a.err" \
    || { echo "core_ir: --emit-core of $SRC failed:"; cat "$WORK/a.err"; exit 1; }

# body <function> — the statements of one function of the IR.
body() {
    awk -F'\t' -v f="$1" '$1 == "fn" { p = ($2 == f) } p && $1 != "fn" && $1 != "v" { print } $1 == "endfn" { p = 0 }' "$WORK/a.core"
}
# want <function> <label> <regex> — a statement of the function matches.
want() {
    local n
    n=$(body "$1" | grep -cE "$3")
    if [ "$n" -gt 0 ]; then note "$1: $2" "ok ($n)"; else bad "$1: $2" "no statement matches /$3/"; fi
}
# seq <function> <label> <regex>… — the statements match in this order.
seq_() {
    local fn="$1" label="$2" at=0 line re
    shift 2
    for re in "$@"; do
        line=$(body "$fn" | awk -v at="$at" -v re="$re" 'NR > at && $0 ~ re { print NR; exit }')
        if [ -z "$line" ]; then bad "$fn: $label" "no /$re/ after statement $at"; return; fi
        at=$line
    done
    note "$fn: $label" "ok"
}

# A call's result is a temporary before the binding takes it, and the
# temporary is released where the statement ends.
seq_ shape_store "a call is bound, then used" '^let [0-9]+ call vec_new__String 0$' '^let [0-9]+ use v[0-9]+$' '^drop [0-9]+$'
# A literal is a temporary; a field store and a field argument are places.
want shape_store "a literal is a temporary" '^let [0-9]+ agg - 2 v[0-9]+ c	%P$'
want shape_store "a field store names its place" '^assign v[0-9]+/n use c$'
want shape_store "a field argument is a place" '^eval call vec_push__String 2 v[0-9]+/items v[0-9]+$'
# A join: one temporary, assigned in each arm's scope.
seq_ shape_join "the arms assign the join's temporary" '^let [0-9]+ none$' '^if v0$' '^scope$' '^assign v[0-9]+ use v1$' '^end$' '^else$' '^assign v[0-9]+ use v2$' '^end$' '^end$' '^ret v[0-9]+$'
# A match: its payloads are bound in their arms.
seq_ shape_match "payloads are bound in their arms" '^match v0$' '^arm Circle$' '^let [0-9]+ payload v0 Circle 0$' '^arm Rect$' '^let [0-9]+ payload v0 Rect 0$' '^let [0-9]+ payload v0 Rect 1$' '^arm Named$' '^end$'
# Loops.
seq_ shape_loops "a foreach binds its element" '^foreach [0-9]+ v0$' '^scope$' '^eval call string_len 1 v[0-9]+$' '^end$' '^end$'
seq_ shape_loops "a loop's condition, then its body" '^loop$' '^loopcond c$' '^scope$' '^break$' '^end$' '^end$'
# A condition that is a true literal: the loop ends only at a `break` or a `^`.
seq_ shape_loop_always "a literal-true condition says so" '^loop$' '^loopcond T$' '^scope$' '^break$' '^end$' '^end$'
seq_ shape_if_literal "an if on a literal says which (AGORA-1196)" '^if T$' '^scope$' '^end$' '^else$' '^if F$'
# A temporary an arm's value views is the statement's: no drop in the arm,
# and its drop after the call the join goes to.
seq_ shape_arm_temp "an arm's viewed temporary outlives the join" '^let [0-9]+ none$' '^else$' '^let [0-9]+ call shape_text 1 v0$' '^let [0-9]+ call string_data 1 v[0-9]+$' '^assign v[0-9]+ use v[0-9]+$' '^end$' '^end$' '^eval call nurl_str_len 1 v[0-9]+$' '^drop [0-9]+$' '^drop [0-9]+$' '^drop [0-9]+$'
# A value block: its tail is assigned to a temporary of the statement around it.
seq_ shape_block "a value block's tail lands in a temporary" '^let [0-9]+ none$' '^let [0-9]+ call string_from 1 c$' '^let [0-9]+ call string_clone 1 v[0-9]+$' '^assign v[0-9]+ use v[0-9]+$' '^let [0-9]+ use v[0-9]+$'
# The operand of `|` that may not run is in the else of the first.
seq_ shape_short "a short-circuit operand is conditional" '^if c$' '^else$' '^scope$' '^eval call string_len 1 v0$' '^end$' '^end$'
# A try: the error arm returns, the other arm's payload is the value.
seq_ shape_try "a try matches its call's result" '^let [0-9]+ call parse 1 v0$' '^match v[0-9]+$' '^arm T$' '^let [0-9]+ payload v[0-9]+ T 0$' '^arm F$' '^ret v[0-9]+$' '^end$'
# A closure: its captures are read where it is made, its body is a function.
want shape_closure "a closure literal names its captures" '^let [0-9]+ closure __closure_[0-9]+ 2 v[0-9]+ v[0-9]+$'
want shape_closure "a call through a closure value" '^eval callind 2 v[0-9]+ c$'
seq_ shape_closure "a defer is a block of its own" '^defer$' '^scope$' '^eval call nurl_println_int 1 v[0-9]+$' '^end$' '^end$'
want apply "a closure parameter is called through" '^eval callind 2 v0 v1$'
# Named and defaulted arguments arrive in parameter order.
want shape_named "defaults fill a call's arguments" '^eval call defaults 3 c c c$'
seq_ shape_fall "a body's tail join is what it returns" '^let [0-9]+ none$' '^if v[0-9]+$' '^assign v[0-9]+ use v[0-9]+$' '^ret v[0-9]+$'
# (the closure of shape_fall_closure: the one that hands back a String)
fall_clo=$(awk -F'\t' '$1 == "fn" && $2 ~ /^__closure_/ && $3 == "%String" { print $2; exit }' "$WORK/a.core")
seq_ "${fall_clo:-__closure_none}" "a closure body's tail join is what it returns" '^if v[0-9]+$' '^assign v[0-9]+ use v[0-9]+$' '^ret v[0-9]+$'

# The closure's body is a function of the IR, its captures its first variables.
caps=$(awk -F'\t' '$1 == "fn" { p = ($2 ~ /^__closure_/) } p && $1 == "v" && $3 == 3 { n++ } END { print n + 0 }' "$WORK/a.core")
if [ "$caps" -ge 2 ]; then note "a closure body's captures are variables" "ok ($caps)"; else bad "a closure body's captures are variables" "found $caps"; fi

# A closure returned where it is made owns its handle captures (flag 2048,
# CORE_VF_ENVOWN); one that stays in its frame does not (AGORA-978).
envown=$(awk -F'\t' '$1 == "fn" { p = ($2 ~ /^__closure_/) } p && $1 == "v" && $3 == 3 && $9 == "%Vec__i64" && int($5 / 2048) % 2 == 1 { n++ } END { print n + 0 }' "$WORK/a.core")
if [ "$envown" -eq 1 ]; then note "a returned closure's env owns its Vec capture" "ok"; else bad "a returned closure's env owns its Vec capture" "found $envown"; fi
stays=$(awk -F'\t' '$1 == "fn" { p = ($2 ~ /^__closure_/) } p && $1 == "v" && $3 == 3 && $9 == "%String" && int($5 / 2048) % 2 == 1 { n++ } END { print n + 0 }' "$WORK/a.core")
if [ "$stays" -eq 0 ]; then note "a closure that stays in its frame owns no capture" "ok"; else bad "a closure that stays in its frame owns no capture" "found $stays"; fi

# The type table lists what the IR mentions.
tys=$(grep -cE '^ty	' "$WORK/a.core")
if [ "$tys" -gt 5 ]; then note "the types are listed" "ok ($tys)"; else bad "the types are listed" "found $tys"; fi
if grep -qE '^ty	%Shape	.*	V	3	Circle	1	double	Rect	2	double	double	Named	1	%String$' "$WORK/a.core"; then note "an enum's variants and payloads" "ok"; else bad "an enum's variants and payloads" "no such ty line"; fi

# A module global set at start by a function: the binary calls the function
# before `main`, where no statement of the IR shows a call. The IR says so
# in an `init` record each, in the order they run (AGORA-1068); a global
# with no initialiser function has none.
cat > "$WORK/g.nu" <<'EOF'
$ `stdlib/std/channel.nu`

@ first → ( Channel i ) { ^ ( chan_new [i] ) }
@ second → ( Channel i ) { ^ ( chan_new [i] ) }

: i plain 0
: ( Channel i ) g_a ( first )
: ( Channel i ) g_b ( second )

@ main → i { ^ plain }
EOF
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --emit-core "$WORK/g.nu") > "$WORK/g.core" 2> "$WORK/g.err"
inits=$(grep -E '^init	' "$WORK/g.core" | cut -f2,3,4 | tr '\t\n' ' ;')
if [ "$inits" = "g_a first %Channel__i64;g_b second %Channel__i64;" ]; then note "a global set at start: its init record, in order" "ok"
else bad "a global set at start: its init record, in order" "got '$inits' $(head -3 "$WORK/g.err")"; fi
if ! grep -qE '^init	' "$WORK/a.core"; then note "no init record without such a global" "ok"; else bad "no init record without such a global" "found one"; fi

# Match arms that more than the variant decides (AGORA-1339): an or-pattern
# is its variants, each a word; an arm with a literal payload is marked `=`;
# a guarded arm is marked `?`, and its guard is an `if` around the arm's
# body, the last statement of the arm's scope, after the payload's binding
# and the guard's computation.
cat > "$WORK/m.nu" <<'EOF'
: | Op {
    Add
    Sub
    Mul
}
: | Sh {
    Rect i
    Pt
}
@ cls Op o → i { ?? o { Add → { ^ 1 } Sub | Mul → { ^ 2 } } }
@ area Sh s → i { ?? s { Rect n ? > n 10 → { ^ 100 } Rect 3 → { ^ 33 } Rect n → { ^ n } _ → { ^ 0 } } }
@ pick Sh s i k → i {
    ?? s {
        Rect n ? > n k → {
            : ( @ i Sh i ) f \ Sh q i x → i { ?? q { Rect m ? > m x → { ^ m } _ → { ^ 0 } } }
            ^ ( f s k )
        }
        _ → { ^ 0 }
    }
}
@ main → i { ^ + + ( cls @ Op { Sub } ) ( area @ Sh { Rect 5 } ) ( pick @ Sh { Rect 5 } 1 ) }
EOF
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --emit-core "$WORK/m.nu") > "$WORK/m.core" 2> "$WORK/m.err"
mg=$(grep -vE '^line ' "$WORK/m.core" | grep -A4 '^arm Rect ?$' | tail -1 | cut -d' ' -f1)
if grep -qx 'arm Sub Mul' "$WORK/m.core" && grep -qx 'arm Rect =' "$WORK/m.core" && [ "$mg" = "if" ]; then
    note "match arms: an or-pattern's words, a literal's =, a guard's if" "ok"
else bad "match arms: an or-pattern's words, a literal's =, a guard's if" "got '$mg' $(head -3 "$WORK/m.err")"; fi
# (…and a closure built inside a guarded arm, with guards of its own, closes
# only its own: every function's blocks are balanced)
mbal=$(awk -F'\t' '/^fn\t/{f=$2; o=0; e=0} /^(scope|if|loop|match|foreach|defer)( |$)/{o++} /^end$/{e++} /^endfn/{if (o != e) print f}' "$WORK/m.core")
if grep -q '^fn	__closure' "$WORK/m.core" && [ -z "$mbal" ]; then
    note "match arms: a closure inside a guarded arm closes only its own guards" "ok"
else bad "match arms: a closure inside a guarded arm closes only its own guards" "unbalanced: $mbal"; fi

# What the program asks to be trusted: an `unsafe` record for each line of
# `--unsafe-report`, the line as it prints it (AGORA-1068, AGORA-1069): an
# unsafe function, an `unsafe % Send` assertion, a foreign `in` claim.
cat > "$WORK/u.nu" <<'EOF'
: P { i x }

unsafe % Send P { }

& `c` @ strlen in s p → i

unsafe @ peek i a → i { ^ ? == a 0 0 # i . # *u # s a 0 }

@ main → i { ^ ( peek 0 ) }
EOF
(cd "$WORK" && NURL_STDLIB="$ROOT" "$NURLC" --emit-core u.nu) > "$WORK/u.core" 2> "$WORK/u.err"
(cd "$WORK" && NURL_STDLIB="$ROOT" "$NURLC" --unsafe-report u.nu) > /dev/null 2> "$WORK/u.rep"
urec=$(grep -E '^unsafe	' "$WORK/u.core" | cut -f2-)
if [ -n "$urec" ] && [ "$urec" = "$(cat "$WORK/u.rep")" ] && [ "$(printf '%s\n' "$urec" | wc -l | tr -d ' ')" = 3 ]; then
    note "the unsafe records are --unsafe-report's lines" "ok"
else bad "the unsafe records are --unsafe-report's lines" "got '$urec' vs '$(cat "$WORK/u.rep")'"; fi
if ! grep -qE '^unsafe	' "$WORK/a.core"; then note "no unsafe record for a program with none" "ok"; else bad "no unsafe record for a program with none" "found one"; fi

# Nothing is left opaque.
fns=$(grep -cE '^fn	' "$WORK/a.core")
if [ "$fns" -gt 10 ] && ! grep -qE '(^| )opaque ' "$WORK/a.core" && ! grep -q '^core' "$WORK/a.err"; then
    note "the shapes: nothing opaque" "ok ($fns functions)"
else
    bad "the shapes: nothing opaque" "$(grep -c '^core-gap' "$WORK/a.err") gap(s), $fns functions"
fi
(cd "$ROOT" && "$NURLC" --emit-core compiler/nurlc.nu) > "$WORK/self.core" 2> "$WORK/self.err"
sfns=$(grep -cE '^fn	' "$WORK/self.core")
if [ "$sfns" -gt 2000 ] && ! grep -qE '(^| )opaque ' "$WORK/self.core" && ! grep -q '^core' "$WORK/self.err"; then
    note "the compiler's own source: nothing opaque" "ok ($sfns functions)"
else
    bad "the compiler's own source: nothing opaque" "$(grep -c '^core-gap' "$WORK/self.err") gap(s), $sfns functions"
fi

# The ownership engine (`--engine`, docs/dev/CORE_IR.md §7): it reads the
# same IR, in shadow. A program with nothing to refuse is `runs-clean`, a
# use after a move is found where it is, and the compiler's own source
# passes it.
(cd "$ROOT" && "$NURLC" --engine compiler/tests/core_ir_shapes.nu) > "$WORK/e.core" 2> "$WORK/e.err"
if grep -qE '^eng	verdict	runs-clean$' "$WORK/e.core"; then note "the engine: the shapes run clean" "ok"; else bad "the engine: the shapes run clean" "$(grep -E '^eng	' "$WORK/e.core" | head -1)"; fi
(cd "$ROOT" && "$NURLC" --engine tools/fuzz/holes/slice_read_after_its_buffer_moved_by_assignment.nu) > "$WORK/r.core" 2> "$WORK/r.err"
if grep -qE "^eng	err	main	10	'a' is used after it was moved: at line 7 it was moved into 't'\. After that 'a' is dead: " "$WORK/r.core" && grep -qE '^eng	verdict	rejected$' "$WORK/r.core"; then
    note "the engine: a use after a move is found" "ok"
else
    bad "the engine: a use after a move is found" "$(grep -E '^eng	' "$WORK/r.core" | head -1)"
fi
# A destructor's read of a view whose source ended is reported where the
# source ends (line 14, the push), not at the drop (line 15), as the walk
# reports it (docs/MEMORY.md §2.14).
(cd "$ROOT" && "$NURLC" --engine tools/fuzz/holes/drop_view_source_reallocated.nu) > "$WORK/d.core" 2> "$WORK/d.err"
if grep -qE "^eng	err	main	14	's' ends here — it was passed to 'string_push_str'" "$WORK/d.core" && ! grep -qE '^eng	err	main	15	' "$WORK/d.core"; then
    note "the engine: a drop's read is reported where its source ends" "ok"
else
    bad "the engine: a drop's read is reported where its source ends" "$(grep -E '^eng	' "$WORK/d.core" | head -1)"
fi
(cd "$ROOT" && "$NURLC" --engine compiler/nurlc.nu) 2> "$WORK/s.err" | grep -E '^eng	' > "$WORK/s.eng"
if grep -qE '^eng	verdict	runs-clean$' "$WORK/s.eng"; then note "the engine: the compiler's own source runs clean" "ok"; else bad "the engine: the compiler's own source runs clean" "$(head -1 "$WORK/s.eng") $(head -1 "$WORK/s.err")"; fi
# A Box of an enum none of whose variants holds a view holds none: a
# function handing back a Box made of its argument views nothing of it
# (`rviews` names no parameter, __src_tys_hold_view; AGORA-1299).
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/box_of_view_free_enum.nu) 2> /dev/null | grep -E '^sum	wrap	' > "$WORK/bx.core"
if grep -qE '	rviews=:	' "$WORK/bx.core"; then
    note "a Box of a view-free enum holds no view" "ok"
else
    bad "a Box of a view-free enum holds no view" "$(cat "$WORK/bx.core")"
fi

# A NURL function that defines a foreign declaration's symbol (same name and
# signature) has a body: its summary is no foreign function's, no `ffi=1`
# (AGORA-1307); the declaration's alone still is.
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/program_defines_a_foreign_name.nu) 2> /dev/null | grep -E '^sum	(sqrt|fabs)	' > "$WORK/pdf.core"
if grep -qE '^sum	sqrt	.*body_done=1' "$WORK/pdf.core" && ! grep -qE '^sum	sqrt	.*ffi=1' "$WORK/pdf.core" \
    && grep -qE '^sum	fabs	.*ffi=1' "$WORK/pdf.core"; then
    note "a program function with a foreign name has no ffi=1" "ok"
else
    bad "a program function with a foreign name has no ffi=1" "$(cat "$WORK/pdf.core")"
fi
# A handle of the standard library whose state holds nothing of the
# program's own is marked `s` (__core_lib_state), a `Mutex` and the
# `( Shared MutexImpl )` inside it; an `Rc` of a struct the program wrote is
# not (AGORA-1304), but `o` (__core_lib_opaque, AGORA-1644).
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/library_handle_state.nu) 2> /dev/null | grep -E '^ty	' > "$WORK/ls.core"
if grep -qE '^ty	%Mutex	[0-9]+	[^	]*s-	' "$WORK/ls.core" && grep -qE '^ty	%Shared__MutexImpl	[0-9]+	[^	]*s-	' "$WORK/ls.core"; then
    note "a library handle's own state is marked s" "ok"
else
    bad "a library handle's own state is marked s" "$(grep -E 'Mutex' "$WORK/ls.core")"
fi
if grep -qE '^ty	%Rc__Tally	[0-9]+	[^	]*-o	' "$WORK/ls.core"; then
    note "a handle over the program's own state is marked o, not s" "ok"
else
    bad "a handle over the program's own state is marked o, not s" "$(grep -E 'Rc__Tally' "$WORK/ls.core")"
fi
# A share hook of the program's own that only shares what the handle holds
# loses the type's `k`, with the program's functions it calls asked too: one
# that calls a helper that prints keeps it, and so does one that makes and
# releases a value with a destructor of the program's (AGORA-1644).
for v in plain noisy drops; do
    say=''; [ "$v" = noisy ] && say='( nurl_println `shared` )'
    [ "$v" = drops ] && say=': Loud l @ Loud { 1 }'
    cat > "$WORK/hook_$v.nu" <<EOF
\$ \`stdlib/std/arc.nu\`

: State { i a }

: Kit { ( Arc State ) st i id }

: Loud { i n }

% Drop Loud { @ drop Loud l → v { ( nurl_println \`gone\` ) } }

@ helper_share Kit k → Kit {
    $say
    ^ @ Kit { ( arc_clone [State] . k st ) . k id }
}

@ Kit_share Kit k → Kit { ^ ( helper_share k ) }

@ Kit_drop sink Kit k → v {}

@ main → i {
    : Kit k @ Kit { ( arc_new [State] @ State { 1 } ) 0 }
    : Kit q ( Kit_share k )
    ^ . q id
}
EOF
    (cd "$ROOT" && "$NURLC" --emit-core "$WORK/hook_$v.nu") 2> /dev/null | grep -E '^ty	%Kit	' > "$WORK/hook_$v.core"
done
if grep -qE '^ty	%Kit	[0-9]+	1c-ht----' "$WORK/hook_plain.core" && grep -qE '^ty	%Kit	[0-9]+	1c-ht-k--' "$WORK/hook_noisy.core" \
    && grep -qE '^ty	%Kit	[0-9]+	1c-ht-k--' "$WORK/hook_drops.core"; then
    note "a share hook is asked with the functions it calls" "ok"
else
    bad "a share hook is asked with the functions it calls" "$(cat "$WORK/hook_plain.core" "$WORK/hook_noisy.core" "$WORK/hook_drops.core")"
fi
# …nor one whose state holds a value with a `% Drop` the program wrote
# (the file of the impl decides).
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/program_drop_around_a_library_type.nu) 2> /dev/null | grep -E '^ty	%Rc__Guarded	' > "$WORK/pdl.core"
if [ -s "$WORK/pdl.core" ] && ! grep -qE '^ty	%Rc__Guarded	[0-9]+	[^	]*s[^	]*	' "$WORK/pdl.core"; then
    note "a state holding a program-written % Drop is not marked s" "ok"
else
    bad "a state holding a program-written % Drop is not marked s" "$(cat "$WORK/pdl.core")"
fi
# …nor one given raw text as its type argument (a view of the program's
# memory): `( Shared s )`.
(cd "$ROOT" && "$NURLC" --emit-core packages/nurl-cert/tests/shared_handle_of_a_view_left_out.nu) 2> /dev/null | grep -E '^ty	%Shared__str	' > "$WORK/lsr.core"
if [ -s "$WORK/lsr.core" ] && ! grep -qE '^ty	%Shared__str	[0-9]+	[^	]*s[^	]*	' "$WORK/lsr.core"; then
    note "a handle given raw text as its type argument is not marked s" "ok"
else
    bad "a handle given raw text as its type argument is not marked s" "$(cat "$WORK/lsr.core")"
fi

# A call through a closure a combinator hands back (one of its own
# literals, `retclom`) asks what that literal may run: the caller's `inout`
# state keeps no view of the `Vec` beside it (AGORA-1334). Before, the
# result was `*` and every argument was taken to keep a view of every other.
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/combinator_closure_called_on_inout_args.nu) 2> /dev/null | grep -E '^sum	run	' > "$WORK/cc.core"
if grep -qE '	vholds=:	' "$WORK/cc.core" && grep -qE '	vkeeps=:	' "$WORK/cc.core"; then
    note "a call through a combinator's closure keeps no view of the other arguments" "ok"
else
    bad "a call through a combinator's closure keeps no view of the other arguments" "$(cat "$WORK/cc.core")"
fi

# A keyword call's result is a closure nobody here follows: it does not take
# on the closures the call compiled just before it hands back (AGORA-1334),
# so a call through it is still taken to keep a view of the other argument.
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/keyword_call_takes_no_earlier_calls_closure.nu) 2> /dev/null | grep -E '^sum	run	' > "$WORK/kc.core"
if grep -qE '	vholds=:0>1	' "$WORK/kc.core"; then
    note "a keyword call takes no closure of the call before it" "ok"
else
    bad "a keyword call takes no closure of the call before it" "$(cat "$WORK/kc.core")"
fi

# A lookup's answer handed on, of numbers alone, lends nothing (AGORA-2244);
# of a text it is a borrow of the Vec.
(cd "$ROOT" && "$NURLC" --emit-core compiler/tests/lookup_of_numbers_handed_on.nu) 2> /dev/null | grep -E '^sum	(point_at|text_at)	' > "$WORK/ln.core"
if grep -qE '^sum	text_at	.*	ret_borrow=1' "$WORK/ln.core" && grep -qE '^sum	point_at	' "$WORK/ln.core" \
    && ! grep -qE '^sum	point_at	.*	(ret_borrow|lkind|lsrc|retpart)=' "$WORK/ln.core"; then
    note "a lookup of numbers handed on is no borrow" "ok"
else
    bad "a lookup of numbers handed on is no borrow" "$(cat "$WORK/ln.core")"
fi

# Two calls through closure values in one statement: the answer does not
# depend on their order. Each call's pending rows join the statement's list
# as words; glued onto the word before, the second call's were read a word
# out of step, and `g0 … g` lost `g`'s answer (AGORA-1336).
for o in ab ba; do
    (cd "$ROOT" && "$NURLC" --emit-core "compiler/tests/closure_value_calls_in_one_statement_$o.nu") 2> /dev/null | grep -E '^sum	run	' > "$WORK/cv$o.core"
    if grep -qE '	vholds=:0>1	' "$WORK/cv$o.core"; then
        note "two closure-value calls in one statement ($o)" "ok"
    else
        bad "two closure-value calls in one statement ($o)" "$(cat "$WORK/cv$o.core")"
    fi
done

# A call nested in another's arguments keeps its own rows whole: its
# `callx` row, and its `vpass` row with the container it may keep a view in
# (AGORA-1336).
(cd "$ROOT" && NURL_BCK_DUMP=1 "$NURLC" --emit-core compiler/tests/nested_call_rows_after_the_statements_rows.nu) 2>&1 > /dev/null | grep -E '^(vpass|callx|arcx|clox)	' > "$WORK/nc.rows"
if grep -qE '^callx	-		[0-9]+	[0-9]+	act	-1		act\(cfg\|string_data\(key\)\)$' "$WORK/nc.rows" && grep -qE '^vpass	cfg		[0-9]+	[0-9]+	act	1		string_data\(key\)$' "$WORK/nc.rows" && ! grep -qE '^arcx	' "$WORK/nc.rows"; then
    note "a nested call's pending rows stay whole" "ok"
else
    bad "a nested call's pending rows stay whole" "$(cat "$WORK/nc.rows")"
fi

# A standard-library function that calls a file-private helper whose own
# body is safe code is safe code itself: uuid_format and uuid_v7 call
# __uuid_push_hex and are no longer raw (fn flags 0, AGORA-1332). Before,
# any `__` call made the caller's body raw.
(cd "$ROOT" && "$NURLC" --emit-core examples/uuidgen.nu) 2> /dev/null | awk -F'\t' '$1=="fn" && ($2=="uuid_format" || $2=="uuid_v7") {print $2, $7}' > "$WORK/uu.core"
if [ "$(cat "$WORK/uu.core")" = "$(printf 'uuid_v7 0\nuuid_format 0')" ] || [ "$(sort "$WORK/uu.core")" = "$(printf 'uuid_format 0\nuuid_v7 0')" ]; then
    note "a library function calling a safe private helper is safe code" "ok"
else
    bad "a library function calling a safe private helper is safe code" "$(cat "$WORK/uu.core")"
fi

# A sealed field handed to a function compiled later: whether the callee
# changes it is asked of the ownership engine, which does not run here
# (AGORA-2150: the question found no tables, and nurlc stopped). What a
# compile takes is lowered, and what it refuses is refused in its words.
for f in sealed_field_read_and_copied diag_sealed_field_changed diag_sealed_field_changed_in_an_arm diag_sealed_field_changed_through_a_view diag_sealed_field_view_handed_back; do
    (cd "$ROOT" && "$NURLC" "compiler/tests/$f.nu") > /dev/null 2> "$WORK/sf.ll"; a=$?
    (cd "$ROOT" && "$NURLC" --emit-core "compiler/tests/$f.nu") > /dev/null 2> "$WORK/sf.core"; b=$?
    case "$f" in diag_*) w=1 ;; *) w=0 ;; esac
    if [ "$a" = "$w" ] && [ "$b" = "$w" ] && cmp -s "$WORK/sf.ll" "$WORK/sf.core"; then
        note "$f: as a compile has it" "ok"
    else
        bad "$f: as a compile has it" "exit $a and $b: $(head -4 "$WORK/sf.core")"
    fi
done

# `--emit-core` prints the IR, not LLVM IR.
if grep -qE '^define |^declare ' "$WORK/a.core"; then bad "--emit-core prints no LLVM IR" "found a define"; else note "--emit-core prints no LLVM IR" "ok"; fi

echo ""
if [ "$fails" -eq 0 ]; then echo "core_ir: OK"; exit 0; fi
echo "core_ir: $fails assertion(s) failed"
exit 1
