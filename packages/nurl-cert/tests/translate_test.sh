#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  nurl-cert's translator (src/tolean.nu, `nurl-cert translate`) (AGORA-1020).
#
#  Run from anywhere in a checkout:  packages/nurl-cert/tests/translate_test.sh
#  Needs: build/nurlc. Env: NURL_CERT a built nurl-cert (default: build it
#  into build/).
#
#  1. Fail closed: edits of a certify program's core IR that the translator
#     cannot render faithfully are reported `unsupported` (exit 2, the
#     reason on stderr), and a core IR it cannot read (a column that is not
#     an integer, fewer fields than a line counts, an `endfn` with no
#     function open, a missing word; and, deliberately stricter than the
#     Python prototype was, an operand count past the words there are or
#     a block with no `end`) is exit 1, never a term; a sparse variable
#     id or many variables cost no more than their number.
#  2. The cost of `translate` and `fmodel` grows with a function's length, not
#     with its square (tests/scaling.sh, on counts).
#  The term is compared with formal/C's own elaborator, `elabIR`, over the
#  corpus (tools/ncore/elab_parity.sh). The Python prototype it was
#  once compared with byte for byte is retired (AGORA-1048: no Python
#  mirror of a NURL component, note python-dev-only).
# ============================================================
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="$ROOT/build/nurlc"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0
pass=0
ok()  { pass=$((pass + 1)); echo "  ok    $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $1"; }

if [ -n "${NURL_CERT:-}" ]; then
    CERT="$NURL_CERT"
else
    CERT="$ROOT/build/nurl-cert"
    ( cd packages/nurl-cert && "$ROOT/nurl.sh" -O0 src/main.nu "$CERT" ) > "$TMP/build.log" 2>&1 \
        || { cat "$TMP/build.log"; echo "FAIL: nurl-cert did not build"; exit 1; }
fi

# tl CORE: the exit code of `nurl-cert translate CORE`; stdout in $TMP/out, stderr in $TMP/err.
tl() { "$CERT" translate "$1" > "$TMP/out" 2> "$TMP/err"; echo $?; }

# expect_unsupported NAME CORE REASON: exit 2, nothing on stdout, `unsupported: …REASON…` on stderr.
expect_unsupported() {
    rc=$(tl "$2")
    if [ "$rc" = 2 ] && [ ! -s "$TMP/out" ] && grep -q "^unsupported: .*$3" "$TMP/err"; then ok "$1"
    else bad "$1 (exit $rc; expected unsupported: …$3)"; sed 's/^/        /' "$TMP/err" | head -3; fi
}

echo "== 1. fail closed"
"$NURLC" --emit-core tools/ncore/certify/temporary_dropped_in_an_if_arm.nu > "$TMP/a.core" || { echo "FAIL: nurlc"; exit 1; }
rc=$(tl "$TMP/a.core")
if [ "$rc" = 0 ] && head -1 "$TMP/out" | grep -qx 'import C.A2Prog' && grep -q '^def P : Prog := ' "$TMP/out"; then
    ok "the unedited program translates"
else bad "the unedited program translates (exit $rc)"; fi

# A read of the arm's temporary after the `if` (its drop is the arm's
# last line, so the rest of the arm's own list is empty; github#2242's review).
awk '/^fn\tmain\t/{m=1} m && /^drop 3$/ && !d {print; print "eval call string_len 1 v4"; d=1; next} {print}' \
    "$TMP/a.core" > "$TMP/b.core"
expect_unsupported "a temporary read after an arm's drop" "$TMP/b.core" "read after its drop"

# (AGORA-1129) A String a forwarder lends back (`r := fwd s`, bound on by
# `use`), read after its source `s` is dropped: the result is a borrow of
# `s`, so the read is of released memory. Unedited, it translates.
"$NURLC" --emit-core tools/ncore/certify/string_lent_back_by_a_forwarder.nu > "$TMP/lf.core" || { echo "FAIL: nurlc"; exit 1; }
rc=$(tl "$TMP/lf.core"); [ "$rc" = 0 ] && ok "a lent-back String's program translates" || bad "a lent-back String's program translates (exit $rc)"
awk '/^fn\tmain\t/{m=1} m && /^line 18$/ && !d {print; print "drop 1"; d=1; next} {print}' "$TMP/lf.core" > "$TMP/lf2.core"
grep -qx 'drop 1' "$TMP/lf2.core" || bad "the lent-back edit applied"
expect_unsupported "a lent-back String read after its source's drop" "$TMP/lf2.core" "read after its drop"
# ...and only what the result lends counts: `r := first s t` lends `s`
# alone (`lkind=10`), `q := fwd r` lends it on. A drop of `t`, or of the
# lent binding `r` (which releases nothing), before a read of `q` stays a
# translation; a drop of `s` does not (#2578's review).
printf '$ `stdlib/core/string.nu`\n\n@ first String a String b → String { ^ a }\n\n@ fwd String x → String { ^ x }\n\n@ main → i {\n    : String s ( string_from `a string long enough for the heap, one` )\n    : String t ( string_from `a string long enough for the heap, two` )\n    : String r ( first s t )\n    : String q ( fwd r )\n    ^ + ( string_len r ) ( string_len q )\n}\n' > "$TMP/lk.nu"
"$NURLC" --emit-core "$TMP/lk.nu" > "$TMP/lk.core" 2> /dev/null || bad "lk: nurlc --emit-core"
lk_drop() { awk -v d="drop $1" '/^fn\tmain\t/{m=1} m && /^line 12$/ && !x {print; print d; x=1; next}
    m && /^eval call string_len 1 v5$/ && !y {y=1; next} {print}' "$TMP/lk.core" > "$TMP/lk$1.core"
    grep -qx "drop $1" "$TMP/lk$1.core" || bad "the lk edit drop $1 applied"; }
lk_drop 3; rc=$(tl "$TMP/lk3.core"); [ "$rc" = 0 ] && ok "a result read after a drop of an argument it does not lend" || bad "a result read after a drop of an argument it does not lend (exit $rc)"
lk_drop 5; rc=$(tl "$TMP/lk5.core"); [ "$rc" = 0 ] && ok "a forwarded result read after a drop of the lent binding it came from" || bad "a forwarded result read after a drop of the lent binding it came from (exit $rc)"
lk_drop 1; expect_unsupported "a forwarded result read after its source's drop" "$TMP/lk1.core" "read after its drop"
# A cursor (a named binding without the owning flag, `let w use v1`)
# borrows its owner: a read of it, or of a result lent from it, after the
# owner's drop is of released memory (#2578's review). Unedited, each
# translates.
"$NURLC" --emit-core tools/ncore/certify/cursor_over_a_vec.nu > "$TMP/cu.core" || bad "cu: nurlc --emit-core"
awk '/^fn\tmain\t/{m=1} m && /^line 7$/ && !x {print; print "drop 1"; x=1; next} {print}' "$TMP/cu.core" > "$TMP/cu1.core"
grep -qx 'drop 1' "$TMP/cu1.core" || bad "the cursor edit applied"
expect_unsupported "a cursor read after its owner's drop" "$TMP/cu1.core" "read after its drop"
printf '$ `stdlib/core/string.nu`\n\n@ fwd String x → String { ^ x }\n\n@ main → i {\n    : ~ String s ( string_from `a string long enough for the heap, one` )\n    : ~ String c s\n    : String r ( fwd c )\n    ^ ( string_len r )\n}\n' > "$TMP/cf.nu"
"$NURLC" --emit-core "$TMP/cf.nu" > "$TMP/cf.core" 2> /dev/null || bad "cf: nurlc --emit-core"
rc=$(tl "$TMP/cf.core"); [ "$rc" = 0 ] && ok "a result lent from a cursor translates" || bad "a result lent from a cursor translates (exit $rc)"
awk '/^fn\tmain\t/{m=1} m && /^eval call string_len 1 v/ && !x {print "drop 1"; x=1} {print}' "$TMP/cf.core" > "$TMP/cf1.core"
grep -qx 'drop 1' "$TMP/cf1.core" || bad "the cursor-lend edit applied"
expect_unsupported "a result lent from a cursor read after the owner's drop" "$TMP/cf1.core" "read after its drop"
# (AGORA-1193) A `Slice` handed back borrows every argument its summary
# names, both ways at once: `lkind` with `ret_alias` / `retlend` (argument
# 0 here) and `retptr` (argument 1). A raw summary naming both, edited in:
# a read of the Slice after a drop of either argument is of released
# memory (CodeRabbit on github#2741). Unedited, it translates.
printf '$ `stdlib/core/vec.nu`\n$ `stdlib/core/slice.nu`\n\n@ second ( Vec u ) a ( Vec u ) b → ( Slice u ) { ^ ( slice_from_vec [u] b ) }\n\n@ main → i {\n    : ( Vec u ) s ( vec_new [u] )\n    : ( Vec u ) t ( vec_new [u] )\n    : ( Slice u ) v ( second s t )\n    ^ ( slice_len [u] v )\n}\n' > "$TMP/sl.nu"
"$NURLC" --emit-core "$TMP/sl.nu" > "$TMP/sl0.core" 2> /dev/null || bad "sl: nurlc --emit-core"
sed 's/^sum\tsecond\t2\t.*/sum\tsecond\t2\tsafe=1\tvkeeps=:\tvholds=:\tinvoke_only=0\tret_alias=0\tretlend=1\tlkind=10\tretptr=1\tbody_done=1/' "$TMP/sl0.core" > "$TMP/sl.core"
grep -q 'lkind=10.retptr=1' "$TMP/sl.core" || bad "the mixed-summary edit applied"
rc=$(tl "$TMP/sl.core"); [ "$rc" = 0 ] && ok "a Slice lent by two summaries translates" || bad "a Slice lent by two summaries translates (exit $rc)"
for k in 1 3; do
    awk -v d="drop $k" '/^fn\tmain\t/{m=1} m && /^eval call slice_len__u8 1 v5$/ && !x {print d; x=1} {print}' "$TMP/sl.core" > "$TMP/sl$k.core"
    grep -qx "drop $k" "$TMP/sl$k.core" || bad "the slice edit drop $k applied"
    expect_unsupported "a Slice read after a drop of the argument its $([ $k = 1 ] && echo lkind || echo retptr) names" "$TMP/sl$k.core" "read after its drop"
done

# A statement the translation has no rule for: a `defer` whose block does
# more than evaluate (a `let`; AGORA-1187: one that only evaluates, naming no
# variable, is in place before each `ret` and the function's end).
awk '/^fn\tmain\t/{m=1} m && /^scope$/ && !d {print; print "defer"; print "let 900 use c"; print "end"; d=1; next} {print}' \
    "$TMP/a.core" > "$TMP/c.core"
expect_unsupported "a statement with no rule (a defer that binds)" "$TMP/c.core" "main: statement defer"
awk '/^fn\tmain\t/{m=1} m && /^scope$/ && !d {print; print "defer"; print "scope"; print "eval call nurl_println 1 c"; print "end"; print "end"; d=1; next} {print}' \
    "$TMP/a.core" > "$TMP/c2.core"
rc=$(tl "$TMP/c2.core"); [ "$rc" = 0 ] && ok "a defer that only prints a literal translates" || bad "a defer that only prints a literal translates (exit $rc)"

# A construct the walk did not lower.
awk '/^fn\tmain\t/{m=1} m && /^scope$/ && !d {print; print "eval opaque x 0"; d=1; next} {print}' \
    "$TMP/a.core" > "$TMP/d.core"
expect_unsupported "an opaque rvalue" "$TMP/d.core" "main: rvalue opaque"

# A call of a function that is neither the program's nor an A2 construct.
awk '/^fn\tmain\t/{m=1} m && /^scope$/ && !d {print; print "eval call no_such_function 0"; d=1; next} {print}' \
    "$TMP/a.core" > "$TMP/e.core"
expect_unsupported "a call of a function not in the program" "$TMP/e.core" "call of no_such_function, not in the program"
# A result whose payload is raw text (`!s E`): a raw string held in a value
# is a view, not owned text, so it is refused, as a struct field's is
# (AGORA-1044; the result itself is `sum E T`).
printf '$ `stdlib/core/errors.nu`\n\n@ g !s IoErr r → i {\n    ?? r {\n        T _ → { ^ 0 }\n        F _ → { ^ 1 }\n    }\n}\n\n@ main → i {\n    ^ 0\n}\n' > "$TMP/rs.nu"
"$NURLC" --emit-core "$TMP/rs.nu" > "$TMP/rs.core" 2> /dev/null || bad "rs: nurlc --emit-core"
expect_unsupported "a raw string held in a result" "$TMP/rs.core" "a raw string held in a result"
# ... and one nested in a member: an option of raw text inside a result
printf '$ `stdlib/core/errors.nu`\n\n@ g !?s IoErr r → i {\n    ?? r {\n        T _ → { ^ 0 }\n        F _ → { ^ 1 }\n    }\n}\n\n@ main → i {\n    ^ 0\n}\n' > "$TMP/ros.nu"
"$NURLC" --emit-core "$TMP/ros.nu" > "$TMP/ros.core" 2> /dev/null || bad "ros: nurlc --emit-core"
expect_unsupported "an option of raw text held in a result" "$TMP/ros.core" "a raw string held in a result"
# An option of raw text (`?s`) is refused too (AGORA-1045), so is one in a
# struct field reached through a result's member named by its struct
printf '@ g ?s o → i {\n    ?? o {\n        T _ → { ^ 0 }\n        F → { ^ 1 }\n    }\n}\n\n@ main → i {\n    ^ 0\n}\n' > "$TMP/os.nu"
"$NURLC" --emit-core "$TMP/os.nu" > "$TMP/os.core" 2> /dev/null || bad "os: nurlc --emit-core"
expect_unsupported "an option of raw text" "$TMP/os.core" "a raw string held in an option"
printf '$ `stdlib/core/errors.nu`\n\n: H {\n    ?s name\n    i n\n}\n\n@ g !H IoErr r → i {\n    ?? r {\n        T _ → { ^ 0 }\n        F _ → { ^ 1 }\n    }\n}\n\n@ main → i {\n    ^ 0\n}\n' > "$TMP/rhs.nu"
"$NURLC" --emit-core "$TMP/rhs.nu" > "$TMP/rhs.core" 2> /dev/null || bad "rhs: nurlc --emit-core"
expect_unsupported "a struct with an option of raw text, held in a result" "$TMP/rhs.core" "a raw string held in an option"

# No entry.
sed 's/^fn\tmain\t/fn\tnot_main\t/' "$TMP/a.core" > "$TMP/f.core"
expect_unsupported "a program without main" "$TMP/f.core" "no main"

# A raw string held in a struct field: in a struct the standard library
# defines (`l` on its ty line), a pointer the library manages - refused; in
# one of the program's own, a view of the text it was made from (AGORA-1101).
printf 'ty\t%%S\t0\t1c-----l\tS\tA\t0\tF\t2\ta\ti64\tb\ti8*\tV\t0\nfn\tmain\ti64\t0\t1\tp.nu\t0\t\nv\t0\t1\t1\t0\t1\t-1\tx\t%%S\nret c\nendfn\nversion\t7\n' > "$TMP/g.core"
expect_unsupported "a raw string in a field of a library struct" "$TMP/g.core" "a raw string held in a field of the standard library's type"
sed 's/1c-----l/1c------/' "$TMP/g.core" > "$TMP/g2.core"
if [ "$(tl "$TMP/g2.core")" = 0 ]; then ok "a raw string in a field of the program's own struct is a view"; else bad "a raw string in a field of the program's own struct is a view"; fi

# A struct holding a view of a temporary String, copied, read after the
# temporary's drop (AGORA-1101; CodeRabbit on github#2572): the literal and
# its copy view the String, and the read is refused.
printf 'ty\t%%Tok\t2\t0-------\tTok\tA\t0\tF\t2\ttext\ti8*\tn\ti64\tV\t0\nfn\tmain\ti64\t0\t1\tp.nu\t0\t\nv\t0\t2\t1\t0\t1\t-1\t\t%%String\nv\t1\t2\t1\t0\t1\t-1\t\ti8*\nv\t2\t2\t1\t0\t1\t-1\t\t%%Tok\nv\t3\t1\t1\t0\t1\t-1\tt\t%%Tok\nscope\nlet 0 call string_from 1 c\nlet 1 call string_data 1 v0\nlet 2 agg - 2 v1 c\t%%Tok\nlet 3 use v2\ndrop 2\ndrop 1\ndrop 0\neval call nurl_println 1 v3/text\nret c\nend\nendfn\nversion\t7\n' > "$TMP/tv.core"
expect_unsupported "a struct's view of a temporary, copied, read after its drop" "$TMP/tv.core" "read after its drop"

# (AGORA-1187) A closure type that hands back a raw string: its interface's
# result is a view, which nurlc's caller copies (`__nurl_ownstr`), and each
# code hands back static text or a view it was handed. A code handing back
# text it owns (nurl_str_int's) is not translated. One that takes raw text
# is lent text, its interface's view (AGORA-1260):
# tools/ncore/certify/clo_takes_raw_text_*.
printf '@ main → i {\n    : ( @ s ) f \\ → s { ^ ( nurl_str_int 3 ) }\n    ( puts ( f ) )\n    ^ 0\n}\n' > "$TMP/h.nu"
"$NURLC" --emit-core "$TMP/h.nu" > "$TMP/h.core" 2> /dev/null || bad "h: nurlc --emit-core"
expect_unsupported "a closure handing back raw text it owns" "$TMP/h.core" "a closure handing back raw text other than static text or a view it was handed"

# (AGORA-1187) A print whose result is bound (`let 1 call puts 1 v0`, a
# number): the text read, then the result an untracked number, bound
# before it is read; nurlc writes `eval call puts` and drops the result,
# so the edit makes the bound form. Before, the call fell back to a retry
# with no result, which left `v1` unbound.
printf '@ h s x → i32 {\n    : i32 r ( puts x )\n    ^ r\n}\n@ main → i {\n    : i32 c ( h `z` )\n    ? < c 0 { ^ 1 } {}\n    ^ 0\n}\n' > "$TMP/pk.nu"
"$NURLC" --emit-core "$TMP/pk.nu" > "$TMP/pk.core" 2> /dev/null || bad "pk: nurlc --emit-core"
awk '/^fn\th\t/{m=1} /^endfn/{m=0} m && /^eval call puts 1 v0$/ {print "let 1 call puts 1 v0"; s=1; next} m && s && /^let 1 use c$/ {s=0; next} {print}' "$TMP/pk.core" > "$TMP/pk2.core"
grep -qx 'let 1 call puts 1 v0' "$TMP/pk2.core" || bad "the bound-print edit applied"
rc=$(tl "$TMP/pk2.core")
if [ "$rc" = 0 ] && grep -qF '(.letv 3 (.expr (.slen 0)) (.letv 2 (.expr .any) (.assign 1 (.expr (.var 2)))))' "$TMP/out"; then
    ok "a print's bound result: an untracked number bound after the text read"
else bad "a print's bound result (exit $rc)"; grep -A2 '^def fn0' "$TMP/out" | sed 's/^/        /' | head -3; sed 's/^/        /' "$TMP/err" | head -3; fi

# (AGORA-1187) Joins of literals nested five deep, each given 64 times
# the one below it: a set of joins a depth, a pass each (a recursion into
# each arm checked one again per path, some 4.5e9 line visits here). Every
# join is static text; the translation finishes at once.
{ printf 'fn\tmain\ti64\t0\t1\tp.nu\t0\t\n'
  for k in 0 1 2 3 4; do printf 'v\t%s\t1\t1\t0\t1\t-1\tj%s\ti8*\n' "$k" "$k"; done
  printf 'scope\n'
  for k in 0 1 2 3 4; do printf 'let %s none\n' "$k"; done
  printf 'assign v4 use c\n'
  for k in 3 2 1 0; do for _ in $(seq 64); do printf 'assign v%s use v%s\n' "$k" "$((k + 1))"; done; done
  printf 'eval call puts 1 v0\nret c\nend\nendfn\nversion\t7\n'; } > "$TMP/lj.core"
rc=$(timeout 60 "$CERT" translate "$TMP/lj.core" > "$TMP/out" 2> "$TMP/err"; echo $?)
if [ "$rc" = 0 ] && grep -qF '(.letv 1 (.slit []) (.letv 2 (.slit []) (.letv 3 (.slit []) (.letv 4 (.slit []) (.letv 5 (.slit [])' "$TMP/out"; then ok "joins of literals nested five deep, 64 arms each: static text, in one pass a depth"
else bad "joins of literals nested five deep (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi

# A core IR the reader cannot read: exit 1, no term, no `unsupported`.
printf 'fn\tmain\ti64\t0\t1\tp.nu\t0\t\nv\t0\t1\t1\t0\t1\t-1\tx\ti64\nlet x use c\nret c\nendfn\nversion\t7\n' > "$TMP/i.core"
rc=$(tl "$TMP/i.core")
if [ "$rc" = 1 ] && [ ! -s "$TMP/out" ] && grep -q '^nurl-cert: internal: ' "$TMP/err"; then ok "an unreadable core IR stops the translation (exit 1)"
else bad "an unreadable core IR stops the translation (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi

# expect_internal NAME CORE REASON: exit 1, nothing on stdout, `nurl-cert: internal: …REASON…`
# (where the retired Python prototype stopped with an exception).
expect_internal() {
    rc=$(tl "$2")
    if [ "$rc" = 1 ] && [ ! -s "$TMP/out" ] && grep -q "^nurl-cert: internal: .*$3" "$TMP/err"; then ok "$1"
    else bad "$1 (exit $rc; expected internal: …$3)"; sed 's/^/        /' "$TMP/err" | head -3; fi
}

# A small program of two functions, edited below.
printf 'fn\thelper\ti64\t1\t1\tp.nu\t0\t\nv\t0\t0\t0\t0\t1\t-1\tx\ti64\nscope\nret c\nend\nendfn\nfn\tmain\ti64\t0\t2\tp.nu\t0\t\nscope\neval call helper 1 c\nret c\nend\nendfn\nversion\t7\n' > "$TMP/s.core"
rc=$(tl "$TMP/s.core"); [ "$rc" = 0 ] && ok "the small program translates" || bad "the small program translates (exit $rc)"
sed 's/^fn\thelper\ti64\t1/fn\thelper\ti64\toops/' "$TMP/s.core" > "$TMP/n1.core"
expect_internal "a parameter count that is not an integer" "$TMP/n1.core" "parameter count is not an integer: oops"
sed 's/^fn\thelper\ti64\t1/fn\thelper\ti64\t99999999999999999999/' "$TMP/s.core" > "$TMP/n1b.core"
expect_internal "a parameter count past 64 bits" "$TMP/n1b.core" "parameter count is not an integer"
sed 's/^v\t0\t0\t0\t0/v\t0\t0\t0\tx1/' "$TMP/s.core" > "$TMP/n1c.core"
expect_internal "a variable's flags that are not an integer" "$TMP/n1c.core" "flags is not an integer: x1"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t2\ta\ti64\n'; } > "$TMP/n2.core"
expect_internal "a ty line with fewer field pairs than it counts" "$TMP/n2.core" "fewer fields than it counts"
{ cat "$TMP/s.core"; printf 'endfn\n'; } > "$TMP/n4.core"
expect_internal "an endfn with no function open" "$TMP/n4.core" "an endfn with no function open"
# A sparse variable id: indexed sparsely (no billion-entry table), read as
# the retired prototype read it (the numbering past it).
awk '/^fn\tmain\t/{print; print "v\t1000000000\t2\t1\t0\t2\t-1\t\ti64"; next} {print}' "$TMP/s.core" > "$TMP/n3.core"
rc=$(timeout 20 "$CERT" translate "$TMP/n3.core" > "$TMP/out" 2> "$TMP/err"; echo $?)
if [ "$rc" = 0 ] && grep -q 'nvars := 1000000005 }' "$TMP/out"; then ok "a sparse variable id (10^9) costs nothing"
else bad "a sparse variable id (10^9) costs nothing (exit $rc)"; fi
sed 's/^v\t0\t0/v\t1000000000\t0/' "$TMP/s.core" > "$TMP/n3b.core"
expect_internal "a parameter with no v line (its only variable's id 10^9)" "$TMP/n3b.core" "a variable the function does not declare"
# A summary's parameter past 64 bits is no parameter (it does not wrap to 0).
{ cat "$TMP/s.core"; printf 'sum\thelper\t1\tsink=18446744073709551616\n'; } > "$TMP/n5.core"
rc=$(tl "$TMP/n5.core")
if [ "$rc" = 0 ] && grep -q 'params := \[(.inp, .int)\]' "$TMP/out" && ! grep -q '\.sink' "$TMP/out"; then ok "sink=2^64 marks no parameter"
else bad "sink=2^64 marks no parameter (exit $rc)"; fi
# Many variables: their first-seen order is found in n log n.
{ printf 'fn\tmain\ti64\t0\t1\tp.nu\t0\t\n'; seq 200000 -1 1 | awk '{print "v\t" $1 "\t2\t1\t0\t1\t-1\t\ti64"}'; printf 'scope\nret c\nend\nendfn\nversion\t7\n'; } > "$TMP/n6.core"
rc=$(timeout 20 "$CERT" translate "$TMP/n6.core" > "$TMP/out" 2> "$TMP/err"; echo $?)
[ "$rc" = 0 ] && ok "200000 variables in reverse order translate in time" || bad "200000 variables in reverse order translate in time (exit $rc)"
# Intentional deviations from the retired prototype (fail closed on malformed IR):
# an operand count past the operand words there are, and a block with no
# `end` (the prototype read both). An empty scope stays valid.
sed 's/^eval call helper 1 c$/eval call helper 1/' "$TMP/s.core" > "$TMP/r1.core"
expect_internal "a call that counts more operands than it has" "$TMP/r1.core" "malformed operands: main, statement 2: a call that counts 1 operands and has 0"
sed 's/^eval call helper 1 c$/eval call helper 0/' "$TMP/s.core" > "$TMP/r1b.core"
rc=$(tl "$TMP/r1b.core"); [ "$rc" = 0 ] && ok "a call that counts 0 operands and has 0 translates" || bad "a call that counts 0 operands and has 0 translates (exit $rc)"
sed 's/^eval call helper 1 c$/eval scalar 3 c c/' "$TMP/s.core" > "$TMP/r1c.core"
expect_internal "a scalar that counts more operands than it has" "$TMP/r1c.core" "malformed operands: main, statement 2: a scalar that counts 3 operands and has 2"
awk '/^fn\tmain\t/{m=1} m && /^end$/ && !d {d=1; next} {print}' "$TMP/s.core" > "$TMP/r2.core"
expect_internal "a scope with no end before the function's end" "$TMP/r2.core" "malformed block: main, statement 3: a block (scope) with no end"
awk '/^fn\tmain\t/{m=1} m && /^ret c$/ {print "end"} {print}' "$TMP/s.core" > "$TMP/r2b.core"
expect_internal "an end with no block open" "$TMP/r2b.core" "malformed block: main, statement 5: an end with no block open"
awk '/^fn\tmain\t/{m=1} m && /^scope$/ && !d {print; print "scope"; print "end"; d=1; next} {print}' "$TMP/s.core" > "$TMP/r2c.core"
rc=$(tl "$TMP/r2c.core"); [ "$rc" = 0 ] && ok "an empty scope translates" || bad "an empty scope translates (exit $rc)"

# Deliberately stricter than the prototype too (`malformed`): counts below 0,
# a function left open, ids below 0, kinds outside 0-3.
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t-1\tV\t0\n'; } > "$TMP/q1.core"
expect_internal "a ty line's field count -1" "$TMP/q1.core" "malformed: a ty line's field count below 0"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t0\tV\t0\n'; } > "$TMP/q1b.core"
rc=$(tl "$TMP/q1b.core"); [ "$rc" = 0 ] && ok "a ty line's field count 0 reads" || bad "a ty line's field count 0 reads (exit $rc)"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t-2\tF\t0\tV\t0\n'; } > "$TMP/q1c.core"
expect_internal "a ty line's type-argument count -2" "$TMP/q1c.core" "malformed: a ty line's type-argument count below 0"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t0\tV\t2\tA\t0\n'; } > "$TMP/q1d.core"
expect_internal "a ty line with fewer variants than it counts" "$TMP/q1d.core" "malformed: a ty line with fewer variants than it counts"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t0\tV\t1\tA\t-1\n'; } > "$TMP/q1e.core"
expect_internal "a variant's payload count -1" "$TMP/q1e.core" "malformed: a variant's payload count below 0"
sed 's/^fn\tmain\ti64\t0/fn\tmain\ti64\t-1/' "$TMP/s.core" > "$TMP/q2.core"
expect_internal "a parameter count -1" "$TMP/q2.core" "malformed: an fn line's parameter count below 0"
sed -n 6p "$TMP/s.core" | grep -qx endfn || bad "the small program's first endfn is line 6"
awk 'NR==6 && /^endfn$/ {next} {print}' "$TMP/s.core" > "$TMP/q3.core"
expect_internal "an fn line while a function is open" "$TMP/q3.core" "malformed: an fn line while function helper is open"
{ printf 'version\t7\n'; head -n -2 "$TMP/s.core"; } > "$TMP/q4.core"
expect_internal "the input ending inside a function" "$TMP/q4.core" "malformed: the input ends inside function main"
sed 's/^eval call helper 1 c$/eval call helper -1/' "$TMP/s.core" > "$TMP/q5.core"
expect_internal "a call that counts -1 operands" "$TMP/q5.core" "malformed operands: main, statement 2: a call that counts -1 operands"
sed 's/^v\t0\t0\t0\t0/v\t-1\t0\t0\t0/' "$TMP/s.core" > "$TMP/q6.core"
expect_internal "a variable id -1" "$TMP/q6.core" "malformed: a variable's id below 0"
sed 's/^v\t0\t0\t0\t0/v\t0\t7\t0\t0/' "$TMP/s.core" > "$TMP/q7.core"
expect_internal "a variable kind 7" "$TMP/q7.core" "malformed: a variable's kind is not 0 to 3"
awk '/^fn\tmain\t/{m=1} m && /^ret c$/ {print "let -3 use c"} {print}' "$TMP/s.core" > "$TMP/q8.core"
expect_internal "a statement's variable id -3" "$TMP/q8.core" "malformed: a variable id below 0"

# Exact counts (CodeRabbit round 3): a ty line's type arguments are the
# columns between `A n` and `F`; a call has exactly its operands.
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\ti64\tF\t0\tV\t0\n'; } > "$TMP/x1.core"
expect_internal "a ty line with surplus type-argument columns" "$TMP/x1.core" "malformed: a ty line with more type arguments than it counts"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t0\tV\t1\tA\t0\tjunk\n'; } > "$TMP/x3.core"
expect_internal "a ty line with columns after its variants" "$TMP/x3.core" "malformed: a ty line with columns after its variants"
{ cat "$TMP/s.core"; printf 'ty\t%%S\t0\t1c----\tS\tA\t0\tF\t0\tV\t0\n'; } > "$TMP/x3b.core"
rc=$(tl "$TMP/x3b.core"); [ "$rc" = 0 ] && ok "a ty line A 0 F 0 V 0 reads" || bad "a ty line A 0 F 0 V 0 reads (exit $rc)"
sed 's/^eval call helper 1 c$/eval call helper 0 v0/' "$TMP/s.core" > "$TMP/x2.core"
expect_internal "a call with an operand word past its count" "$TMP/x2.core" "malformed operands: main, statement 2: a call that counts 0 operands and has 1"

# A word a statement does not have.
sed 's/^ret c$/ret/' "$TMP/s.core" > "$TMP/n7.core"
expect_internal "a ret with no operand word" "$TMP/n7.core" "a word the core IR's statement does not have"

# AGORA-1030: an untracked number a statement consumes (a call's `c`
# argument) is bound at that statement, `(.letv q (.expr .any) …)`: inside a
# loop, each round's is any number again, not one value for every round.
cat > "$TMP/lp.nu" <<'NU'
$ `stdlib/core/vec.nu`
@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k 3 {
        ( vec_push [i] v 7 )
        = k + k 1
    }
    ^ ( vec_len [i] v )
}
NU
"$NURLC" --emit-core "$TMP/lp.nu" > "$TMP/lp.core" 2> /dev/null || bad "lp: nurlc --emit-core"
rc=$(tl "$TMP/lp.core")
q=$(grep -o '(.push [0-9]* [0-9]*)' "$TMP/out" | head -1 | sed 's/(.push [0-9]* \([0-9]*\))/\1/')
body=$(grep 'body := ' "$TMP/out" | grep '(.push ')
inloop=${body#*(.loop }
if [ "$rc" = 0 ] && [ -n "$q" ] && case "$inloop" in *"(.letv $q (.expr .any) (.seq (.push "*) true ;; *) false ;; esac \
    && case "${body%%(.loop *}" in *"(.letv $q "*) false ;; *) true ;; esac; then
    ok "a call's untracked argument in a loop is bound in the loop's body (fresh each round)"
else bad "a call's untracked argument in a loop is bound in the loop's body (exit $rc, temporary ${q:-none})"; fi

echo "== 1a. the runtime's read-only calls (AGORA-1059)"
# `nurl_print`, `nurl_eprint`, `nurl_str_eq`, … are the reads they make: a
# text argument's read is checked live (`.slen` of a view, `.len` of an
# owner), a scalar answer is a number the model does not track.
"$NURLC" --emit-core tools/ncore/certify/runtime_text_written_out.nu > "$TMP/rt.core" 2> /dev/null || bad "rt: nurlc --emit-core"
rc=$(tl "$TMP/rt.core")
if [ "$rc" = 0 ] && grep -q '(\.expr (\.slen ' "$TMP/out" && ! grep -q 'nurl_print' "$TMP/err"; then
    ok "a program that writes text out translates, its views' reads in the term"
else bad "a program that writes text out translates (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
"$NURLC" --emit-core tools/ncore/certify/runtime_texts_compared.nu > "$TMP/rc.core" 2> /dev/null || bad "rc: nurlc --emit-core"
rc=$(tl "$TMP/rc.core")
if [ "$rc" = 0 ] && grep -q '(\.expr \.any)' "$TMP/out"; then ok "a program that compares texts translates, each answer an untracked number"
else bad "a program that compares texts translates (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
# A call of one with another operand count is no construct: refused.
awk '/^fn\tmain\t/{m=1} m && /^eval call nurl_print 1 / && !d {print "eval call nurl_print 2 " $5 " " $5; d=1; next} {print}' \
    "$TMP/rt.core" > "$TMP/rt2.core"
expect_unsupported "nurl_print of two operands" "$TMP/rt2.core" "call of nurl_print, not in the program"
# A comparison handed a number where it reads text: refused, not read as a number.
printf 'fn\tmain\ti64\t0\t1\tp.nu\t0\t\nv\t0\t1\t1\t0\t1\t-1\tx\ti64\nscope\nlet 0 use c\neval call nurl_str_eq 2 v0 c\nret c\nend\nendfn\nversion\t7\n' > "$TMP/rt3.core"
expect_unsupported "nurl_str_eq of a number" "$TMP/rt3.core" "nurl_str_eq of a .int"
# A function of the program's own named like a library call (a program that
# does not import the library's module may define one): the translation
# tells a library call by its callee's name, so the program is refused
# whole, as C.Elab refuses it; never is such a call read as the library's.
printf '@ nurl_str_to_int s x → i { ^ 7 }\n\n@ main → i {\n    ^ ( nurl_str_to_int `12` )\n}\n' > "$TMP/own.nu"
"$NURLC" --emit-core "$TMP/own.nu" > "$TMP/own.core" 2> /dev/null || bad "own: nurlc --emit-core"
expect_unsupported "a program's own nurl_str_to_int" "$TMP/own.core" "a function of the program named like the library call nurl_str_to_int"
printf '@ string_len i q → i { ^ + q 1 }\n\n@ main → i {\n    : i k 3\n    ^ ( string_len k )\n}\n' > "$TMP/own2.nu"
"$NURLC" --emit-core "$TMP/own2.nu" > "$TMP/own2.core" 2> /dev/null || bad "own2: nurlc --emit-core"
expect_unsupported "a program's own string_len" "$TMP/own2.core" "a function of the program named like the library call string_len"
# (defined and never called: refused too, as C.Elab's `names.any intrinsicName`)
printf '@ vec_push__mine i q → i { ^ + q 1 }\n\n@ main → i {\n    ^ 0\n}\n' > "$TMP/own3.nu"
"$NURLC" --emit-core "$TMP/own3.nu" > "$TMP/own3.core" 2> /dev/null || bad "own3: nurlc --emit-core"
expect_unsupported "a program's own vec_push__mine, never called" "$TMP/own3.core" "a function of the program named like the library call vec_push__mine"

echo "== 1a2. the host's canvas and audio calls (AGORA-1187)"
# The host's calls are the reads they make: a number read, an untracked
# number answered; canvas_open a panic or nothing, then a fresh Vec;
# canvas_present the read of the Vec it is lent.
cat > "$TMP/host.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`
$ `stdlib/ext/audio.nu`
@ main → i {
    : ( Vec i ) fb ( canvas_open 4 3 )
    : i mx ( canvas_mouse_x )
    ( canvas_sleep mx )
    ? ( audio_is_silent 5 ) { ( canvas_close ) } {}
    ( canvas_present fb )
    ^ 0
}
NU
"$NURLC" --emit-core "$TMP/host.nu" > "$TMP/host.core" 2> /dev/null || bad "host: nurlc --emit-core"
rc=$(tl "$TMP/host.core")
if [ "$rc" = 0 ] && grep -q '(\.seq (\.ite \.any \.skip \.panic) (\.letv [0-9]* (\.new \.int)' "$TMP/out" \
    && grep -q '(\.expr \.any)' "$TMP/out" && grep -q '(\.expr (\.len ' "$TMP/out"; then
    ok "a program that opens a window, sleeps and presents translates, main whole"
else bad "a program that opens a window, sleeps and presents translates (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
# Another operand count: no construct, refused.
awk '/^fn\tmain\t/{m=1} m && /^eval call canvas_sleep 1 / && !d {print "eval call canvas_sleep 2 " $5 " " $5; d=1; next} {print}' \
    "$TMP/host.core" > "$TMP/host2.core"
expect_unsupported "canvas_sleep of two operands" "$TMP/host2.core" "call of canvas_sleep, not in the program"
awk '/^fn\tmain\t/{m=1} m && /^let [0-9]* call canvas_open 2 / && !d {$5 = "1"; NF = 6; print; d=1; next} {print}' \
    "$TMP/host.core" > "$TMP/host3.core"
expect_unsupported "canvas_open of one operand" "$TMP/host3.core" "call of canvas_open, not in the program"

echo "== 1a2b. the host by number (stdlib/std/hostio.nu, AGORA-1615)"
# A call's numbers are read, a text's or a Vec's length is read, a Vec the
# host writes over is changed through a borrow, its length as it was; the
# answer is an untracked number.
cat > "$TMP/hio.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`
@ step i sk ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers → i {
    : i n ( host_udp_recv sk buf 512 lens peers )
    ^ ? > n 0 ( host_udp_reply sk buf lens ) 0
}
@ main → i {
    : ( Vec u ) buf ( vec_new [u] )
    : ( Vec i ) lens ( vec_new [i] )
    : ( Vec u ) peers ( vec_new [u] )
    : i sk ( host_udp_open `127.0.0.1` 0 F )
    ^ ( step sk buf lens peers )
}
NU
"$NURLC" --emit-core "$TMP/hio.nu" > "$TMP/hio.core" 2> /dev/null || bad "hio: nurlc --emit-core"
rc=$(tl "$TMP/hio.core")
if [ "$rc" = 0 ] && [ "$(grep -o '(\.edit false [0-9]* (\.set \.any [0-9]*))' "$TMP/out" | wc -l)" = 3 ] \
    && [ "$(grep -o '(\.expr (\.len ' "$TMP/out" | wc -l)" = 2 ]; then
    ok "a batch received is three Vecs changed through borrows, one answered two lengths read"
else bad "a batch received is three Vecs changed through borrows, one answered two lengths read (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
awk '/^fn\tstep\t/{m=1} m && /call host_udp_recv 5 / && !d {sub(/host_udp_recv 5 /, "host_udp_recv 4 "); NF = NF - 1; print; d=1; next} {print}' \
    "$TMP/hio.core" > "$TMP/hio2.core"
expect_unsupported "host_udp_recv of four operands" "$TMP/hio2.core" "call of host_udp_recv, not in the program"
sed 's/call host_udp_reply 3 /call host_udp_send 3 /' "$TMP/hio.core" > "$TMP/hio3.core"
expect_unsupported "a host call that is none of the module's" "$TMP/hio3.core" "call of host_udp_send, not in the program"

echo "== 1a3. data enums (AGORA-1187)"
# A data enum is its variants' payloads in sums nested to the right: a
# literal `inl`/`inr`, a match `isl` down the chain, a payload lent
# (`getl`/`getr`). One holding itself under a Vec is `mus`, its literal
# rolled in by `fold`.
"$NURLC" --emit-core tools/ncore/elab/enum_variants_matched_with_a_default.nu > "$TMP/en.core" || { echo "FAIL: nurlc"; exit 1; }
rc=$(tl "$TMP/en.core")
if [ "$rc" = 0 ] && grep -q '(.isl ' "$TMP/out" && grep -q '\.getl ' "$TMP/out" && grep -q '\.inr ' "$TMP/out"; then
    ok "a data enum's literals, match and payloads translate"
else bad "a data enum's literals, match and payloads translate (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
awk '/^fn\tweight\t/{m=1} m && /^arm Text$/ && !d {print "arm Nope"; d=1; next} {print}' "$TMP/en.core" > "$TMP/en2.core"
grep -qx 'arm Nope' "$TMP/en2.core" || bad "the arm edit applied"
expect_unsupported "a match arm of no variant" "$TMP/en2.core" "a match arm Nope of no variant"
# (AGORA-1187) A payload of two values of one type: field 0 is the `fst`
# of the variant's projection under its tag test, field 1 the `snd`, and
# the body reads each where nurlc reads it (`a` first): a lowerer that
# swapped them would still type-check, so the projections are asserted.
cat > "$TMP/two.nu" <<'NU'
$ `stdlib/core/string.nu`

: | P {
    Two String String
    Zero
}

@ f P p → i {
    ^ ?? p {
        Two a b → - ( string_len a ) ( string_len b )
        Zero → 0
    }
}

@ main → i {
    : P x @ P { Two ( string_from `seven` ) ( string_from `two` ) }
    ^ ( f x )
}
NU
"$NURLC" --emit-core "$TMP/two.nu" > "$TMP/two.core" 2> /dev/null || bad "two: nurlc --emit-core"
rc=$(tl "$TMP/two.core")
if [ "$rc" != 0 ]; then
    bad "a payload of two Strings translates (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3
elif ! command -v python3 > /dev/null; then
    echo "  SKIP  a payload of two Strings: the projections' order (no python3)"
elif python3 - "$TMP/out" <<'EOF2'
import re, sys
t = open(sys.argv[1]).read()
f = t[t.index("def fn0 "):t.index("def fn1 ")]
a = re.search(r"\(\.ite \(\.isl 0\) \(\.letv (\d+) \(\.getl 0\) \(\.letv (\d+) \(\.fst \1\)", f)
b = re.search(r"\(\.letv (\d+) \(\.getl 0\) \(\.letv (\d+) \(\.snd \1\)", f)
ok = a and b and a.group(2) != b.group(2) and f.index("(.len %s)" % a.group(2)) < f.index("(.len %s)" % b.group(2))
sys.exit(0 if ok else 1)
EOF2
then ok "a payload of two Strings: field 0 is the fst and field 1 the snd of its variant's projection, read in order"
else bad "a payload of two Strings: field 0 is the fst and field 1 the snd"; fi
# ...and a statement that names the matched value between two payload
# reads of its arm (raw IR: nurlc binds an arm's payloads first) refuses
# the second, which a write there could leave reading another variant
# (C.Elab's payloadFresh refuses it alike).
awk '/^fn\tf\t/{m=1} m && /^let 2 payload v0 Two 0$/ && !x {print; print "eval call string_len 1 v0"; x=1; next} {print}' "$TMP/two.core" > "$TMP/two2.core"
grep -qx 'eval call string_len 1 v0' "$TMP/two2.core" || bad "the payload-freshness edit applied"
expect_unsupported "a payload read after its arm named the matched value" "$TMP/two2.core" "a payload read after its arm named the matched value"
# ...named as `v00` too, which reads as variable 0 (CodeRabbit on
# github#2741)
sed 's/^eval call string_len 1 v0$/eval call string_len 1 v00/' "$TMP/two2.core" > "$TMP/two3.core"
grep -qx 'eval call string_len 1 v00' "$TMP/two3.core" || bad "the v00 edit applied"
expect_unsupported "a payload read after its arm named the matched value as v00" "$TMP/two3.core" "a payload read after its arm named the matched value"
cat > "$TMP/tree.nu" <<'NU'
$ `stdlib/core/vec.nu`

: | Tree {
    Leaf i
    Node ( Vec Tree )
    Nil
}

@ width Tree t → i {
    ^ ?? t {
        Leaf x → 1
        Node ks → ( vec_len [Tree] ks )
        Nil → 0
    }
}

@ main → i {
    : ( Vec Tree ) ks ( vec_new [Tree] )
    ( vec_push [Tree] ks @ Tree { Leaf 3 } )
    : Tree t @ Tree { Node ks }
    ^ - ( width t ) 1
}
NU
"$NURLC" --emit-core "$TMP/tree.nu" > "$TMP/tree.core" 2> /dev/null || bad "tree: nurlc --emit-core"
rc=$(tl "$TMP/tree.core")
if [ "$rc" = 0 ] && grep -q '(.mus ' "$TMP/out" && grep -q '\.fold ' "$TMP/out"; then
    ok "a recursive enum is mus, its literal folded"
else bad "a recursive enum is mus, its literal folded (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi

echo "== 1b. threads (A3)"
# A program that spawns (`thread_spawn_owned`) is translated for A3: the
# closure of class `send`, a spawn wrapper, `def spawns`, the claim
# certOK3B. One that spawns nothing is translated as before.
cat > "$TMP/th1.nu" <<'NU'
$ `stdlib/std/thread.nu`
@ main → i {
    : i n 41
    : ( @ v ) body \ → v { : i m + n 1 }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
NU
cat > "$TMP/th2.nu" <<'NU'
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
@ main → i {
    : ( Channel i ) ch ( chan_new [i] )
    : ( Channel i ) tx ( Channel_share [i] ch )
    : ( @ v ) body \ → v { ( chan_send [i] tx 41 ) }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    : i j ?? r { T t → ( thread_join t ) F _ → 1 }
    : ?i got ( chan_recv [i] ch )
    ^ ?? got { T v → + v j F → 0 }
}
NU
# The alias form moves the handle (nurlc: one owner); it is no share.
cat > "$TMP/th2b.nu" <<'NU'
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
@ main → i {
    : ( Channel i ) ch ( chan_new [i] )
    : ( Channel i ) tx ch
    : ( @ v ) body \ → v { ( chan_send [i] tx 41 ) }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
NU
cat > "$TMP/th3.nu" <<'NU'
$ `stdlib/std/thread.nu`
$ `stdlib/core/string.nu`
@ main → i {
    : String s ( string_from `abc` )
    : ( @ v ) body \ → v { : i k ( string_len s ) }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    : i n ( string_len s )
    ^ ?? r { T t → ( thread_join t ) F _ → n }
}
NU
for k in th1 th2 th3; do "$NURLC" --emit-core "$TMP/$k.nu" > "$TMP/$k.core" 2> /dev/null || bad "$k: nurlc --emit-core"; done
for k in th1 th2; do
    rc=$(tl "$TMP/$k.core")
    if [ "$rc" = 0 ] && head -1 "$TMP/out" | grep -qx 'import C.Cert3' && grep -q '^def spawns : List Nat := \[[0-9]' "$TMP/out" \
        && grep -q 'params := \[(.sink, (.fn \[[0-9]*\] .send))\]' "$TMP/out" && grep -q '(.letcall [0-9]* [0-9]* \[[0-9]*\] ' "$TMP/out" \
        && grep -qx '#eval certOK3B P spawns entry 1' "$TMP/out" && ! grep -q '@W' "$TMP/out"; then ok "$k: a spawn translates for A3 (wrapper, send class, spawns)"
    else bad "$k: a spawn translates for A3 (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
done
grep -q '(.lockClone ' "$TMP/out" && ok "th2: Channel_share is a new share (lockClone)" || bad "th2: Channel_share is a new share (lockClone)"
"$NURLC" --emit-core "$TMP/th2b.nu" > "$TMP/th2b.core" 2> /dev/null || bad "th2b: nurlc --emit-core"
"$CERT" translate "$TMP/th2b.core" > "$TMP/th2b.out" 2> "$TMP/th2b.err"; rc=$?
if [ "$rc" = 0 ] && grep -q '^def spawns : List Nat := ' "$TMP/th2b.out" && head -1 "$TMP/th2b.out" | grep -qx 'import C.Cert3' \
    && ! grep -q '(.lockClone ' "$TMP/th2b.out"; then ok "th2b: a channel bound from another binding moves (no lockClone)"
else bad "th2b: a channel bound from another binding moves (exit $rc; an A3 term with no lockClone expected)"; sed 's/^/        /' "$TMP/th2b.err" | head -3; fi
expect_unsupported "a spawned closure capturing a String by name" "$TMP/th3.core" "__closure_1: a spawned closure capturing s by name"
# thread_spawn_owned copies the closure's environment; the translation moves
# the closure into the spawn wrapper: only a closure whose one use is the
# spawn is translated.
cat > "$TMP/th4.nu" <<'NU'
$ `stdlib/std/thread.nu`
@ main → i {
    : i n 41
    : ( @ v ) body \ → v { : i m + n 1 }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    ( body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
NU
cat > "$TMP/th5.nu" <<'NU'
$ `stdlib/std/thread.nu`
@ main → i {
    : i n 41
    : ( @ v ) body \ → v { : i m + n 1 }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    : !Thread ThreadErr r2 ( thread_spawn_owned body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
NU
cat > "$TMP/th6.nu" <<'NU'
$ `stdlib/std/thread.nu`
@ run ( @ v ) f → v { ( f ) }
@ main → i {
    : i n 41
    : ( @ v ) body \ → v { : i m + n 1 }
    ( run body )
    : !Thread ThreadErr r ( thread_spawn_owned body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
NU
for k in th4 th5 th6; do "$NURLC" --emit-core "$TMP/$k.nu" > "$TMP/$k.core" 2> /dev/null || bad "$k: nurlc --emit-core"; done
expect_unsupported "a spawned closure called after its spawn" "$TMP/th4.core" "main: a spawned closure used again after its spawn (thread_spawn_owned copies the environment; the copy is not translated yet)"
expect_unsupported "a closure spawned twice" "$TMP/th5.core" "main: a spawned closure used again after its spawn"
expect_unsupported "a spawned closure passed to a helper" "$TMP/th6.core" "main: a spawned closure passed to a function that takes the ordinary closure type"
# A type is written out in full; this one has 8^10 parts.
"$NURLC" --emit-core compiler/tests/held_roomless_wide_deep_type_answers_once.nu > "$TMP/wide.core"
expect_unsupported "a type too large to write out" "$TMP/wide.core" "type %Vec__L4: too large to write out"
# (AGORA-2240) Enums of enums, eight variants at each of nine levels: 8^9 parts,
# and each was walked for every variable of the type, which took hours.
{ echo '$ `stdlib/core/string.nu`'; echo ': | E0 { A0 String B0 i }'
  for k in 1 2 3 4 5 6 7 8 9; do
      printf ': | E%s {' "$k"; for j in 0 1 2 3 4 5 6 7; do printf ' V%sx%s E%s' "$k" "$j" "$((k - 1))"; done; echo ' }'; done
  echo ': H { E9 tree String text }'
  echo '@ grow H h → i { ^ ( string_len . h text ) }'
  echo '@ main → i { ^ 0 }'; } > "$TMP/deep.nu"
"$NURLC" --emit-core "$TMP/deep.nu" > "$TMP/deep.core" 2> /dev/null || bad "deep: nurlc --emit-core"
expect_unsupported "enums of enums, nine levels: too large to write out, and said at once" "$TMP/deep.core" "type %E6: too large to write out"
# Only operands count as a use: a callee and a field named like the spawned
# closure's variable (`v2` here) are not one, and the program translates.
cat > "$TMP/th7.nu" <<'NU'
$ `stdlib/std/thread.nu`
: P { i v2 i w }
@ v2 → i { ^ 1 }
@ main → i {
    : i n 41
    : ( @ v ) body \ → v { : i m + n 1 }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    : P q @ P { 1 2 }
    : i a . q v2
    : i b ( v2 )
    ^ ?? r { T t → + ( thread_join t ) + a b F _ → 1 }
}
NU
"$NURLC" --emit-core "$TMP/th7.nu" > "$TMP/th7.core" 2> /dev/null || bad "th7: nurlc --emit-core"
if grep -q '^let 3 call thread_spawn_owned 1 v2$' "$TMP/th7.core" && grep -q '^eval call v2 0$' "$TMP/th7.core" && grep -q ' v[0-9]*/v2$' "$TMP/th7.core"; then
    rc=$(tl "$TMP/th7.core")
    if [ "$rc" = 0 ] && grep -q '^def spawns : List Nat := ' "$TMP/out"; then ok "th7: a callee and a field named like the spawned closure are no use of it"
    else bad "th7: a callee and a field named like the spawned closure are no use of it (exit $rc)"; sed 's/^/        /' "$TMP/err" | head -3; fi
else bad "th7: the core IR names the spawned closure v2, a callee v2 and a field v2 (nurlc's numbering changed: update the test)"; fi

echo "== 1c. words: the core IR as Lean data (AGORA-1029)"
if command -v python3 > /dev/null; then
    nw=0; wbad=0
    for f in tools/ncore/certify/*.nu; do
        k=$(basename "$f" .nu)
        "$NURLC" --emit-core "$f" > "$TMP/$k.wcore" 2> /dev/null || continue
        "$CERT" words "$TMP/$k.wcore" > "$TMP/$k.words"
        nw=$((nw + 1))
        # the words must be the line's split, header lines at tabs, statements
        # at whitespace, with a library function left out whole (a function
        # opened outside any other by a line whose first word is `fn` and
        # whose sixth starts with `stdlib/`, closed by `endfn`) when Lean's
        # reader reads its records (the `fn` line's fourth word a number,
        # each `v` line's id, kind (at most 3) and flags numbers and a sixth
        # word); else its `fn`, `v` and `endfn` lines kept, and, where the
        # program's own functions call it, its statements with a `call`
        # word; and a `sum` line
        # outside every function (more `endfn` than `fn` lines above it, an
        # `endfn` with none open not counted) left out when its name (its
        # second word) is none of the words of the kept lines but those
        # `sum` lines and the `prim` lines (one with no name is kept); a
        # `prim` line outside every function left out; a `ty` line outside
        # every function of a type named `%…` or `{ … }` left out unless a
        # printed line names it (below, `refs`). Each
        # word printed as its number: `nat_lit 0x1`, then its bytes, last to
        # first
        python3 - "$TMP/$k.wcore" "$TMP/$k.words" <<'EOF2' || wbad=$((wbad + 1))
import re, sys
t = open(sys.argv[1], "rb").read()
lines = [l for l in t.split(b"\n") if l.strip()]
rows = [l.split(b"\t") if l.startswith((b"fn\t", b"v\t", b"ty\t", b"sum\t")) else l.split()
        for l in lines]
nat = lambda w: w != b"" and all(48 <= c <= 57 for c in w)
var_ok = lambda r: len(r) > 5 and nat(r[1]) and nat(r[2]) and int(r[2]) <= 3 and nat(r[4])
records = lambda fn: [(r, False, l) for r, l in fn if r and r[0] in (b"fn", b"v", b"endfn")]
# (AGORA-1187) the names the program's own functions call: the word after
# each `call` of a statement of a function, opened at the top, whose file
# is not the standard library's (every line of it but its `v` lines, a
# header-shaped `sum` or `ty` line too, split as the row is); a library
# function of such a name keeps its records
called, own, d = set(), False, 0
for r in rows:
    w0 = r[0] if r else None
    if w0 == b"fn":
        own = d == 0 and not (len(r) > 5 and r[5].startswith(b"stdlib/"))
        d += 1
    elif w0 == b"endfn":
        if d > 0: d -= 1
        own = False
    elif own and w0 != b"v":
        after = False
        for w in r:
            if after: called.add(w); after = False
            else: after = w == b"call"
kept, in_fn, lib, depth = [], False, None, 0
for r, l in zip(rows, lines):
    w0 = r[0] if r else None
    top = depth == 0
    if w0 == b"fn": depth += 1
    elif w0 == b"endfn" and depth > 0: depth -= 1
    if lib is not None:
        if w0 == b"fn":
            kept += records(lib); lib = None
        else:
            lib.append((r, l))
            if w0 == b"endfn":
                ok = nat(lib[0][0][3]) and all(var_ok(x) for x, _ in lib if x[0] == b"v")
                if not ok: kept += records(lib)
                elif lib[0][0][1] in called:
                    # (a function a stub may stand for keeps its statements
                    # with a `call` word too: C.Elab's progOfS reads them)
                    kept += [(r, False, l) for r, l in lib
                             if r and (r[0] in (b"fn", b"v", b"endfn") or b"call" in r)]
                lib, in_fn = None, False
            continue
    if w0 == b"fn":
        if not in_fn and len(r) > 5 and r[5].startswith(b"stdlib/"):
            lib, in_fn = [(r, l)], True
            continue
        in_fn = True
    elif w0 == b"endfn":
        in_fn = False
    # a `line` statement inside a function whose operand is a line number
    # alone is left out (one naming anything else is kept: C.Elab's
    # `lineIds` reads it)
    if not top and w0 == b"line" and (len(r) == 1 or (len(r) == 2 and r[1].isdigit())): continue
    kept.append((r, top, l))
if lib is not None: kept += records(lib)
tsum = lambda r, top: top and r[0] == b"sum"
tprim = lambda r, top: top and r[0] == b"prim"
seen = {w for r, top, _ in kept if not tsum(r, top) and not tprim(r, top) for w in r}
sumout = lambda r, top: tsum(r, top) and len(r) >= 2 and r[1] not in seen
# a top-level `ty` line of a type named `%…` or `{ … }` is printed when a
# printed line names it: each run of name bytes ([A-Za-z0-9_.]) of the
# line, and each part of it between `__` or `.` (from the left), joined as
# spelled, with `%` before it; and each text from a `{` to the `}` that
# closes it; closed over the `ty` lines printed
def refs(l):
    out = set()
    for run in re.findall(rb"[A-Za-z0-9_.]+", l):
        ps = re.split(rb"(__|\.)", run); parts, seps = ps[0::2], ps[1::2]
        # (a run of more than 32 parts names `%*`: every type is kept)
        if len(parts) > 32: out.add(b"%*"); continue
        for i in range(len(parts)):
            acc = parts[i]; out.add(b"%" + acc)
            for j in range(i + 1, len(parts)):
                acc += seps[j - 1] + parts[j]; out.add(b"%" + acc)
    # (braces nested more than 32 deep name `%*`: every type is kept)
    d = m = 0
    for c in l:
        if c == 123: d += 1; m = max(m, d)
        elif c == 125: d = max(0, d - 1)
    if m > 32: out.add(b"%*"); return out
    for k in range(len(l)):
        if l[k] == 123:
            dd = 0
            for q in range(k, len(l)):
                dd += (l[q] == 123) - (l[q] == 125)
                if dd == 0: out.add(l[k:q + 1]); break
    return out
tyc0 = lambda r, top: top and r[0] == b"ty" and len(r) > 1 and r[1][:1] in (b"%", b"{")
# …and only one the kernel reads as it is: C.Elab's `tyOk`, drops of no `d`
# (`dOnlyOf`) and no `k` (a hooked handle); any other is printed as before
def natv(w): return int(w) if w.isdigit() else None
def fields_ok(rest):
    if len(rest) < 2 or rest[0] != b"F" or natv(rest[1]) is None: return False
    rest = rest[2 + 2 * natv(rest[1]):] if len(rest) >= 2 + 2 * natv(rest[1]) else None
    if rest is None: return False
    if rest == []: return True
    if len(rest) < 2 or rest[0] != b"V" or natv(rest[1]) is None: return False
    n, rest = natv(rest[1]), rest[2:]
    for _ in range(n):
        if len(rest) < 2 or natv(rest[1]) is None: return False
        k = natv(rest[1])
        if len(rest) < 2 + k: return False
        rest = rest[2 + k:]
    return rest == []
def quiet(r):
    if len(r) < 5 or r[0] != b"ty" or b"F" in r[1:5]: return False
    # a `%` name the reference scan reads whole only
    if r[1][:1] == b"%" and not re.fullmatch(rb"[A-Za-z0-9_.]+", r[1][1:]): return False
    # a `{ … }` name the scan reads whole: its first `{` closed by its last byte
    if r[1][:1] == b"{":
        d = 0
        for k, c in enumerate(r[1]):
            d += (c == 123) - (c == 125)
            if d < 0 or (d == 0 and k + 1 < len(r[1])): return False
        if d != 0: return False
    if b"d" in r[3] or b"k" in r[3]: return False
    rest = r[5:]
    if len(rest) >= 2 and rest[0] == b"A":
        k = natv(rest[1])
        if k is None or len(rest) < 2 + k or b"F" in rest[2:2 + k]: return False
        rest = rest[2 + k:]
    return fields_ok(rest)
tyc = lambda r, top: tyc0(r, top) and quiet(r)
# a top-level `ty` line of a plain scalar (no `%`, `{` or `*` in its name,
# `A 0 F 0 V 0`, drops with no `d` or `k`) is never printed, where it is
# the one top-level `ty` line of its name (the kernel reads a type off the
# last line of its name)
from collections import Counter
tyn = Counter(r[1] for r, top, _ in kept if top and r and r[0] == b"ty" and len(r) > 1)
tsc = lambda r, top: (top and r[0] == b"ty" and len(r) == 11 and r[1][:1] not in (b"%", b"{") and len(r[1]) > 0
    and tyn[r[1]] == 1
    and b"*" not in r[1] and b"F" not in r[1:5] and b"d" not in r[3] and b"k" not in r[3]
    and r[5:] == [b"A", b"0", b"F", b"0", b"V", b"0"])
reach = set()
for r, top, l in kept:
    if not tyc(r, top) and not tsc(r, top) and not tprim(r, top) and not sumout(r, top): reach |= refs(l)
named, grew = set(), True
while grew:
    grew = False
    for i, (r, top, l) in enumerate(kept):
        if tyc(r, top) and i not in named and r[1] in reach:
            named.add(i); new = refs(l) - reach
            if new: reach |= new; grew = True
if b"%*" in reach: named = set(range(len(kept)))
kept = [r for i, (r, top, _) in enumerate(kept)
        if not sumout(r, top) and not tprim(r, top) and not tsc(r, top) and not (tyc(r, top) and i not in named)]
num = lambda w: "nat_lit 0x1" + w[::-1].hex()
want = "def ir : C.Elab.IR := [" + ",".join("\n  [" + ", ".join(num(w) for w in r) + "]" for r in kept) + "]\n"
sys.exit(0 if open(sys.argv[2]).read() == want else 1)
EOF2
    done
    [ "$wbad" = 0 ] && ok "words of $nw certify programs are their lines' split as numbers, the library's functions, the prim lines, the line statements, the plain scalars' ty lines and the sum and ty lines nothing printed names left out" || bad "words: $wbad of $nw differ from the split"
else
    echo "  SKIP  words parity: no python3"
fi

# (AGORA-1187) words' reference scan stays linear on a kept `ty` line of
# 2000 unmatched closing braces, then 2000 nested pairs: the unmatched ones
# hide no nesting after them, the depth past 32 names `%*`, and every `ty`
# line is printed, the one no line names too (CodeRabbit on github#2741).
python3 -c "print('ty\\t%\\t1\\t0-----\\t' + '}' * 2000 + '{' * 2000 + 'i64' + '}' * 2000 + '\\tF\\t1\\tx\\ti64\\nty\\t%Unused\\t1\\t0-----\\t\\tF\\t1\\tx\\ti64\\nfn\\tmain\\ti64\\t0\\t1\\tp.nu\\t0\\t\\nv\\t0\\t1\\t1\\t0\\t1\\t-1\\tx\\t%\\nret c\\nendfn\\nversion\\t5', end='')" > "$TMP/br.core" 2> /dev/null
if [ -s "$TMP/br.core" ]; then
    timeout 30 "$CERT" words "$TMP/br.core" > "$TMP/br.words" 2> "$TMP/br.err"; rc=$?
    nr=$(grep -c '^  \[' "$TMP/br.words")
    if [ "$rc" = 0 ] && [ "$nr" = 7 ]; then ok "words: unmatched closing braces before deep nesting keep the scan bounded and every ty line printed"
    else bad "words: unmatched closing braces before deep nesting (exit $rc, $nr rows; want 0, 7)"; head -2 "$TMP/br.err"; fi
else echo "  SKIP  words: deep braces (no python3 to write the line)"; fi

# ...and a `ty` line of a `{ … }` name whose first `{` does not close at
# its end, `{ i1, %X{ }`, is kept: the scan takes a text from a `{` to the
# `}` closing it, so it could not recover that name from the line naming
# it, and leaving the line out would change what the kernel reads of the
# variable's type (CodeRabbit on github#2741).
printf 'ty\t%%%%X{\t1\t0-----\t\tF\t1\tx\ti64\nty\t{ i1, %%%%X{ }\t1\t0-----\t\tF\t0\tV\t2\tA\t1\t%%%%Vec__i64\tB\t0\nfn\tmain\ti64\t0\t1\tp.nu\t0\t\nv\t0\t1\t1\t0\t1\t-1\tx\t{ i1, %%%%X{ }\nlet 0 agg T 1 c\nret c\nendfn\nversion\t7\n' > "$TMP/bn.core"
"$CERT" words "$TMP/bn.core" > "$TMP/bn.words" 2> "$TMP/bn.err"; rc=$?
nr=$(grep -c '^  \[' "$TMP/bn.words")
if [ "$rc" = 0 ] && [ "$nr" = 8 ]; then ok "words: a ty line of a brace name the scan cannot read back is kept"
else bad "words: a ty line of a brace name the scan cannot read back is kept (exit $rc, $nr rows; want 0, 8)"; head -2 "$TMP/bn.err"; fi

# ...and a plain scalar's `ty` line is kept where an earlier `ty` line has
# its name: the kernel reads a type off the last line of its name, so
# leaving it out would read the earlier one's variants (CodeRabbit on
# github#2741).
printf 'ty\ti64\t1\t0-----\t\tF\t0\tV\t2\tT\t1\t%%%%Vec__i64\tF\t0\nty\ti64\t1\t0-----\t\tA\t0\tF\t0\tV\t0\nfn\tmain\ti64\t0\t1\tp.nu\t0\t\nv\t0\t1\t1\t0\t1\t-1\tx\ti64\nlet 0 agg - 1 c\nret v0\nendfn\nversion\t7\n' > "$TMP/sd.core"
"$CERT" words "$TMP/sd.core" > "$TMP/sd.words" 2> "$TMP/sd.err"; rc=$?
nr=$(grep -c '^  \[' "$TMP/sd.words")
if [ "$rc" = 0 ] && [ "$nr" = 8 ]; then ok "words: a plain scalar's ty line after another ty line of its name is kept"
else bad "words: a plain scalar's ty line after another ty line of its name is kept (exit $rc, $nr rows; want 0, 8)"; head -2 "$TMP/sd.err"; fi

# (AGORA-1187) A line the reader splits at tabs is a statement inside a
# function too, and `C.Elab.callNames` reads its `call` words: a library
# function a stub may stand for keeps its `sum\tcall\tmain` (`progOfS`
# leaves out a library function that calls the program), and a
# `sum\tcall\tL` of the program's own function makes `L` called, so its
# records and `call` statements are printed (CodeRabbit on github#2741).
printf 'fn\tmain\ti64\t0\t1\tp.nu\t0\t\neval call L 0\nret c\nendfn\nfn\tL\ti64\t0\t1\tstdlib/x.nu\t0\t\nsum\tcall\tmain\nret c\nendfn\nversion\t7\n' > "$TMP/hc1.core"
printf 'fn\tmain\ti64\t0\t1\tp.nu\t0\t\nsum\tcall\tL\nret c\nendfn\nfn\tL\ti64\t0\t1\tstdlib/x.nu\t0\t\neval call foo 0\nret c\nendfn\nversion\t7\n' > "$TMP/hc2.core"
for k in hc1 hc2; do
    "$CERT" words "$TMP/$k.core" > "$TMP/$k.words" 2> "$TMP/$k.err"; rc=$?
    nr=$(grep -c '^  \[' "$TMP/$k.words")
    if [ "$rc" = 0 ] && [ "$nr" = 8 ]; then ok "words: $k: a header-shaped call statement is read as Lean's reader reads it"
    else bad "words: $k: a header-shaped call statement is read as Lean's reader reads it (exit $rc, $nr rows; want 0, 8)"; head -2 "$TMP/$k.err"; fi
done

echo "== 1d. a long body and deep blocks: the walk keeps its own stack (AGORA-1049)"
# One function of 3000 statements, then an `if … else` chain 330 deep (its
# core IR's blocks nest 661 deep): a term as long as its body and as deep as
# its blocks. The walk is one loop over frames of its own, so the native
# stack it needs does not grow with either: it runs in 1 MB, the main
# thread's stack on Windows (the limit is set where the shell can set it).
# Walked by recursion, this program overflowed even 8 MB.
awk -v n=3000 -v d=330 'BEGIN {
    print "@ main → i {"; print "    : ~ i x 0"
    for (k = 0; k < n; k++) print "    = x + x 1"
    s = ""; for (k = 0; k < d; k++) s = s "? == x " k " { = x " k + 1 " } { "
    s = s "= x 0"; for (k = 0; k < d; k++) s = s " }"
    print "    " s; print "    ^ x"; print "}" }' > "$TMP/long.nu"
"$NURLC" --emit-core "$TMP/long.nu" > "$TMP/long.core" 2> /dev/null || bad "long: nurlc --emit-core"
ldepth=$(awk '$1 == "if" || $1 == "scope" { d++; if (d > m) m = d } $1 == "end" { d-- } END { print m + 0 }' "$TMP/long.core")
# (the cap only where the shell can set it: elsewhere the run is the
# inherited stack's, and the capped check is reported as skipped)
lcap=0; ( ulimit -s 1024 ) 2> /dev/null && lcap=1
rc=$( (if [ "$lcap" = 1 ]; then ulimit -s 1024; fi; "$CERT" translate "$TMP/long.core" > "$TMP/out" 2> "$TMP/err"; echo $?) )
nite=$(grep -o '(\.ite ' "$TMP/out" | wc -l | tr -d ' ')
nasg=$(grep -o '(\.assign 1 ' "$TMP/out" | wc -l | tr -d ' ')
lstack="a 1 MB stack"; [ "$lcap" = 1 ] || lstack="the inherited stack"
if [ "$rc" = 0 ] && [ "$ldepth" -ge 600 ] && grep -q '^def P : Prog := \[fn0\]$' "$TMP/out" && [ "$nite" = 330 ] && [ "$nasg" = 3331 ]; then
    ok "a body of 3000 statements and blocks $ldepth deep translates in $lstack, every statement in its term"
else bad "a long, deep body in $lstack (exit $rc, blocks $ldepth deep, $nite ite, $nasg assignments)"; sed 's/^/        /' "$TMP/err" | head -3; fi
[ "$lcap" = 1 ] || echo "  SKIP  the 1 MB cap: this shell cannot set ulimit -s"

echo "== 1e. a variable's number may have as many digits as fit (AGORA-2073)"
# long PREFIX CORE: the core IR, with PREFIX and three digits as the number of each variable that is no parameter.
long() {
    awk -v pre="$1" 'function big(d) { return d + 0 < np ? d : pre sprintf("%03d", d) }
        BEGIN { FS = OFS = "\t" }
        /^fn\t/ { np = $4 }
        /^v\t/ { $2 = big($2) }
        # (a statement: the columns of an IR line stand behind its kind; a literal has its type behind a tab)
        $1 !~ /^(fn|v|sum|ty|virt|init|version|endfn)$/ {
            n = split($0, w, / /); own = 1
            for (j = 1; j <= n; j++) {
                if (w[j] == "::") own = 0
                if (own && match(w[j], /^v[0-9]+/)) w[j] = "v" big(substr(w[j], 2, RLENGTH - 1)) substr(w[j], RLENGTH + 1)
                else if (j == 2 && w[1] ~ /^(let|drop|foreach)$/ && w[j] ~ /^[0-9]+$/) w[j] = big(w[j])
            }
            $0 = w[1]; for (j = 2; j <= n; j++) $0 = $0 " " w[j]
        }
        { print }' "$2"
}
# One of 18 digits and the same with a zero more give the same term, but for that zero.
same=0 differ="" refused=""
for f in tools/ncore/certify/*.nu; do
    "$NURLC" --emit-core "$f" > "$TMP/p.core" 2> /dev/null || continue
    [ "$(tl "$TMP/p.core")" = 0 ] || continue
    long 100000000000000 "$TMP/p.core" > "$TMP/18.core"
    long 1000000000000000 "$TMP/p.core" > "$TMP/19.core"
    [ "$(tl "$TMP/18.core")" = 0 ] || { refused="$refused $(basename "$f")"; continue; }
    mv "$TMP/out" "$TMP/18.out"
    if [ "$(tl "$TMP/19.core")" = 0 ] && sed 's/1000000000000000\([0-9][0-9][0-9]\)/100000000000000\1/g' "$TMP/out" | cmp -s - "$TMP/18.out"; then same=$((same + 1))
    else differ="$differ $(basename "$f")"; fi
done
if [ "$same" -ge 50 ] && [ -z "$differ$refused" ]; then ok "$same programs: the terms of 18 and of 19 digits are one"
else bad "$same programs of one term with 18 digits and with 19; not$differ; refused with 18:${refused:- none}"; fi

echo "== 2. what a longer function costs"
if out=$(NURLC="$NURLC" packages/nurl-cert/tests/scaling.sh "$CERT" 2>&1); then
    case "$out" in *skipped*) echo "  SKIP  $out" ;; *) ok "$(tail -1 <<< "$out")" ;; esac
else bad "scaling.sh"; grep -v '^ok ' <<< "$out" | sed 's/^/        /'; fi

echo
echo "translate: $pass passed, $fail failed"
[ "$fail" = 0 ]
