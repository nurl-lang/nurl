#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  nurl-cert end-to-end tests (AGORA-1019).
#
#  Run from anywhere in a checkout:  packages/nurl-cert/tests/nurl-cert_test.sh
#  Needs: build/nurlc, Lean's lean (and lake) on PATH, formal/ built (lake build C.Cert C.Cert3 C.Elab C.Complete C.Complete3 C.Caps C.Caps3).
#  Env:   NURL_CERT  a built nurl-cert (default: build it into build/)
#         JOBS       parallel certify runs (default: nproc)
#         CERT_PART  A, B or C: that part of the sections only (default: all
#                    of them). A: the certify programs and every section that
#                    reads their bundles. B: what a run can enter (3e). C: the
#                    rest. B and C may run at once in one checkout, A beside
#                    neither: 3k changes a file of formal/.
#
#  1. The certify programs (tools/ncore/certify/*.nu): each one whose name
#     does not end in _refused gets a bundle whose M.safe and M.leak are
#     `proved` under the kernel profile (a thread_* one M.race too, from
#     A3's claim), and that bundle verifies; each
#     *_refused one is refused (exit 3), its bundle has no Claims.lean and
#     no claim above `open`, and it verifies as such. Exactly the programs
#     in C.Elab's subset get Elab.lean (the kernel builds their term,
#     Cert.elab); the rest none.
#  1b. The one Lean file certify and verify check agrees with the module
#     way (Program.olean, then Claims.lean and Elab.lean) on three bundles;
#     a candidate whose Elab.lean part fails is accepted without Elab.lean.
#  2. Tampering: a fresh bundle verifies, and `verify` fails, naming the
#     check, on each of: one source byte changed; a claim's status edited
#     in the manifest; a theorem's statement weakened in Claims.lean;
#     `sorry` put in Claims.lean, or an axiom added to Program.lean; the
#     wrong binary given. Then the term checked by the kernel (a bundle with
#     Elab.lean): another scalar program's Program.lean swapped in with its
#     hash updated fails a plain verify, on Cert.elab; so do Elab.lean
#     deleted, its words edited and its theorem edited; a bundle downgraded
#     honestly (Elab.lean removed, its hash dropped, and the kernel's rows,
#     core-ir-words and the encodings', the translator's translation row
#     again, in the ledger and the premises) verifies, as the weaker bundle
#     it is. And every word of a core IR is a string literal
#     Lean reads back as the word.
#  3. The fast profile: a bundle whose claims are `validated`, each with
#     its compiled-code axiom in `claims[].axioms`, verifies; the same
#     bundle with the lists cut at their first line does not.
#  3a. The axiom reader, case by case (AGORA-1070, tests/axioms_unit.nu): a
#     list Lean prints over several lines is read whole.
#  3d2. A spawned closure's capture given to a `sink` parameter
#     (AGORA-1368): accepted conditionally through the run-once environment
#     (option, `inout .replace`, `takeS`, `callcE`, a `send:take:`
#     interface), two in one closure too; one used after that is refused.
#  3e. N.cap (AGORA-1013): every accepted certify program proves which of
#     its functions a run can enter (Caps.lean, Cert.n_cap), every refused
#     one leaves it open; seeded programs get exactly the classes their
#     reachable calls have (a print in main, behind a closure, in a
#     destructor, in a spawned thread; none from a function nothing calls);
#     a file writer and a network client, whose library calls return a
#     result, certify conditionally with exactly the classes they reach;
#     a foreign call through a `dyn` method and one in a global's initializer,
#     not translated yet, fail closed (unsupported, N.cap open);
#     and verify fails on each of: the list, the capability table, a class,
#     a sentence or the status edited.
#  3f. A package with dependencies (AGORA-1032): certified from its root,
#     whose deps/ holds its dependency and which has no stdlib/, it gets a
#     bundle that names every file relative to the root (src/main.nu,
#     deps/greet/…, stdlib/…) and holds no path of the machine; the same
#     package in another directory gives the same manifest, core IR and term
#     byte for byte; the bundle verifies (--root, from the other copy, and
#     --rebuild from another directory); a program outside its root, an
#     import that climbs out of it and a root holding a stdlib/ of its own
#     certify nothing, nor does a --binary whose file name is not plain;
#     two files under one name (through a symlink) stop nurlc; `--root .`
#     and `./src/main.nu` give the same bundle; a manifest naming a
#     machine's path, or an empty one, does not verify, nor does a claim's
#     reason that names one (AGORA-1069); and the core IR of a program is the
#     same bytes from two working directories.
#  3j. formal/'s build is its sources' (AGORA-1069): with a source changed
#     after the build and no rebuild, certify builds it again before Lean
#     reads it, and proves nothing on a build lake cannot make; that
#     bundle's reasons name no machine's path; the source put back, a fresh
#     bundle verifies.
#  3u. What no run enters is no part of the term (AGORA-1870): it is named in
#     the coverage (`unreached`) and nowhere else; a status that says
#     otherwise does not verify; a term whose program calls a function left
#     out is not made; and what only a hook, a `% Drop`, a `dyn` impl, a held
#     closure, a global's make or a library generic reaches is kept.
#  3v. A function with no term (AGORA-1644), one that can be neither
#     translated nor assumed: main is an open stub, the claims are over every
#     completion that holds it, and what it does is still in N.cap; so with
#     threads and a global; a fault in a checked function is refused all the
#     same, and a bundle that hides what was left out does not verify.
#  5y. The verdict, a refusal and Cert.elab in parts (AGORA-1632, AGORA-2106, tests/parts_unit.nu):
#     small bundles of every form, stated as a large program's are, prove
#     what they prove whole; a term that differs from the words' in one
#     function is not proved, whichever function it is.
# ============================================================
set -u
# (python reads and writes UTF-8 whatever the host's own encoding is)
export PYTHONUTF8=1
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="$ROOT/build/nurlc"
# Windows (Git Bash): the driver is nurl.bat and a program is <name>.exe
# (AGORA-1031); elsewhere nurl.sh and <name>.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WIN=1; EXE=.exe ;; *) WIN=0; EXE= ;; esac
# build_prog SRC OUT [driver options…]: OUT$EXE, built by the repository's driver.
build_prog() {
    src="$1"; dst="$2"; shift 2
    if [ "$WIN" = 1 ]; then cmd //c "$(cygpath -w "$ROOT/nurl.bat")" "$@" "$(cygpath -w "$src")" "$(cygpath -w "$dst")"
    else "$ROOT/nurl.sh" "$@" "$src" "$dst"; fi
}
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
# (under the checkout, the root every certify here runs from: a bundle names
# its files relative to the program's root, and a file outside it certifies
# nothing, AGORA-1032)
mkdir -p "$ROOT/build"
TMP="$(mktemp -d "$ROOT/build/nurl-cert-test.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
case "${CERT_PART:=}" in ""|A|B|C) ;; *) echo "CERT_PART must be A, B or C (got '$CERT_PART')" >&2; exit 2 ;; esac
part() { [ -z "$CERT_PART" ] || [ "$CERT_PART" = "$1" ]; }
fail=0
pass=0
ok()  { pass=$((pass + 1)); echo "  ok    $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $1"; }

# fn_why CERT TEXT [FN]: a function of the bundle (FN, else any) is
# `unsupported`, with a reason that holds TEXT.
fn_why() {
    python3 - "$@" <<'EOFW'
import json, sys
m = json.load(open(sys.argv[1] + "/manifest.json"))
sys.exit(0 if any(f["status"] == "unsupported" and sys.argv[2] in f["reason"] and (len(sys.argv) < 4 or f["name"] == sys.argv[3])
                  for f in m["coverage"]["functions"]) else 1)
EOFW
}

if [ -n "${NURL_CERT:-}" ]; then
    CERT="$NURL_CERT"
else
    CERT="$ROOT/build/nurl-cert"
    ( cd packages/nurl-cert && build_prog src/main.nu "$CERT" -O0 ) > "$TMP/build.log" 2>&1 \
        || { cat "$TMP/build.log"; echo "FAIL: nurl-cert did not build"; exit 1; }
fi
command -v lake > /dev/null || { echo "FAIL: lake is not on PATH"; exit 1; }
C="$CERT"
CA=(--nurlc "$NURLC" --formal "$ROOT/formal")
export C TMP ROOT NURLC NURL_STDLIB   # (NURLC: what `verify --rebuild` compiles with)
NC="$TMP/ncap"; mkdir -p "$NC"   # (3e's bundles, and one of 3h)

if part A; then   # (to the next `if part`)
echo "== 1. the certify programs"
one() {
    f="$1"; n="$(basename "$f" .nu)"; d="$TMP/progs/$n"
    mkdir -p "$d"; cp "$f" "$d/$n.nu"
    "$C" certify "$d/$n.nu" "${CA[@]}" > "$d/certify.out" 2>&1; rc=$?
    "$C" verify "$d/$n.cert" --formal "$ROOT/formal" > "$d/verify.out" 2>&1; vrc=$?
    case "$n" in
        *_refused)
            if [ "$rc" = 3 ] && [ ! -e "$d/$n.cert/Claims.lean" ] && [ "$vrc" = 0 ] \
                && ! grep -q '"status": "proved"' "$d/$n.cert/manifest.json"; then
                echo "ok $n refused"
            else echo "FAIL $n: expected refused (certify rc $rc, verify rc $vrc)"; fi ;;
        *)
            race=ok
            case "$n" in thread_*) grep -q "M.race proved" "$d/certify.out" || race=missing ;; esac
            # (Cert.elab: the bundle has Elab.lean exactly when certify says the
            # kernel built the term, and its manifest records it)
            el=translator
            if [ -e "$d/$n.cert/Elab.lean" ]; then el=elab; fi
            elok=ok
            if [ "$el" = elab ]; then
                grep -q "term: Cert.elab" "$d/certify.out" && grep -q '"elab_lean"' "$d/$n.cert/manifest.json" || elok=bad
            else
                grep -q "term: the translator's" "$d/certify.out" && ! grep -q '"elab_lean"' "$d/$n.cert/manifest.json" || elok=bad
            fi
            if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe proved" "$d/certify.out" \
                && grep -q "M.leak proved" "$d/certify.out" && [ "$race" = ok ] && [ "$elok" = ok ]; then
                echo "ok $n accepted ($el)"
            else echo "FAIL $n: expected M.safe and M.leak proved (certify rc $rc, verify rc $vrc, term $el $elok)"; fi ;;
    esac
}
export -f one
export CA_NURLC="$NURLC"
ls tools/ncore/certify/*.nu | xargs -P "$JOBS" -I{} bash -c 'CA=(--nurlc "$CA_NURLC" --formal "$ROOT/formal"); one "$@"' _ {} > "$TMP/progs.txt"
while read -r line; do
    case "$line" in ok*) ok "${line#ok }" ;; *) bad "${line#FAIL }" ;; esac
done < <(sort "$TMP/progs.txt")
nprog=$(ls tools/ncore/certify/*.nu | wc -l)
[ "$(wc -l < "$TMP/progs.txt")" = "$nprog" ] || bad "every certify program reported ($(wc -l < "$TMP/progs.txt") of $nprog)"
# (AGORA-1187) A program the translator declines on purpose
# (tools/ncore/elab_parity.sh's EXPECT_EXCEPT): a closure that changes a
# capture its environment holds is stubbed, so the conditional term decides
# it. It stays refused, by the verified checker (C.certOK2BA false), and its
# refusal bundle verifies.
n=clo_pushes_under_a_view_of_its_capture_refused
line=$(one "tools/ncore/elab/$n.nu")
case "$line" in
    ok*) if grep -q 'C.certOK2BA is false' "$TMP/progs/$n/certify.out"; then ok "$n refused by the conditional term"
         else bad "$n: refused, but not by C.certOK2BA"; fi ;;
    *) bad "${line#FAIL }" ;;
esac
# Exactly the certify programs in C.Elab's subset (tools/ncore/elab_parity.sh's
# EXPECT_CERTIFY) get the kernel's term. A program in it that loses its
# Elab.lean fails here: so does a stale constructor list in claims.nu
# (ELAB_CTORS), which would skip Lean on it. One that gains it fails too,
# until it is added here and there.
# (the accepted ones among EXPECT_CERTIFY: a refused program gets no Elab.lean)
have_elab=$(sed -n 's/^ok \(.*\) accepted (elab)$/\1/p' "$TMP/progs.txt" | sort | tr '\n' ' ')
want_elab=$(printf '%s\n' cursor_over_a_vec int_recursion_early_return joins_each_freeing_a_different_vec \
    loop_with_continue_and_break loop_left_by_a_return_alone text_of_its_own_or_a_literal text_of_its_own_or_out_of_a_parameter text_out_of_a_parameter number_stored_beside_a_viewed_field struct_captured_and_copied_into_a_literal simd_vectors borrow_or_a_value_of_its_own borrow_or_a_value_handed_on borrow_or_a_value_given_in_a_loop borrow_or_a_value_out_of_two_joins moved_on_one_branch_only owner_moved_only_on_an_early_return_from_a_loop \
    owners_rotated_in_a_loop raw_string_given_to_a_sink raw_strings_literal_and_fresh \
    temporary_dropped_in_an_if_arm vec_elements_read_between_pushes vec_push_len while_loop_summing \
    view_taken_after_the_pushes vec_cleared_then_pushed vec_reserved_then_pushed foreach_summing_a_vec \
    vec_numbers_stored_by_index vec_of_options vec_of_options_read vec_of_enums_matched vec_put_of_an_owner element_handed_back element_or_a_value_handed_back element_looked_up_then_its_vec_grown \
    copies_of_every_kind copy_outlives_its_source bytes_of_lent_text loop_element_kept name_for_a_field field_read_while_another_changes field_read_while_a_call_changes_another name_for_a_field_handed_on_in_a_loop name_for_a_field_beside_a_changed_one text_appended_to_a_matched_payload fields_of_numbers_copied \
    payload_pushed_into_where_it_is_matched pushed_through_a_cursor \
    slice_handed_back_joined_and_taken_over slice_written_through_a_parameter loop_with_an_arm_for_each_kind_changing_a_reader bool_matched_by_its_two_values \
    payload_taken_over_by_the_call_it_is_handed_to payload_handed_back_or_up_by_its_arm \
    closure_reads_a_borrowed_parameter numbers_taken_inout fields_pushed_into_and_read_out elements_of_a_fields_vec_read arc_payload_read cursor_over_a_vec_handed_back scalar_instructions number_stored_beside_a_field_view text_of_a_local_handed_back clo_changes_its_capture_through_a_function \
    clo_gives_one_of_its_captures_away clo_hands_its_captures_copy_to_a_taker thread_gives_two_of_its_captures_away thread_gives_a_capture_away_and_so_does_a_closure_run_here \
    raw_strings_held_in_a_vec clo_called_in_a_loop clo_changes_a_captured_vec clo_no_captures_two_arguments \
    clo_number_capture_called clo_returned_owning_a_vec_capture clo_returned_with_a_number_capture \
    clo_string_captured_and_read_after clo_two_captures_passed_to_a_function \
    struct_field_handed_to_a_reader struct_fields_read vec_moved_into_a_struct option_built_and_matched \
    destructor_frame_left_by_an_early_return destructor_reads_a_view_of_a_live_source \
    chan_int_sent_and_received chan_string_sent_and_received \
    thread_sends_on_a_channel_main_receives thread_spawned_with_a_number_capture \
    thread_sends_on_a_global_channel \
    runtime_text_written_out runtime_texts_compared runtime_fresh_text_from_a_number \
    view_handed_to_a_raw_text_parameter string_grown_by_chars slice_bytes_read_past_its_end \
    string_grown_by_a_field_byte string_grown_by_a_one_field_struct_byte \
    string_lent_back_by_a_forwarder \
    struct_raw_text_field_viewing_a_string struct_raw_text_field_handed_to_a_reader \
    struct_raw_text_field_given_owned_text literal_copied_to_a_sink_then_read view_copied_to_a_sink \
    literal_captured_by_a_closure literal_printed_and_measured \
    literal_alias_captured_by_a_closure literal_aliased_twice_then_read runtime_text_aliased_then_read \
    result_built_and_matched result_with_an_enum_error clo_takes_raw_text_arguments \
    owner_declared_before_its_value literal_handed_straight_to_a_sink \
    literal_bound_and_measured_in_a_function \
    literal_function_called_by_a_function number_function_called_by_a_function \
    two_literals_bound_and_measured_in_a_function \
    literal_copied_then_measured_in_a_function \
    vec_beside_a_literal_in_a_function \
    call_beside_a_literal_in_a_function \
    literal_function_called_beside_a_literal \
    loop_bounded_by_a_parameter_in_a_function \
    loop_with_a_constant_bound_in_a_function \
    literal_beside_a_loop_in_a_function \
    literal_bound_inside_a_loop \
    push_beside_a_literal_in_a_function \
    literal_bound_in_a_recursive_function \
    literal_in_a_function_that_calls_itself_twice \
    host_answers_a_batch_of_datagrams \
    buffers_beside_a_view values_handed_on a_literal_that_lends reader_of_its_own_over_a_parameters_view \
    | sort | tr '\n' ' ')
# (their number is the list's: written out, two changes that each add a
# program merge cleanly into a wrong one)
n_accepted=$(printf '%s' "$want_elab" | wc -w | tr -d ' ')
if [ "$have_elab" = "$want_elab" ]; then ok "exactly the $n_accepted accepted certify programs in the subset have Elab.lean (Cert.elab)"
else bad "exactly the $n_accepted accepted certify programs in the subset have Elab.lean (Cert.elab): have $have_elab"; fi
# (since step 10 every certify program is in the subset: none keeps the
# translator's term; the selftest's own program outside it is part 2's)
if ! grep -q "accepted (translator)" "$TMP/progs.txt"; then ok "every accepted certify program has Elab.lean (no term the translator's)"
else bad "every accepted certify program has Elab.lean: $(grep 'accepted (translator)' "$TMP/progs.txt" | tr '\n' ' ')"; fi

# The two long programs of section 2f run in the background from here, one
# after the other (the first takes about 3 GB of Lean: not beside part 1's
# JOBS certify runs, nor beside each other), while the parts between run;
# the end of 3i waits for them and reads their results.
L="$TMP/long"; LE="$TMP/long_exit"; mkdir -p "$L" "$LE"
awk -v n=3000 'BEGIN { print "@ main → i {"; print "    : ~ i x 0"; for (k = 0; k < n; k++) print "    = x + x 1"; print "    ^ x"; print "}" }' > "$L/main.nu"
awk -v n=2000 'BEGIN { print "@ main → i {"; print "    : ~ i x 0"; for (k = 0; k < n; k++) { print "    = x + x 1"; if (k % 10 == 9) print "    ? == x " k*7+3 " { ^ x } {}" } print "    ^ x"; print "}" }' > "$LE/main.nu"
# (each bundle is verified only when its certify did what is asked of it)
long_one() {  # DIR NAME
    ( cd "$1" && "$C" certify main.nu "${CA[@]}" --out "$1/$2.cert" > "$1/out" 2>&1 ); echo $? > "$1/rc"
    if [ "$(cat "$1/rc")" = 0 ] && grep -q "M.safe proved" "$1/out" && grep -q "term: Cert.elab" "$1/out"; then
        ( cd "$1" && "$C" verify "$2.cert" --formal "$ROOT/formal" > "$1/vout" 2>&1 ); echo $? > "$1/vrc"
    fi
}
( long_one "$L" long; long_one "$LE" long_exit ) &
long_pid=$!
# (a run that ends before they are waited for stops the worker and the certify or
# verify it is running, not only its subshell)
kill_tree() {
    local c
    if command -v pgrep > /dev/null; then for c in $(pgrep -P "$1"); do kill_tree "$c"; done; fi
    kill "$1" 2> /dev/null
}
trap '[ -n "${long_pid:-}" ] && kill_tree "$long_pid"; rm -rf "$TMP"' EXIT

echo "== 1c. a result lent back (AGORA-1105, AGORA-1116)"
# A function whose owning result lends a parameter (`fwd`, `pick`): A2 types
# its result as a borrow of the parameters, and the caller binds it as a
# view. C.Elab builds it too (AGORA-1116), so those programs are certify
# programs (string_lent_back_by_a_forwarder*.nu, part 1, with Elab.lean).
# A borrowed String given to an owner through twelve `use` bindings, longer
# than __holds_unowned follows: nurlc copies, which A2 has no step for, so
# the function is assumed with that reason, not written as an assignment of
# the borrow (which the checker refused, a false refusal). The same for a
# binding of an `inout` parameter given to another `inout` one: an `inout`
# value is never moved out of, so the binding borrows it.
for pr in "deep keep string_borrowed_far_down_a_chain_given_to_an_owner a borrow twelve uses down, given to an owner" \
          "io put string_inout_binding_given_to_another_inout a binding of an inout parameter, given to another"; do
    read -r dn fn base what <<< "$pr"
    d="$TMP/lent/$dn"; mkdir -p "$d"; cp "packages/nurl-cert/tests/$base.nu" "$d/"
    "$C" certify "$d/$base.nu" "${CA[@]}" > "$d/certify.out" 2>&1; rc=$?
    if [ "$rc" = 0 ] && python3 - "$d/$base.cert/manifest.json" "$fn" <<'EOF'
import json, sys
fs = {f["name"]: f for f in json.load(open(sys.argv[1]))["coverage"]["functions"]}
f = fs[sys.argv[2]]
sys.exit(0 if f["status"] == "unsupported"
         and f["reason"].endswith("an owner given a value a binding holds without owning it, which nurlc copies") else 1)
EOF
    then ok "$what: assumed, its reason named"
    else bad "$what: expected assumed with its reason (certify rc $rc)"; fi
done
# (AGORA-2250) a slice of text that the temporary of its statement owns
d="$TMP/lent/bytes"; mkdir -p "$d"; cp packages/nurl-cert/tests/bytes_of_text_its_temporary_owns.nu "$d/p.nu"
# (nurlc refuses the program, so its core IR alone is asked about)
"$C" certify "$d/p.nu" --core-only "${CA[@]}" > "$d/certify.out" 2>&1; rc=$?
if [ "$rc" = 0 ] && fn_why "$d/p.cert" "read after its drop" read
then ok "a slice of text its temporary owns, read after it: assumed, its reason named"
else bad "a slice of text its temporary owns, read after it: expected assumed with its reason (certify rc $rc)"; fi
# (AGORA-2246) `mem_dup` of raw text is the text itself, and no copy
d="$TMP/lent/dup"; mkdir -p "$d"; cp packages/nurl-cert/tests/mem_dup_of_raw_text.nu "$d/p.nu"
"$C" certify "$d/p.nu" "${CA[@]}" > "$d/certify.out" 2>&1; rc=$?
if [ "$rc" = 0 ] && fn_why "$d/p.cert" "call of mem_dup" width
then ok "mem_dup of raw text: assumed, no copy of it"
else bad "mem_dup of raw text: expected assumed with its reason (certify rc $rc)"; fi

echo "== 1b. one Lean file, and the module way"
# certify and verify check a bundle in one Lean file (Program.lean's
# definitions in a section, then Claims.lean's and Elab.lean's bodies). The
# module way (Program.lean compiled to its olean, then Claims.lean and
# Elab.lean against it) must say the same: the verdict, each claim's
# axioms, and Cert.elab.
for n in vec_push_len thread_sends_on_a_channel_main_receives struct_fields_read; do
    B="$TMP/progs/$n/$n.cert"; W="$TMP/mod/$n"; mkdir -p "$W"
    ( cd "$ROOT/formal" && lake env lean --root="$B" -o "$W/Program.olean" "$B/Program.lean" > "$W/p.log" 2>&1 \
        && LEAN_PATH="$W" lake env lean "$B/Claims.lean" > "$W/c.log" 2>&1 \
        && { [ ! -e "$B/Elab.lean" ] || LEAN_PATH="$W" lake env lean "$B/Elab.lean" > "$W/e.log" 2>&1; } \
        && { [ ! -e "$B/Caps.lean" ] || LEAN_PATH="$W" lake env lean "$B/Caps.lean" > "$W/k.log" 2>&1; } ); mrc=$?
    if [ "$mrc" = 0 ] && python3 - "$B" "$W" <<'EOF2'
import json, os, re, sys
b, w = sys.argv[1:]
m = json.load(open(os.path.join(b, "manifest.json")))
log = open(os.path.join(w, "c.log")).read()
def axioms(text, name):
    x = re.search(r"^'%s' (depends on axioms: \[(.*)\]|does not depend on any axioms)" % re.escape(name), text, re.M)
    return None if x is None else ([] if x.group(2) is None else x.group(2).split(", "))
# (M.unsafe is the ledger's, not Lean's; N.cap is Caps.lean's, F.model Model.lean's)
lean = [c for c in m["claims"] if c["lean"] and c["id"] not in ("N.cap", "F.model")]
ok = len(lean) >= 2 and all(c["status"] == "proved" and axioms(log, c["lean"]) == c["axioms"] for c in lean)
ncap = [c for c in m["claims"] if c["id"] == "N.cap"]
has_caps = os.path.exists(os.path.join(b, "Caps.lean"))
ok = ok and len(ncap) == 1 and has_caps and ncap[0]["status"] == "proved" \
    and axioms(open(os.path.join(w, "k.log")).read(), "Cert.n_cap") == ncap[0]["axioms"]
has_elab = os.path.exists(os.path.join(b, "Elab.lean"))
if has_elab:
    # (on the standard axioms alone, as `nurl-cert verify` asks: which of
    # them a program's term needs depends on the definitions it reduces)
    ea = axioms(open(os.path.join(w, "e.log")).read(), "Cert.elab")
    ok = ok and "elab_lean" in m["hashes"] and ea is not None \
        and set(ea) <= {"propext", "Classical.choice", "Quot.sound"}
else:
    ok = ok and "elab_lean" not in m["hashes"]
sys.exit(0 if ok else 1)
EOF2
    then ok "$n: the module way agrees with the combined check (verdict, each claim's axioms, Cert.elab)"
    else bad "$n: the module way agrees with the combined check (lean rc $mrc)"; cat "$W"/*.log | head -5; fi
done
# A candidate (every constructor of its term is one elabIR builds) that
# elabIR refuses (outside_elab.nu says why): the Elab.lean part of the one file
# fails, and that only means no Elab.lean. The program is accepted, its
# term the translator's, and the bundle verifies.
P1="$TMP/c1"; mkdir -p "$P1"
cp packages/nurl-cert/tests/outside_elab.nu "$P1/vs.nu"
"$C" certify "$P1/vs.nu" "${CA[@]}" > "$P1/out" 2>&1; rc=$?
ctors=$(sed -n 's/^: s ELAB_CTORS `\(.*\)`$/\1/p' packages/nurl-cert/src/claims.nu)
cand=$(python3 - "$P1/vs.cert/Program.lean" "$ctors" <<'EOF2'
import re, sys
t = "".join(l for l in open(sys.argv[1]) if not l.startswith(("import ", "open ")))
used = set(re.findall(r"(?<![A-Za-z0-9_])\.([A-Za-z_][A-Za-z0-9_]*)", t))
print("yes" if used and used <= set(sys.argv[2].split()) else "no")
EOF2
)
if [ "$rc" = 0 ] && [ "$cand" = yes ] && [ -n "$ctors" ] && grep -q "M.safe proved" "$P1/out" && grep -q "M.leak proved" "$P1/out" \
    && grep -q "term: the translator's" "$P1/out" && [ ! -e "$P1/vs.cert/Elab.lean" ] \
    && grep -Eq "^  Cert.elab not proved: .*All\.lean:[0-9]+:[0-9]+: error" "$P1/out" \
    && "$C" verify "$P1/vs.cert" --formal "$ROOT/formal" > /dev/null 2>&1; then
    ok "a candidate whose Elab.lean part fails: accepted, no Elab.lean, verifies"
else bad "a candidate whose Elab.lean part fails: accepted, no Elab.lean, verifies (rc $rc, candidate $cand)"; cat "$P1/out" | head -5; fi

# Lean's messages are placed by their own line in the one file (Program.lean
# and Claims.lean before the Elab.lean part's first line, Elab.lean from it),
# not by where they come in the output. (a) certify: each refused program
# in the subset had an Elab.lean part the kernel proves next to the
# claims' refusal, and is refused. (b) verify: a refused program's term
# in a bundle with Elab.lean (the claims and Elab.lean both fail) does not
# verify, and fails on the claims. (c) An error in the Elab.lean part alone
# only drops Elab.lean: the candidate above, and part 2b's swapped term.
nref=0; badref=""
for n in moved_on_one_branch_then_read_refused owner_moved_in_a_loop_without_returning_refused \
    owner_read_after_its_move_in_the_round_before_refused raw_string_read_after_its_sink_refused \
    use_after_move_refused vec_element_read_after_its_move_refused \
    view_kept_across_a_realloc_refused view_kept_across_pushes_in_a_loop_refused \
    view_kept_across_a_clear_refused view_kept_across_a_reserve_refused \
    field_view_read_after_a_call_changed_its_owner_refused text_of_a_local_handed_back_after_its_move_refused \
    string_copied_from_a_view_of_a_freed_string_refused string_pushed_its_own_view_refused \
    vec_pushed_while_iterated_refused raw_string_held_in_a_vec_past_its_source_refused \
    clo_called_on_a_moved_vec_refused clo_called_with_a_moved_vec_refused \
    clo_changes_a_captured_vec_under_a_slice_refused \
    clo_returned_over_a_parameter_then_called_after_its_free_refused \
    clo_string_capture_rebound_then_called_refused \
    destructor_frame_left_by_an_early_return_after_its_source_moved_refused \
    destructor_reads_a_view_of_a_moved_source_refused \
    chan_string_read_after_its_send_refused text_read_after_it_went_into_a_global_channel_refused \
    thread_body_reads_a_vec_after_its_move_refused thread_channel_read_after_an_alias_took_it_refused; do
    pl="$TMP/progs/$n/$n.cert/Program.lean"
    c=$(python3 - "$pl" "$ctors" <<'EOF2'
import re, sys
t = "".join(l for l in open(sys.argv[1]) if not l.startswith(("import ", "open ")))
used = set(re.findall(r"(?<![A-Za-z0-9_])\.([A-Za-z_][A-Za-z0-9_]*)", t))
print("yes" if used and used <= set(sys.argv[2].split()) else "no")
EOF2
)
    if [ "$c" = yes ] && grep -qx "ok $n refused" "$TMP/progs.txt"; then nref=$((nref + 1)); else badref="$badref $n"; fi
done
[ "$nref" = 27 ] && ok "the 27 refused programs in the subset (an Elab.lean part beside the claims' refusal) are refused" \
    || bad "the refused programs in the subset are refused:$badref"
# swap_term BASE: a copy of BASE's bundle with use_after_move_refused's term
# as its Program.lean, the manifest's hash updated to match
swap_term() {
    R="$TMP/rv"; rm -rf "$R"; cp -r "$1" "$R"
    cp "$TMP/progs/use_after_move_refused/use_after_move_refused.cert/Program.lean" "$R/Program.lean"
    python3 - "$R/manifest.json" "$R/Program.lean" <<'EOF2'
import hashlib, json, sys
p = sys.argv[1]; m = json.load(open(p))
m["hashes"]["program_lean"] = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
}
# Drops.lean's slot maps and embedding records are made from the bundle's
# term (AGORA-1127), so a term swapped under vec_push_len, whose main is
# placed in its graph, is refused there, before Lean
swap_term "$TMP/progs/vec_push_len/vec_push_len.cert"
out=$("$C" verify "$R" --formal "$ROOT/formal" 2>&1); vrc=$?
if [ "$vrc" != 0 ] && printf '%s\n' "$out" | grep -q "FAIL  Drops.lean is what the Phase D extractor makes of Program.ll, byte for byte" \
    && printf '%s\n' "$out" | grep -q "FAIL  Lean checks Program.lean and Claims.lean: not run"; then
    ok "a refused program's term under an embedded main: verify refuses its Drops.lean before Lean"
else bad "a refused program's term under an embedded main: verify refuses its Drops.lean before Lean (rc $vrc)"; printf '%s\n' "$out" | sed 's/^/        /' | head -12; fi
# the twin of use_after_move_refused that pushes through the alias: the
# same Drops.lean for either term (main not placed, for the same reason),
# so the swapped term reaches Lean
mkdir -p "$TMP/twin"; cat > "$TMP/twin/alias_push.nu" <<'EOF2'
$ `stdlib/core/vec.nu`

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    : ( Vec i ) w v
    ( vec_push [i] w 1 )
    ^ ( vec_len [i] w )
}
EOF2
"$C" certify "$TMP/twin/alias_push.nu" "${CA[@]}" > "$TMP/twin/certify.out" 2>&1 \
    || bad "the alias-push twin is certified: $(tail -3 "$TMP/twin/certify.out")"
swap_term "$TMP/twin/alias_push.cert"
out=$("$C" verify "$R" --formal "$ROOT/formal" 2>&1); vrc=$?
# (Lean's own refusal, placed in the claims' part; not a check before Lean)
if [ "$vrc" != 0 ] && printf '%s\n' "$out" | grep -Eq "FAIL  Lean checks Program.lean and Claims.lean: .*All\.lean:[0-9]+:[0-9]+: error" \
    && ! printf '%s\n' "$out" | grep -q "not run" && ! printf '%s\n' "$out" | grep -q "ok    M.safe"; then
    ok "a refused program's term in a bundle with Elab.lean: verify fails on the claims"
else bad "a refused program's term in a bundle with Elab.lean: verify fails on the claims (rc $vrc)"; printf '%s\n' "$out" | sed 's/^/        /' | head -12; fi

# A Lean run that ends abnormally (here: a lean that dies, exit 137, on any
# file with an Elab.lean part) costs the optional Cert.elab only: certify
# checks the claims again alone and keeps them; verify of a bundle that holds
# Elab.lean still fails on Cert.elab.
if [ "$WIN" = 1 ]; then
    # (Windows starts no script by its #! line: the same lean as a .cmd)
    KL="$TMP/killlean.cmd"; cat > "$KL" <<'EOF2'
@echo off
for %%a in (%*) do (
  if /I "%%~xa"==".lean" (
    findstr /B /C:"import K.Elab" "%%~fa" > nul 2>&1 && exit /b 137
  )
)
lean %*
EOF2
else
    KL="$TMP/killlean"; cat > "$KL" <<'EOF2'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in *.lean) grep -q '^import K.Elab$' "$a" && exit 137;; esac; done
exec lean "$@"
EOF2
    chmod +x "$KL"
fi
K="$TMP/kl"; rm -rf "$K"; mkdir -p "$K"; cp tools/ncore/certify/vec_push_len.nu "$K/p.nu"
"$C" certify "$K/p.nu" "${CA[@]}" --lean "$KL" > "$K/out" 2>&1; krc=$?
kv=$("$C" verify "$TMP/progs/vec_push_len/vec_push_len.cert" --formal "$ROOT/formal" --lean "$KL" 2>&1); kvrc=$?
if [ "$krc" = 0 ] && grep -q "M.safe proved" "$K/out" && grep -q "M.leak proved" "$K/out" && [ ! -e "$K/p.cert/Elab.lean" ] \
    && grep -q "Cert.elab not proved: the Lean run ended abnormally (exit 137)" "$K/out" \
    && "$C" verify "$K/p.cert" --formal "$ROOT/formal" > /dev/null 2>&1 \
    && [ "$kvrc" != 0 ] && printf '%s\n' "$kv" | grep -q "FAIL  Lean proves Cert.elab"; then
    ok "a Lean run that dies in the Elab.lean part: certify keeps the claims without Elab.lean, verify still needs Cert.elab"
else bad "a Lean run that dies in the Elab.lean part (certify rc $krc, verify rc $kvrc)"; head -8 "$K/out"; fi

# …and one that is killed before it is done with the claims (AGORA-2106: a machine
# with no memory left): undecided, exit 4, and the bundle that was there stays.
if [ -z "$EXE" ]; then
    KM="$TMP/killmem"; printf '#!/bin/sh\nfor a in "$@"; do case "$a" in *.lean) kill -9 $$;; esac; done\nexec lean "$@"\n' > "$KM"; chmod +x "$KM"
    before=$(cksum "$K/p.cert/manifest.json")
    "$C" certify "$K/p.nu" "${CA[@]}" --lean "$KM" > "$K/out4" 2>&1; mrc=$?
    if [ "$mrc" = 4 ] && grep -q 'undecided: signal 9 stopped Lean before it had checked the program' "$K/out4" \
        && ! grep -q 'refuse' "$K/out4" && [ "$before" = "$(cksum "$K/p.cert/manifest.json")" ]; then
        ok "a Lean that is killed leaves the program undecided (exit 4) and the bundle as it was"
    else bad "a Lean that is killed leaves the program undecided (rc $mrc)"; head -5 "$K/out4"; fi
fi

echo "== 2. tampering"
# (a program outside C.Elab's subset, of A2's checker: its bundle's term is
# the translator's, and its ledger row the one a downgraded bundle must
# have, part 2b. Since step 9 every certify program of A2's is in the
# subset, so it is the selftest's own: tests/outside_elab.nu, a Vec of
# Strings given an owner through a cursor)
P="$TMP/t"; mkdir -p "$P"
cp packages/nurl-cert/tests/outside_elab.nu "$P/prog.nu"
build_prog "$P/prog.nu" "$P/prog" > /dev/null 2>&1 || bad "the program builds"
cp "$P/prog$EXE" "$P/other"; printf 'x' >> "$P/other"
"$C" certify "$P/prog.nu" "${CA[@]}" --binary "$P/prog$EXE" > /dev/null 2>&1 || bad "certify the tamper program"
B="$P/prog.cert"
if [ -e "$B/Claims.lean" ] && [ ! -e "$B/Elab.lean" ]; then ok "the tamper program (outside the subset) is accepted, with no Elab.lean"
else bad "the tamper program (outside the subset) is accepted, with no Elab.lean"; fi
fresh() { rm -rf "$P/w"; cp -r "$B" "$P/w"; cp "$P/prog.nu" "$P/prog.keep"; }
restore() { cp "$P/prog.keep" "$P/prog.nu"; }
# expect_fail NAME CHECK-TEXT [verify args…]: verify fails and its FAIL line names the check.
expect_fail() {
    name="$1"; want="$2"; shift 2
    out="$("$C" verify "$P/w" --formal "$ROOT/formal" "$@" 2>&1)"; rc=$?
    if [ "$rc" != 0 ] && printf '%s\n' "$out" | grep -q "FAIL  .*$want"; then ok "$name"
    else bad "$name (verify rc $rc; expected a FAIL naming: $want)"; printf '%s\n' "$out" | sed 's/^/        /'; fi
}
fresh
if "$C" verify "$P/w" --formal "$ROOT/formal" --binary "$P/prog$EXE" > "$TMP/v.out" 2>&1; then ok "a fresh bundle verifies"
else bad "a fresh bundle verifies"; cat "$TMP/v.out"; fi

fresh; printf ' ' >> "$P/prog.nu"
expect_fail "one source byte changed" "every source file hashes as recorded"; restore

fresh; sed -i '0,/"status": "assumed"/s//"status": "proved"/' "$P/w/manifest.json"
expect_fail "a claim's status edited in the manifest (M.unsafe assumed → proved)" "M.unsafe is assumed"
fresh; python3 - "$P/w/manifest.json" <<'EOF'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
m["claims"][0]["status"] = "validated"
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF
expect_fail "a claim's status edited in the manifest (M.safe proved → validated)" "M.safe: the manifest's status is what Lean reports"

fresh; sed -i "s/→ ¬ A2.Stuck P m' s' :=/→ True :=/" "$P/w/Claims.lean"
grep -q "→ True :=" "$P/w/Claims.lean" || bad "the weakening edit applied"
expect_fail "a theorem's statement weakened in Claims.lean" "Claims.lean is the claims' template"

fresh; sed -i 's/(by decide +kernel)/(by sorry)/' "$P/w/Claims.lean"
grep -q '(by sorry)' "$P/w/Claims.lean" || bad "the sorry edit applied"
expect_fail "sorry put in Claims.lean" "Claims.lean is the claims' template"
fresh; printf '\naxiom cheat : False\n' >> "$P/w/Program.lean"
expect_fail "an axiom added to Program.lean" "Program.lean only defines the program"

fresh
expect_fail "the wrong binary given" "the binary is the one certified" --binary "$P/other"

# The manifest's shape: a member dropped, a ledger row dropped.
fresh; python3 - "$P/w/manifest.json" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p)); del m["ledger"]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
expect_fail "the ledger dropped from the manifest" "the manifest has the schema's members"
fresh; python3 - "$P/w/manifest.json" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
m["ledger"] = [r for r in m["ledger"] if r["id"] != "translation"]
for c in m["claims"]:
    c["premises"] = [x for x in c["premises"] if x != "translation"]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
expect_fail "the translation's ledger row and premise dropped" "the trust ledger is the one certify writes"
fresh; python3 - "$P/w/manifest.json" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
m["claims"][0]["premises"] = [" ".join(m["claims"][0]["premises"])]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
expect_fail "the premises merged into one string" "the claims are the template's"
fresh; python3 - "$P/w/manifest.json" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p)); del m["claims"][0]["reason"]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
expect_fail "a claim's required field dropped (claims[0].reason)" "every member is the schema's"
# edit_manifest PY: apply one Python statement to the manifest `m`.
edit_manifest() {
    python3 - "$P/w/manifest.json" "$1" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p)); exec(sys.argv[2])
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
}
fresh; edit_manifest 'm["tool"]["name"] = "some-other-tool"'
expect_fail "a fixed value changed (tool.name)" "every member is the schema's"
fresh; edit_manifest 'm["hashes"]["extra"] = "x"'
expect_fail "a member added (hashes.extra)" "every member is the schema's"
fresh; edit_manifest 'm["coverage"]["functions"] = None'
expect_fail "coverage.functions made null" "every member is the schema's"
fresh; edit_manifest 'm["coverage"]["bad"] = -1'
expect_fail "a negative coverage count" "every member is the schema's"
fresh; edit_manifest 'm["program"]["slots"] = 1.5'
expect_fail "a fractional slot count" "every member is the schema's"
fresh; edit_manifest 'm["coverage"]["functions"][0]["name"] = None'
expect_fail "a coverage row's string field made null" "every member is the schema's"

# Lean runs code while it elaborates: a Claims.lean that fails the template
# must never reach it.
fresh; rm -f "$TMP/pwned"
printf '\n#eval IO.FS.writeFile "%s" "ran"\n' "$TMP/pwned" >> "$P/w/Claims.lean"
expect_fail "code put in Claims.lean is refused" "Lean checks Program.lean and Claims.lean"
if [ -e "$TMP/pwned" ]; then bad "the planted #eval never ran"; else ok "the planted #eval never ran"; fi

# The hashes are of the bytes nurlc compiled, and nurlc compiles every byte
# of a source: a NUL byte, past which a reader of C strings would see
# nothing, is refused where it stands, so such a file certifies nothing.
cp "$P/prog.nu" "$P/nul.nu"; printf '\n// after\0hidden\n' >> "$P/nul.nu"
if out=$("$C" certify "$P/nul.nu" "${CA[@]}" --out "$P/nul.cert" 2>&1); then bad "a source with a NUL byte certifies nothing"
else
    case "$out" in *"a NUL byte (0x00) in the source"*) ok "a source with a NUL byte certifies nothing" ;; *) bad "a source with a NUL byte certifies nothing ($out)" ;; esac
fi

# The unsafe report comes from a compile of the same bytes, and a source
# line that reads like a report row is not one: one `unsafe` function, one
# ledger row.
printf '// looks like a row: prog.nu:12 fake\nunsafe @ f → i { ^ 1 }\n@ main → i { ^ ( f ) }\n' > "$P/uns.nu"
"$C" certify "$P/uns.nu" "${CA[@]}" --out "$P/uns.cert" > /dev/null 2>&1
nu=$(grep -c '"id": "unsafe-[0-9]' "$P/uns.cert/manifest.json" 2>/dev/null || echo 0)
if [ "$nu" = 1 ] && grep -q 'uns.nu:2 f' "$P/uns.cert/manifest.json"; then ok "the unsafe report: one row per unsafe function, none from source text"
else bad "the unsafe report: one row per unsafe function, none from source text ($nu rows)"; fi

# nurlc lists one file per line, or stops.
# (Windows file names cannot hold a newline: nothing to list there)
if [ "$WIN" = 1 ]; then echo "  SKIP  a source path with a newline stops --list-sources: no such path on Windows"
else
mkdir -p "$P/nl"; nlf="$P/nl/a
b.nu"
cp "$P/prog.nu" "$nlf"
if out=$("$NURLC" --emit-core --list-sources=t "$nlf" 2>&1 >/dev/null); then bad "a source path with a newline stops --list-sources"
else
    case "$out" in *"holds a newline"*) ok "a source path with a newline stops --list-sources" ;; *) bad "a source path with a newline stops --list-sources ($out)" ;; esac
fi
fi

# The term swapped for another program's, every hash made to agree: a
# plain verify sees it only where Drops.lean's maps do (the translation is
# a ledger row), --rebuild must.
fresh
if "$C" verify "$P/w" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" > "$TMP/r.out" 2>&1; then ok "--rebuild: a fresh bundle's term is its source's"
else bad "--rebuild: a fresh bundle's term is its source's"; cat "$TMP/r.out"; fi
fresh
# (another program whose one function Drops.lean cannot tell from this one's
# but by its variable count: its main, like this one's, does not embed, and
# for the same reason, its String's owner handed to the push through a
# cursor, so both say so alike, AGORA-1127; one more variable, `n`)
cat > "$P/other.nu" <<'EOF'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    : String o ( string_from `another string held in a Vec of Strings` )
    : ~ String s o
    ( vec_push [String] t s )
    : i n ( vec_len [String] t )
    ^ n
}
EOF
"$C" certify "$P/other.nu" "${CA[@]}" --out "$P/other.cert" > /dev/null 2>&1
cp "$P/other.cert/Program.lean" "$P/w/Program.lean"
swap_hash() {
python3 - "$P/w/manifest.json" "$P/w/Program.lean" <<'EOF2'
import hashlib, json, sys
p = sys.argv[1]; m = json.load(open(p))
m["hashes"]["program_lean"] = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
}
swap_hash
# (AGORA-1127) Drops.lean's slot maps are Program.lean's numbering of the
# variables (each term's `nvars`): a term whose counts are not the
# bundle's fails a plain verify there
grep -q "nvars := 8 }" "$B/Program.lean" && grep -q "nvars := 9 }" "$P/w/Program.lean" \
    || bad "the swapped term's variable count is not the bundle's (8 and 9)"
expect_fail "another program's term with other counts, every hash updated: Drops.lean's maps" "Drops.lean is what the Phase D extractor makes"
# The same term with the bundle's own count: the maps agree, and only
# --rebuild sees the term is not the source's
sed -i 's/nvars := 9 }/nvars := 8 }/' "$P/w/Program.lean"; swap_hash
if "$C" verify "$P/w" --formal "$ROOT/formal" > /dev/null 2>&1; then
    echo "  note  another program's term with its hash updated passes a plain verify (the translation ledger row)"
fi
expect_fail "another program's term, every hash updated: --rebuild" "--rebuild: the translation makes Program.lean" --rebuild --nurlc "$NURLC"

echo "== 2b. the term checked by the kernel (Elab.lean)"
E="$P/e.cert"
cp tools/ncore/certify/int_recursion_early_return.nu "$P/e.nu"
cp tools/ncore/certify/while_loop_summing.nu "$P/w2.nu"
"$C" certify "$P/e.nu" "${CA[@]}" > /dev/null 2>&1 || bad "certify the scalar tamper program"
"$C" certify "$P/w2.nu" "${CA[@]}" > /dev/null 2>&1 || bad "certify the other scalar program"
efresh() { rm -rf "$P/w"; cp -r "$E" "$P/w"; }
# rehash KEY FILE: the manifest's hashes.KEY made to agree with FILE.
rehash() {
    python3 - "$P/w/manifest.json" "$1" "$2" <<'EOF2'
import hashlib, json, sys
p, k, f = sys.argv[1:]; m = json.load(open(p))
m["hashes"][k] = hashlib.sha256(open(f, "rb").read()).hexdigest()
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
}
# nocaps DIR: the bundle without its N.cap proof, as certify writes one
# that proves none (Caps.lean, caps.tsv and capabilities gone, N.cap open on
# its definition alone, the N.cap rows out of the ledger).
nocaps() {
    rm -f "$1/Caps.lean" "$1/caps.tsv"
    python3 - "$1/manifest.json" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
m.pop("capabilities", None)
m["hashes"].pop("caps_lean", None); m["hashes"].pop("caps_tsv", None)
for c in m["claims"]:
    if c["id"] == "N.cap":
        c.update(status="open", axioms=[], premises=["claim-definitions"], reason="dropped",
                 sentence={"en": "Not claimed: which runtime functions it can reach is not proved for this program.",
                           "fi": "Ei väitetä: mitä ajonaikaisia funktioita se voi tavoittaa, ei ole todistettu tälle ohjelmalle."})
m["ledger"] = [r for r in m["ledger"] if not r["id"].startswith("caps-")]
for r in m["ledger"]:
    r["claims"] = [c for c in r["claims"] if c != "N.cap"]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
}
# expect_only_fail NAME CHECK-TEXT: verify fails, and on that check alone
# (besides the Lean checks it then does not run).
expect_only_fail() {
    out="$("$C" verify "$P/w" --formal "$ROOT/formal" 2>&1)"; rc=$?
    nf=$(printf '%s\n' "$out" | grep "^  FAIL" | grep -c -v ': not run\|: not checked$')
    if [ "$rc" != 0 ] && [ "$nf" = 1 ] && printf '%s\n' "$out" | grep -q "FAIL  .*$2"; then ok "$1"
    else bad "$1 (verify rc $rc, $nf failed checks; expected one FAIL naming: $2)"; printf '%s\n' "$out" | grep -v "^  ok" | sed 's/^/        /'; fi
}
efresh
if [ -e "$P/w/Elab.lean" ] && grep -q '"elab_lean"' "$P/w/manifest.json" \
    && grep -q '"id": "core-ir-words"' "$P/w/manifest.json" && grep -q '"id": "enc-numbers"' "$P/w/manifest.json" \
    && "$C" verify "$P/w" --formal "$ROOT/formal" > "$TMP/v.out" 2>&1 \
    && grep -q "ok    Lean proves Cert.elab" "$TMP/v.out"; then ok "a fresh scalar bundle has Elab.lean, its ledger says so, and it verifies"
else bad "a fresh scalar bundle has Elab.lean, its ledger says so, and it verifies"; cat "$TMP/v.out"; fi

# THE case: another program's term, its hash updated. Today's plain verify
# passes this on a bundle without Elab.lean (the note in part 2); with
# Elab.lean the kernel refuses it.
efresh
cmp -s "$P/w/Claims.lean" "$P/w2.cert/Claims.lean" || bad "the two scalar programs share a Claims.lean (one slot each)"
cmp -s "$P/w/Program.lean" "$P/w2.cert/Program.lean" && bad "the two scalar programs have different terms"
# (N.cap dropped honestly first: its list, made again from the swapped term,
# would refuse the bundle before Lean runs, and this case is the kernel's)
nocaps "$P/w"
cp "$P/w2.cert/Program.lean" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_only_fail "another scalar program's term, its hash updated: plain verify fails on Cert.elab" "Lean proves Cert.elab"
efresh; rm "$P/w/Elab.lean"
expect_fail "Elab.lean deleted, the manifest kept" "Elab.lean is there"
# (a word put after the first `scope`: its number is `scope`'s bytes, last
# to first, after `nat_lit 0x1`; `x` is 0x178)
efresh; sed -i '0,/K\.l1 (nat_lit 0x165706f6373)/s//K.l2 (nat_lit 0x165706f6373) (nat_lit 0x178)/' "$P/w/Elab.lean"; rehash elab_lean "$P/w/Elab.lean"
grep -q 'K\.l2 (nat_lit 0x165706f6373) (nat_lit 0x178)' "$P/w/Elab.lean" || bad "the edit of Elab.lean's words applied"
expect_only_fail "Elab.lean's words edited, its hash updated" "Elab.lean is Program.core's words and the template"
efresh; sed -i 's/= some (P, entry) :=/= some (P, entry) ∨ True :=/' "$P/w/Elab.lean"; rehash elab_lean "$P/w/Elab.lean"
grep -q '∨ True' "$P/w/Elab.lean" || bad "the Elab.lean edit applied"
expect_only_fail "Elab.lean's theorem edited, its hash updated" "Elab.lean is Program.core's words and the template"
efresh; rm -f "$TMP/pwned"; printf '\n#eval IO.FS.writeFile "%s" "ran"\n' "$TMP/pwned" >> "$P/w/Elab.lean"; rehash elab_lean "$P/w/Elab.lean"
expect_fail "code put in Elab.lean is refused" "Lean proves Cert.elab (Elab.lean) on the standard axioms: not run"
if [ -e "$TMP/pwned" ]; then bad "the #eval planted in Elab.lean never ran"; else ok "the #eval planted in Elab.lean never ran"; fi
# A NUL byte, and what follows it, read to the end: the files are checked
# as the bytes Lean reads, not as the C string up to the first NUL.
efresh; printf '\000\377\n' >> "$P/w/Program.core"; rehash core_ir "$P/w/Program.core"
expect_fail "a NUL and a byte that is not UTF-8 after Program.core's text, its hash updated" "Elab.lean is Program.core's words and the template"
efresh; printf '\000\naxiom cheat : False\n' >> "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "a NUL and an axiom after Program.lean's term, its hash updated: the grammar sees it, Lean never runs" "Program.lean only defines the program"
# Downgraded: Elab.lean removed and its hash dropped. With the translator's
# row again in place of the kernel's (`core-ir-words` and the encodings'
# rows, AGORA-1029), in the ledger and in each claim's premises, it is the
# weaker bundle, and verifies as one; with the kernel's rows kept, it does
# not (its premises and its ledger are not the translator's).
efresh; rm "$P/w/Elab.lean"
python3 - "$P/w/manifest.json" <<'EOF2'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
del m["hashes"]["elab_lean"]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
out="$("$C" verify "$P/w" --formal "$ROOT/formal" 2>&1)"; rc=$?
nf=$(printf '%s\n' "$out" | grep "^  FAIL" | grep -c -v ': not run\|: not checked$')
if [ "$rc" != 0 ] && [ "$nf" = 2 ] && printf '%s\n' "$out" | grep -q "FAIL  the trust ledger is the one certify writes" \
    && printf '%s\n' "$out" | grep -q "FAIL  the claims are the template's"; then ok "downgraded, the kernel's ledger rows kept: its ledger and premises fail"
else bad "downgraded, the kernel's ledger rows kept: its ledger and premises fail (verify rc $rc, $nf failed)"; printf '%s\n' "$out" | grep -v "^  ok" | sed 's/^/        /'; fi
python3 - "$P/w/manifest.json" "$B/manifest.json" <<'EOF2'
import json, sys
p, q = sys.argv[1:]; m = json.load(open(p)); row = [r for r in json.load(open(q))["ledger"] if r["id"] == "translation"][0]
kern = lambda i: i == "core-ir-words" or i.startswith("enc-")
L = []
for r in m["ledger"]:
    if r["id"] == "core-ir-words": L.append(row)
    elif not kern(r["id"]): L.append(r)
m["ledger"] = L
for c in m["claims"]:
    ps = []
    for x in c["premises"]:
        if x == "core-ir-words": ps.append("translation")
        elif not kern(x): ps.append(x)
    c["premises"] = ps
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF2
if "$C" verify "$P/w" --formal "$ROOT/formal" > "$TMP/v.out" 2>&1 && grep -q "ok    no Elab.lean" "$TMP/v.out"; then
    ok "downgraded honestly (the translator's row again): verifies as the weaker bundle"
else bad "downgraded honestly (the translator's row again): verifies as the weaker bundle"; cat "$TMP/v.out"; fi
# The other way: Elab.lean put into a bundle whose manifest records none.
fresh; cp "$E/Elab.lean" "$P/w/Elab.lean"
expect_fail "Elab.lean beside a manifest that records none" "no Elab.lean"

echo "== 2c. every word of a core IR decodes to its bytes"
# Quotes, backslashes, comment openers and closers, a would-be declaration,
# control characters, a CR, a header's empty word, a line of tabs only,
# non-ASCII UTF-8 (two, three and four bytes), and bytes that are not
# UTF-8. Each word is a number (`nat_lit 0x1`, then its bytes last to
# first); Lean must read every word back as its bytes (`C.Elab.wordOf`),
# and declare nothing but `ir`.
printf 'fn\tq"uo\\te\ti64\t0\t1\t/d i r/\303\244\342\202\254\360\237\230\200.nu\t0\t\n' > "$TMP/x.core"
printf 'let 0 -/ /- "] axiom cheat : False -- \\x41 \\ "" \\"\n' >> "$TMP/x.core"
printf 'eval \001\037\177 end" /-!\n\t\t\n  \n--\tret c\r\n' >> "$TMP/x.core"
printf 'eval \377 \300\257 \355\240\200 \364\220\200\200 \303\n' >> "$TMP/x.core"
if "$C" words "$TMP/x.core" > "$TMP/x.words" 2> "$TMP/x.err"; then
    { echo "import C.Elab"; cat "$TMP/x.words"; echo; echo '#eval IO.println (toString (ir.map (·.map C.Elab.wordOf)))'; echo '#print axioms ir'; } > "$TMP/x.lean"
    want=$(python3 - "$TMP/x.core" <<'EOF2'
import sys
t = open(sys.argv[1], "rb").read()
hdr = (b"fn\t", b"v\t", b"ty\t", b"sum\t")
rows = [l.split(b"\t") if l.startswith(hdr) else [w for w in l.replace(b"\t", b" ").split(b" ") if w]
        for l in t.split(b"\n") if l.strip(b" ")]
print(str([[list(w) for w in r] for r in rows]))
EOF2
)
    have=$(cd "$ROOT/formal" && lake env lean "$TMP/x.lean" 2>&1); lrc=$?
    if [ "$lrc" = 0 ] && [ "$(printf '%s\n' "$have" | head -1)" = "$want" ] \
        && [ "$(printf '%s\n' "$have" | sed -n 2p)" = "'ir' does not depend on any axioms" ] && [ "$(printf '%s\n' "$have" | wc -l)" = 2 ]; then
        ok "every word is a number Lean reads back as its bytes (non-UTF-8 bytes included)"
    else bad "every word is a number Lean reads back as its bytes (lean rc $lrc)"; printf '%s\n%s\n' "$want" "$have" | head -5 | cut -c1-300 | sed 's/^/        /'; fi
else bad "nurl-cert words reads the crafted core IR"; cat "$TMP/x.err"; fi
# A long word (2000 bytes: its number has ~4800 decimal digits) reaches the
# parity test's JSON whole, from the words and from every line alike.
printf 'eval %s\n' "$(head -c 2000 /dev/zero | tr '\0' 'x')" > "$TMP/long.core"
if "$C" words "$TMP/long.core" > "$TMP/long.words" 2> /dev/null \
    && python3 "$ROOT/tools/ncore/elab_parity_json.py" "$TMP/long.words" > "$TMP/long.json" \
    && python3 "$ROOT/tools/ncore/elab_parity_full.py" "$TMP/long.core" > "$TMP/long.full" \
    && python3 - "$TMP/long.json" "$TMP/long.full" <<'EOF2'
import json, sys
hasattr(sys, "set_int_max_str_digits") and sys.set_int_max_str_digits(0)
a, b = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
w = b"x" * 2000
sys.exit(0 if a == b == [[256 ** 4 + int.from_bytes(b"eval"[::-1], "big"), 256 ** 2000 + int.from_bytes(w, "big")]] else 1)
EOF2
then ok "a 2000-byte word reaches the parity JSON whole"
else bad "a 2000-byte word reaches the parity JSON whole"; fi
# The words are made from the text up to its first NUL: a core IR with one
# has no words (`ret c`, NUL, 0xff).
printf 'ret c\000\377\n' > "$TMP/y.core"
if "$C" words "$TMP/y.core" > /dev/null 2>&1; then bad "a core IR with a NUL has no words"
else ok "a core IR with a NUL has no words"; fi

echo "== 2d. a library function is left out of the words only when Lean's reader reads it"
# A library function (file under stdlib/) and main. The words leave the
# library function out when C.Elab.readFns would accept its records, and
# print its records when it would not, so that the reader (and elabIR)
# refuses the words as it refuses every line. Each case: the reader
# (`fnsOf`) accepts the words exactly when it accepts every line, and that
# is the answer the case expects.
lib_case() {  # name, want (true/false), then the core IR's lines
    local n="$1" want="$2"; shift 2
    printf '%s\n' "$@" > "$TMP/l_$n.core"
    if "$C" words "$TMP/l_$n.core" > "$TMP/l_$n.words" 2> /dev/null; then
        # every line, split as the words are, each word its number
        full=$(python3 "$ROOT/tools/ncore/elab_parity_full.py" "$TMP/l_$n.core")
        { echo "namespace L_$n"; cat "$TMP/l_$n.words"; echo "def full : C.Elab.IR := $full"
          echo "#eval IO.println s!\"$n {(C.Elab.fnsOf ir).isSome} {(C.Elab.fnsOf full).isSome} $want\""; echo "end L_$n"; } >> "$TMP/l.lean"
    else bad "nurl-cert words reads the library case $n"; fi
}
echo "import C.Elab" > "$TMP/l.lean"
T=$'\t'
LF="fn${T}libf${T}i64${T}1${T}1${T}stdlib/core/x.nu${T}0${T}"
LV="v${T}0${T}0${T}0${T}0${T}1${T}-1${T}x${T}i64"
MAIN=("fn${T}main${T}i64${T}0${T}5${T}m.nu${T}0${T}" "ret c" "endfn")
lib_case clean true "$LF" "$LV" "ret v0" "endfn" "${MAIN[@]}"
lib_case kind_0003 true "$LF" "v${T}0${T}0003${T}0${T}0${T}1${T}-1${T}x${T}i64" "endfn" "${MAIN[@]}"
lib_case stmt_v true "$LF" "$LV" "v 0 0 0 0 1" "endfn" "${MAIN[@]}"
lib_case kind_4 false "$LF" "v${T}0${T}4${T}0${T}0${T}1${T}-1${T}x${T}i64" "endfn" "${MAIN[@]}"
lib_case stmt_v_kind_9 false "$LF" "$LV" "v 0 9 0 0 1" "endfn" "${MAIN[@]}"
lib_case flags_x false "$LF" "v${T}0${T}0${T}0${T}x${T}1${T}-1${T}x${T}i64" "endfn" "${MAIN[@]}"
lib_case v_short false "$LF" "v${T}0${T}0${T}0${T}0" "endfn" "${MAIN[@]}"
lib_case np_empty false "fn${T}libf${T}i64${T}${T}1${T}stdlib/core/x.nu${T}0${T}" "$LV" "endfn" "${MAIN[@]}"
lib_case fn_flags_x true "fn${T}libf${T}i64${T}1${T}1${T}stdlib/core/x.nu${T}x${T}" "$LV" "ret v0" "endfn" "${MAIN[@]}"
lib_case fn_flags_none true "fn${T}libf${T}i64${T}1${T}1${T}stdlib/core/x.nu" "$LV" "ret v0" "endfn" "${MAIN[@]}"
lib_case nested false "$LF" "$LV" "fn${T}q${T}i64${T}0${T}1${T}q.nu${T}0${T}" "endfn" "${MAIN[@]}"
lib_case in_main false "${MAIN[0]}" "$LF" "$LV" "endfn" "ret c" "endfn"
lib_case unclosed false "${MAIN[@]}" "$LF" "$LV" "ret v0"
if grep -q "$(python3 -c 'print("0x1" + b"libf"[::-1].hex())')" "$TMP/l_clean.words"; then bad "a library function the reader reads is left out of the words"
else ok "a library function the reader reads is left out of the words"; fi
have=$(cd "$ROOT/formal" && lake env lean "$TMP/l.lean" 2>&1); lrc=$?
nl=$(printf '%s\n' "$have" | awk 'NF == 4 && $2 == $3 && $3 == $4' | wc -l)
if [ "$lrc" = 0 ] && [ "$nl" = 13 ] && [ "$(printf '%s\n' "$have" | wc -l)" = 13 ]; then
    ok "the reader accepts the words of each library case as it accepts its every line (13 cases)"
else bad "the reader accepts the words of each library case as it accepts its every line (lean rc $lrc)"; printf '%s\n' "$have" | head -20 | sed 's/^/        /'; fi

echo "== 2e. a sum line is left out of the words only outside every function"
# A top-level `sum` line no other word names is left out (elabIR looks a
# summary up only by a function's, a callee's or a let-called function's
# name); one inside a function is a statement of its body, kept, so that
# elabIR refuses the words as it refuses every line. Each case: elabIR
# answers on the words as on every line, the answer the case expects, and
# the line is left out (or kept) as the case says.
sum_case() {  # name, want (true/false), out (left out: true/false), then the core IR's lines
    local n="$1" want="$2" out="$3"; shift 3
    printf '%s\n' "$@" > "$TMP/s_$n.core"
    if "$C" words "$TMP/s_$n.core" > "$TMP/s_$n.words" 2> /dev/null; then
        full=$(python3 "$ROOT/tools/ncore/elab_parity_full.py" "$TMP/s_$n.core")
        { echo "namespace S_$n"; cat "$TMP/s_$n.words"; echo "def full : C.Elab.IR := $full"
          echo "#eval IO.println s!\"$n {(C.Elab.elabIR ir).isSome} {(C.Elab.elabIR full).isSome} $want\""; echo "end S_$n"; } >> "$TMP/s.lean"
        if grep -q "$(python3 -c 'print("0x1" + b"unused"[::-1].hex())')" "$TMP/s_$n.words"; then o=false; else o=true; fi
        [ "$o" = "$out" ] && ok "sum case $n: the line is $( [ "$out" = true ] && echo left out || echo kept )" \
            || bad "sum case $n: the line is $( [ "$out" = true ] && echo left out || echo kept )"
    else bad "nurl-cert words reads the sum case $n"; fi
}
echo "import C.Elab" > "$TMP/s.lean"
sum_case top_unused true true "${MAIN[@]}" "sum${T}unused${T}0"
sum_case top_before_main true true "sum${T}unused${T}0" "${MAIN[@]}"
sum_case in_main_stmt false false "${MAIN[0]}" "sum unused 0" "ret c" "endfn"
sum_case in_main_header false false "${MAIN[0]}" "sum${T}unused${T}0" "ret c" "endfn"
have=$(cd "$ROOT/formal" && lake env lean "$TMP/s.lean" 2>&1); lrc=$?
nl=$(printf '%s\n' "$have" | awk 'NF == 4 && $2 == $3 && $3 == $4' | wc -l)
if [ "$lrc" = 0 ] && [ "$nl" = 4 ] && [ "$(printf '%s\n' "$have" | wc -l)" = 4 ]; then
    ok "elabIR answers on the words of each sum case as on its every line (4 cases)"
else bad "elabIR answers on the words of each sum case as on its every line (lean rc $lrc)"; printf '%s\n' "$have" | head -20 | sed 's/^/        /'; fi

echo "== 2e2. a refusal names the function that is refused (AGORA-2135)"
# by its file and line, and that one alone has the status; a closure is one too,
# and a private function goes by the name it has in the source.
for v in "raw_string_read_after_its_sink_refused main" "thread_body_reads_a_vec_after_its_move_refused __closure_1"; do
    set -- $v
    if grep -Eq "^refused: the verified checker refuses $2 at [^ ]*$1\.nu:[0-9]+ \(C\." "$TMP/progs/$1/certify.out" \
        && python3 - "$TMP/progs/$1/$1.cert/manifest.json" "$2" <<'EOFR'
import json, sys
f = json.load(open(sys.argv[1]))["coverage"]["functions"]
st = {x["name"]: x["status"] for x in f}
sys.exit(0 if len(st) > 1 and st.pop(sys.argv[2]) == "refused" and set(st.values()) == {"open"} else 1)
EOFR
    then ok "$1: $2 is refused, by its name and place, and no other function"
    else bad "$1: $2 is refused, by its name and place, and no other function: $(grep '^refused' "$TMP/progs/$1/certify.out")"; fi
done
RN="$TMP/rn"; mkdir -p "$RN"; cat > "$RN/p.nu" <<'EOFN'
$ `stdlib/core/vec.nu`

@ __eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ __twice ( Vec i ) v → i {
    : ( Vec i ) w ( vec_clone [i] v )
    : i n ( __eat w )
    ^ + n ( vec_len [i] w )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    ( nurl_println ( nurl_str_int ( __twice v ) ) )
    ^ 0
}
EOFN
"$C" certify "$RN/p.nu" "${CA[@]}" > "$RN/out" 2>&1; rnrc=$?
if [ "$rnrc" = 3 ] && grep -Eq '^refused: the verified checker refuses __twice at [^ ]*p\.nu:5 \(C\.' "$RN/out"; then ok "a private function that is refused has its name of the source"
else bad "a private function that is refused has its name of the source (rc $rnrc)"; tail -3 "$RN/out"; fi
# Two are both named; of four, three and the number of the rest.
for k in 2 4; do
    { printf '$ `stdlib/core/vec.nu`\n\n@ __eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }\n'
      for f in $(seq "$k"); do printf '\n@ f%s ( Vec i ) v → i {\n    : ( Vec i ) w ( vec_clone [i] v )\n    : i n ( __eat w )\n    ^ + n ( vec_len [i] w )\n}\n' "$f"; done
      printf '\n@ main → i {\n    : ( Vec i ) v ( vec_new [i] )\n    : ~ i n 0\n'
      for f in $(seq "$k"); do printf '    = n + n ( f%s v )\n' "$f"; done
      printf '    ( nurl_println ( nurl_str_int n ) )\n    ^ 0\n}\n'; } > "$RN/p$k.nu"
    "$C" certify "$RN/p$k.nu" "${CA[@]}" > "$RN/out$k" 2>&1; rnrc=$?
    if [ "$k" = 2 ]; then want="f1 at [^ ]*p2\.nu:5 and f2 at [^ ]*p2\.nu:11 "
    else want="f1 at [^ ]*p4\.nu:5, f2 at [^ ]*p4\.nu:11, f3 at [^ ]*p4\.nu:17 and 1 more "; fi
    if [ "$rnrc" = 3 ] && grep -Eq "^refused: the verified checker refuses ${want}\(C\." "$RN/out$k" \
        && [ "$(python3 -c 'import json,sys; print(" ".join(sorted(f["name"] for f in json.load(open(sys.argv[1]))["coverage"]["functions"] if f["status"] == "refused")))' "$RN/p$k.cert/manifest.json")" = "$(echo $(seq -f f%g "$k"))" ] \
        && "$C" verify "$RN/p$k.cert" --formal "$ROOT/formal" > "$RN/vout$k" 2>&1; then ok "$k functions refused: the reason names three at most, the manifest each"
    else bad "$k functions refused: the reason names three at most, the manifest each (rc $rnrc)"; tail -3 "$RN/out$k"; fi
done

echo "== 2f. a deep term, and a refusal the kernel proves (AGORA-1034)"
# A long body is a deep term: Program.lean says how deep Lean's elaborator
# may recurse, exactly the bound the term's depth asks for, and nothing else.
D="$P/deep"; rm -rf "$D"; mkdir -p "$D"
"$C" certify compiler/tests/loop_nest_deep.nu "${CA[@]}" --out "$D/deep.cert" > "$D/out" 2>&1; drc=$?
dline="$(sed -n 3p "$D/deep.cert/Program.lean")"
if [ "$drc" = 0 ] && grep -q "M.safe proved" "$D/out" && printf '%s\n' "$dline" | grep -Eq '^set_option maxRecDepth [0-9]+$' \
    && "$C" verify "$D/deep.cert" --formal "$ROOT/formal" > /dev/null 2>&1; then
    ok "a deep term: accepted, its bound on line 3 of Program.lean, and it verifies"
else bad "a deep term (certify rc $drc, line 3: $dline)"; tail -5 "$D/out"; fi
dfresh() { rm -rf "$P/w"; cp -r "$D/deep.cert" "$P/w"; }
dn="${dline##* }"
dfresh; sed -i "3s/.*/set_option maxRecDepth $((dn + 1))/" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "a deep term's bound changed" "Program.lean only defines the program"
dwrap="$(python3 -c "print($dn + 2**64)")"
dfresh; sed -i "3s/.*/set_option maxRecDepth $dwrap/" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "a deep term's bound plus 2^64 (the same number in 64 bits)" "Program.lean only defines the program"
dfresh; sed -i "3s/.*/set_option maxRecDepth 0$dn/" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "a deep term's bound with a leading zero" "Program.lean only defines the program"
dfresh; sed -i "3s/.*/set_option maxHeartbeats 0/" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "another option in its place" "Program.lean only defines the program"
dfresh; sed -i "3d" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "a deep term's bound dropped" "Program.lean only defines the program"
efresh; sed -i "2a set_option maxRecDepth 4096" "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
expect_fail "a bound on a term that needs none" "Program.lean only defines the program"
# AGORA-1051: the kernel's decision of the term's elaboration recurses as
# deep as the term nests, so Elab.lean carries the same bound, on its
# theorem alone (`set_option … in`); a term that needs none gets none
if grep -qx "set_option maxRecDepth $dn in" "$D/deep.cert/Elab.lean" && ! grep -q 'maxRecDepth' "$E/Elab.lean"; then
    ok "a deep term's Elab.lean has Program.lean's bound on its theorem, a shallow one's none"
else bad "a deep term's Elab.lean has no 'set_option maxRecDepth $dn in' (or a shallow one has a bound)"; fi
dfresh; sed -i "/^set_option maxRecDepth $dn in\$/d" "$P/w/Elab.lean"; rehash elab_lean "$P/w/Elab.lean"
expect_fail "a deep term's Elab.lean without its bound" "Elab.lean is Program.core's words and the template"
dfresh; sed -i "s/^set_option maxRecDepth $dn in\$/set_option maxRecDepth $((dn + 1)) in/" "$P/w/Elab.lean"; rehash elab_lean "$P/w/Elab.lean"
expect_fail "a deep term's Elab.lean bound changed" "Elab.lean is Program.core's words and the template"
# Lean's explanation of a failed decision fails on this term too: the
# refusal is proved by the kernel in a run of its own, not read off a message.
# (forty nested options, and the vector moved into them read at the end)
sed 's/^    ^ 0$/    ^ ( vec_len [i] xs )/' compiler/tests/option_payload_chain_forty_deep_compiles_fast.nu > "$D/deep.nu"
"$C" certify "$D/deep.nu" "${CA[@]}" --out "$D/ref.cert" > "$D/rout" 2>&1; rrc=$?
if [ "$rrc" = 3 ] && grep -q "C.certOK2B is false, proved by the kernel" "$D/ref.cert/manifest.json"; then
    ok "a refusal Lean cannot explain: refused, proved by the kernel"
else bad "a refusal Lean cannot explain (certify rc $rrc)"; tail -5 "$D/rout"; fi

echo "== 3. the fast profile"
"$C" certify "$P/prog.nu" "${CA[@]}" --profile fast --out "$P/fast.cert" > "$TMP/f.out" 2>&1
# (the axiom is read where the manifest lists it, `claims[].axioms`, not off
# the ledger row's wording: Lean prints this list over several lines, and a
# reader that took its first line listed `propext` alone, AGORA-1070)
fast_axioms() {
    python3 - "$1" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
for c in m["claims"]:
    if c["status"] == "validated":
        nat = [a for a in c["axioms"] if "._native.native_decide.ax_" in a]
        std = [a for a in c["axioms"] if a in ("propext", "Classical.choice", "Quot.sound")]
        if not nat or len(nat) + len(std) != len(c["axioms"]):
            sys.exit("%s is validated on %s" % (c["id"], c["axioms"]))
if not any(c["status"] == "validated" for c in m["claims"]):
    sys.exit("no claim is validated")
PY
}
if grep -q "M.safe validated" "$TMP/f.out" && fast_axioms "$P/fast.cert/manifest.json" \
    && grep -q '"validated": [1-9]' "$P/fast.cert/manifest.json" && ! grep -q '"status": "proved"' "$P/fast.cert/manifest.json" \
    && "$C" verify "$P/fast.cert" --formal "$ROOT/formal" > /dev/null 2>&1; then ok "fast: validated (claims and coverage), each validated claim lists its compiled-code axiom, verifies"
else bad "fast: validated, its axiom listed, verifies"; cat "$TMP/f.out"; fi
# The list cut at its first line, as the manifest once held it: verify reads
# Lean's whole list and refuses the manifest.
rm -rf "$P/fast_cut.cert"; cp -r "$P/fast.cert" "$P/fast_cut.cert"
python3 - "$P/fast_cut.cert/manifest.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
for c in m["claims"]:
    if c["status"] == "validated": c["axioms"] = c["axioms"][:1]
json.dump(m, open(sys.argv[1], "w"), indent=2)
PY
"$C" verify "$P/fast_cut.cert" --formal "$ROOT/formal" > "$TMP/fc.out" 2>&1; fcrc=$?
if [ "$fcrc" = 1 ] && grep -q "FAIL.*M.safe.*axioms" "$TMP/fc.out"; then ok "fast: a manifest that lists the first line of Lean's axiom list does not verify"
else bad "fast: a manifest with a cut axiom list (verify rc $fcrc)"; grep -v "^  ok" "$TMP/fc.out" | head -5; fi

echo "== 3a. the axiom reader, case by case (AGORA-1070)"
# A list Lean breaks over several lines ends `open` when it holds another
# axiom, not `proved` by its first line; a report in no form of Lean's is no
# report (tests/axioms_unit.nu).
if ( cd packages/nurl-cert && build_prog tests/axioms_unit.nu "$TMP/axioms_unit" -O0 ) > "$TMP/au.build" 2>&1 \
    && "$TMP/axioms_unit$EXE" > "$TMP/au.out" 2>&1 && ! grep -q "FAIL" "$TMP/au.out" && [ "$(grep -c '^  ok' "$TMP/au.out")" = 15 ]; then
    ok "the axiom reader: a list over several lines is read whole (open, not proved, with another axiom in it); 15 cases"
else bad "the axiom reader's cases"; tail -3 "$TMP/au.build"; grep -v "^  ok" "$TMP/au.out" | head; fi

echo "== 3b. coverage, function by function (AGORA-1015)"
# Two functions the translation does not cover (a raw pointer parameter),
# the `unsafe` one that calls them, one it does, and main: each its own status. Neither is assumed either, so they and what calls
# them have no term, and `main` is an open stub (AGORA-1644).
mkdir -p "$TMP/cov"
cat > "$TMP/cov/two_gaps.nu" <<'EOF3'
@ peek_a * u p → i { ^ 0 }

@ add i a i b → i { ^ + a b }

@ peek_b * u p → i { ^ 1 }

unsafe @ peeks → i { ^ + ( peek_a # *u `a` ) ( peek_b # *u `b` ) }

@ main → i { ^ + ( add 1 2 ) ( peeks ) }
EOF3
"$C" certify "$TMP/cov/two_gaps.nu" "${CA[@]}" --out "$TMP/cov/two_gaps.cert" > "$TMP/cov.out" 2>&1; crc=$?
"$C" translate "$TMP/cov/two_gaps.cert/Program.core" > /dev/null 2> "$TMP/cov.tr"
if [ "$crc" = 0 ] && python3 - "$TMP/cov/two_gaps.cert/manifest.json" "$(cat "$TMP/cov.tr")" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: (f["status"], f["reason"]) for f in m["coverage"]["functions"]}
first = sys.argv[2].removeprefix("unsupported: ")
gone = "type %u8*; no part of the term, as it can not be assumed (type %u8*)"
ok = (st["peek_a"] == ("unsupported", gone) and st["peek_b"] == ("unsupported", gone)
      and st["add"][0] == "conditional" and st["main"][0] == "unsupported" and m["program"]["verdict"] == "accepted"
      and gone.startswith(first + ";")
      and st["peeks"][0] == "unsupported" and "which it calls or hands on, is none" in st["peeks"][1]
      and m["coverage"]["unsupported"] == 4 and m["coverage"]["conditional"] == 1
      and all(c["status"] != "proved" for c in m["claims"]))
sys.exit(0 if ok else 1)
EOF3
then ok "each function its own status, one with no term its reason, as translate says"
else bad "each function its own status"; cat "$TMP/cov.out"; cat "$TMP/cov/two_gaps.cert/manifest.json" | head -80; fi
"$C" coverage "$TMP/cov" > "$TMP/cov.md" 2>&1
if grep -q '^| 1 | 1 | 0 | 0 | 0 |$' "$TMP/cov.md" && grep -q '^| by count (5) | 0 (0.0 %) | 0 (0.0 %) | 1 (20.0 %) | 0 (0.0 %) | 0 (0.0 %) | 4 (80.0 %) | 0 (0.0 %) | 0 (0.0 %) |$' "$TMP/cov.md" \
    && grep -q '^| 2 | [0-9]* | `type %u8\*; no part of the term, as it can not be assumed (…)` | `two_gaps.cert peek_a` |$' "$TMP/cov.md"; then
    ok "coverage: programs by verdict, functions by status, one row per reason family"
else bad "coverage: the table"; cat "$TMP/cov.md"; fi
# A program refused before any function is translated (no main): none of
# its functions is `open` ("translated"); each is unsupported, with the
# program's reason.
mkdir -p "$TMP/nomain"
printf '@ add i a i b → i { ^ + a b }\n\n@ twice i a → i { ^ ( add a a ) }\n' > "$TMP/nomain/lib.nu"
"$C" certify "$TMP/nomain/lib.nu" "${CA[@]}" --out "$TMP/nomain/lib.cert" > /dev/null 2>&1
if python3 - "$TMP/nomain/lib.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
fs = m["coverage"]["functions"]
ok = (m["program"]["verdict"] == "unsupported" and m["program"]["reason"] == "no main" and len(fs) == 2
      and all(f["status"] == "unsupported" and f["reason"].startswith("not translated: ") and f["reason"].endswith("no main")
              for f in fs)
      and m["coverage"].get("unsupported") == 2 and "open" not in m["coverage"])
sys.exit(0 if ok else 1)
EOF3
then ok "a program refused before its functions are translated: each unsupported, none open"
else bad "a program refused before its functions are translated"; head -c 1500 "$TMP/nomain/lib.cert/manifest.json"; fi

echo "== 3c. conditional certificates (AGORA-1033)"
# (The unsupported construct here is raw text assigned from another binding,
# `= x a`: `nurl_print`, which these programs used before AGORA-1059, is in
# the subset now.)
# A program with an unsupported function whose signature, callees and hasThru
# can be classified from the core IR gets an accepted conditional bundle with
# stubs, `def assumed`, C.Complete claims, `assumed-fn:*` ledger rows and
# `assumed` claim status; its non-assumed functions are `conditional` (a
# status of their own, AGORA-1069: what is proved of them holds if the
# assumed ones follow their summaries) and its assumed ones stay
# `unsupported`. (AGORA-1187: relabel_and_grow clears an element it
# borrows, a change through a borrow, `hasThru`; a change of a `Vec`
# parameter the translation takes `inout` would be the frame's own.)
CC="$TMP/cond"; mkdir -p "$CC"
cat > "$CC/cond.nu" <<'EOF3'
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`

@ helper i x → i { ^ + x 1 }

@ relabel_and_grow ( Vec ( Vec i ) ) v → i {
    : s a `hi`
    : ~ s x `yo`
    = x a
    ( vec_clear [i] ( vec_at [( Vec i )] v 0 ) )
    ^ ( helper 1 )
}

@ main → i {
    : ~ ( Vec ( Vec i ) ) v ( vec_new [( Vec i )] )
    ( vec_push [( Vec i )] v ( vec_new [i] ) )
    ^ ( relabel_and_grow v )
}
EOF3
"$C" certify "$CC/cond.nu" "${CA[@]}" --out "$CC/cond.cert" > "$CC/cert.out" 2>&1; crc=$?
"$C" verify "$CC/cond.cert" --formal "$ROOT/formal" > "$CC/ver.out" 2>&1; vrc=$?
"$C" verify "$CC/cond.cert" --formal "$ROOT/formal" --rebuild --nurlc "$NURLC" --stdlib "$ROOT" > "$CC/reb.out" 2>&1; rrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && [ "$rrc" = 0 ] \
    && grep -q "M.safe assumed" "$CC/cert.out" && grep -q "M.leak assumed" "$CC/cert.out" \
    && grep -q "term: Cert.elab" "$CC/cert.out" \
    && [ -e "$CC/cond.cert/Elab.lean" ] \
    && grep -q "C.Elab.elabIRCond ir assumed" "$CC/cond.cert/Elab.lean" \
    && grep -q "^def assumed : List Nat := \[" "$CC/cond.cert/Program.lean" \
    && grep -q "C.certOK2BA P assumed entry 1" "$CC/cond.cert/Claims.lean" \
    && python3 - "$CC/cond.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
cl = {c["id"]: c for c in m["claims"]}
lr = {r["id"]: r for r in m["ledger"]}
row = lr.get("assumed-fn:relabel_and_grow")
ok = (m["program"]["verdict"] == "accepted"
      and "elab_lean" in m["hashes"]
      and "core-ir-words" in lr and "translation" not in lr
      and cl["M.safe"]["status"] == "assumed" and cl["M.leak"]["status"] == "assumed"
      and "assumed-fn:relabel_and_grow" in cl["M.safe"]["premises"]
      and "assumed-fn:relabel_and_grow" in cl["M.leak"]["premises"]
      and "core-ir-words" in cl["M.safe"]["premises"]
      and row is not None and "callees [helper]" in row["what"] and "hasThru true" in row["what"]
      and st.get("relabel_and_grow") == "unsupported"
      and st.get("helper") == "conditional" and st.get("main") == "conditional")
sys.exit(0 if ok else 1)
EOF3
then ok "conditional certificate: accepted with assumed claims, Cert.elab, stub callees/hasThru, verifies (+ --rebuild)"
else bad "conditional certificate: accepted and verifies (crc=$crc vrc=$vrc rrc=$rrc)"; cat "$CC/cert.out" "$CC/ver.out" "$CC/reb.out" | head -40; fi
# verify makes coverage.functions again (AGORA-1069): a function's status
# raised (conditional → proved), a count inflated, and a count of a status
# no function has, each does not verify.
for ct in raise inflate extra; do
    rm -rf "$CC/cov_$ct.cert"; cp -r "$CC/cond.cert" "$CC/cov_$ct.cert"
    python3 - "$CC/cov_$ct.cert/manifest.json" "$ct" <<'EOF3'
import json, sys
p, t = sys.argv[1], sys.argv[2]
m = json.load(open(p, encoding="utf-8"))
if t == "raise":
    for f in m["coverage"]["functions"]:
        if f["name"] == "helper": f["status"] = "proved"
elif t == "inflate":
    m["coverage"]["conditional"] += 5
else:
    m["coverage"]["proved"] = 1
open(p, "w", encoding="utf-8", newline="").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
    if out="$("$C" verify "$CC/cov_$ct.cert" --formal "$ROOT/formal" 2>&1)"; then bad "coverage tamper ($ct): verifies"
    else printf '%s\n' "$out" | grep -q "FAIL  coverage.functions statuses, reasons and counts are the claims' and the verdict's" \
        && ok "coverage tamper ($ct): refused, coverage.functions made again" \
        || { bad "coverage tamper ($ct): refused on another check"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
done

# AGORA-1359: a program that binds a value of a stdlib type whose handle
# carries its own `% Drop` (%Fiber: ty-line flags `d` without `s`) needs that
# destructor in the module's names. No call edge reaches a destructor — the
# IR's `drop` lines name the value, not the function — so `__lib_stubs` takes
# it in by destructor reachability: every such value a function whose body is
# translated declares takes its `drop__T` in, a stub like every library
# function a translated body needs. Before that, any such program was refused
# with "type %Fiber, with a destructor A2's translation does not see". The
# spawn result is itself a call-returned owned destructor value (A2-drop.3a,
# not translated yet), so `main` is assumed — a documented conditional
# limitation, not a refusal: the program is accepted conditionally, with
# `drop__Fiber` among the assumed functions.
FB="$TMP/fiber"; mkdir -p "$FB"
cat > "$FB/fiber.nu" <<'EOF3'
$ `stdlib/std/async.nu`

@ worker → v {
    : ~ i i 0
    ~ < i 3 {
        ( nurl_print `tick` )
        ( yield )
        = i + i 1
    }
}

@ main → i {
    ( runtime_init 0 )
    ( spawn \ → v { ( worker ) } )
    ( runtime_run )
    ^ 0
}
EOF3
"$C" certify "$FB/fiber.nu" "${CA[@]}" --out "$FB/fiber.cert" > "$FB/cert.out" 2>&1; frc=$?
"$C" verify "$FB/fiber.cert" --formal "$ROOT/formal" > "$FB/ver.out" 2>&1; fvrc=$?
if [ "$frc" = 0 ] && [ "$fvrc" = 0 ] \
    && grep -q "M.safe assumed" "$FB/cert.out" && grep -q "M.leak assumed" "$FB/cert.out" \
    && python3 - "$FB/fiber.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
cl = {c["id"]: c for c in m["claims"]}
ok = (m["program"]["verdict"] == "accepted"
      and cl["M.safe"]["status"] == "assumed" and cl["M.leak"]["status"] == "assumed"
      and "assumed-fn:drop__Fiber" in cl["M.safe"]["premises"]
      and "assumed-fn:drop__Fiber" in cl["M.leak"]["premises"])
sys.exit(0 if ok else 1)
EOF3
then ok "fiber spawn: destructor taken in, accepted conditionally (AGORA-1359)"
else bad "fiber spawn: expected accepted conditionally with drop__Fiber assumed (frc=$frc fvrc=$fvrc)"; head -20 "$FB/cert.out" "$FB/ver.out"; fi

# AGORA-1091: a function that keeps a raw-text parameter (its summary's
# `keeps`, not a `sink`) gets no stub: the translation reads `keeps` as a
# `sink`, where nurlc's code keeps a view the caller's binding releases, and a
# stub's signature cannot say what it keeps. nurlc's walk says `keeps` of a raw
# string only where the function's types do not translate (a raw string in a
# struct field), so the walk's word is set here in the core IR, by a nurlc that
# edits `keep`'s `sum` line: three programs that differ in that word alone.
#   escapes=1 (as nurlc says): a stub, accepted with `assumed` claims;
#   keeps=1 (the raw text):    no stub, `unsupported`; and C.Elab.elabIRCond,
#                              asked for the same program with `keep` assumed,
#                              builds no term either (the kernel's mirror);
#   keeps=0 (the Vec):         a stub (only raw text is withheld one);
#   keeps=1 sink=1:            a stub, in both (a raw string the function
#                              takes over is a `sink`, not kept: no view of
#                              it is left in `h`, no `vkeeps` word).
KP="$TMP/keeper"; mkdir -p "$KP"
cat > "$KP/keeper.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ keep ( Vec s ) h s x → v {
    : s a `hi`
    : ~ s y `yo`
    = y a
    ( vec_push [s] h x )
}

@ main → i {
    : ( Vec s ) h ( vec_new [s] )
    : s x ( nurl_str_cat `a heap string` ` long enough to be on the heap` )
    ( keep h x )
    ^ ( vec_len [s] h )
}
EOF3
for kv in k1:keeps=1 k0:keeps=0 ks:keeps=1\\tsink=1; do
    nv=; [ "${kv%%:*}" = ks ] && nv='; s/=:0>1/=:/g'
    printf '#!/bin/sh\nif [ "$1" = --emit-core ]; then "%s" "$@" | sed "/^sum\tkeep\t/ s/escapes=1/%s/%s"; else exec "%s" "$@"; fi\n' \
        "$NURLC" "${kv#*:}" "$nv" "$NURLC" > "$KP/nurlc-${kv%%:*}"
    chmod +x "$KP/nurlc-${kv%%:*}"
done
"$C" certify "$KP/keeper.nu" "${CA[@]}" --out "$KP/esc.cert" > "$KP/esc.out" 2>&1
for v in k1 k0 ks; do
    "$C" certify "$KP/keeper.nu" --nurlc "$KP/nurlc-$v" --formal "$ROOT/formal" --out "$KP/$v.cert" > "$KP/$v.out" 2>&1
done
for v in k1 ks; do
    { echo 'import C.Elab'; "$C" words "$KP/$v.cert/Program.core"; echo; echo '#eval IO.println s!"elabIRCond {(C.Elab.elabIRCond ir [0]).isSome}"'; } > "$KP/${v}elab.lean"
done
k1elab=$(cd "$ROOT/formal" && lake env lean "$KP/k1elab.lean" 2>&1 | tail -1)
kselab=$(cd "$ROOT/formal" && lake env lean "$KP/kselab.lean" 2>&1 | tail -1)
if grep -q "^sum	keep	.*	escapes=1	" "$KP/esc.cert/Program.core" \
    && grep -q "^accepted" "$KP/esc.out" && grep -q "M.safe assumed" "$KP/esc.out" \
    && grep -q '^def assumed : List Nat := \[0\]' "$KP/esc.cert/Program.lean" \
    && grep -q "^sum	keep	.*	keeps=1	" "$KP/k1.cert/Program.core" \
    && grep -q "^unsupported: keep: .*it can not be assumed either (a raw-text parameter the function keeps)" "$KP/k1.out" && ! grep -q "M.safe assumed" "$KP/k1.out" \
    && [ "$k1elab" = "elabIRCond false" ] \
    && grep -q "^sum	keep	.*	keeps=0	" "$KP/k0.cert/Program.core" \
    && grep -q '^def assumed : List Nat := \[0\]' "$KP/k0.cert/Program.lean" \
    && grep -q "^sum	keep	.*	keeps=1	sink=1	" "$KP/ks.cert/Program.core" \
    && grep -q '^def assumed : List Nat := \[0\]' "$KP/ks.cert/Program.lean" \
    && [ "$kselab" = "elabIRCond true" ]
then ok "a raw-text parameter the function keeps gets it no stub, in the translator and in C.Elab (escapes, keeps of a Vec, keeps and sink: a stub)"
else bad "a raw-text parameter the function keeps gets it no stub (elab: $k1elab / $kselab)"; head -3 "$KP/esc.out" "$KP/k1.out" "$KP/k0.out" "$KP/ks.out"; fi

# Conditional refusal: an assumed function beside a buggy non-assumed function
# is still refused by C.certOK2BA (exit 3, no Claims.lean, verifies as refused).
cat > "$CC/cond_refused.nu" <<'EOF3'
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`

@ relabel → v {
    : s a `hi`
    : ~ s x `yo`
    = x a
}

@ main → i {
    ( relabel )
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ( vec_free [i] v )
    ^ ( vec_len [i] v )
}
EOF3
"$C" certify "$CC/cond_refused.nu" "${CA[@]}" --out "$CC/cond_refused.cert" > "$CC/ref.out" 2>&1; crc=$?
"$C" verify "$CC/cond_refused.cert" --formal "$ROOT/formal" > "$CC/ref_v.out" 2>&1; vrc=$?
if [ "$crc" = 3 ] && [ "$vrc" = 0 ] && [ ! -e "$CC/cond_refused.cert/Claims.lean" ] \
    && grep -q "C.certOK2BA is false" "$CC/ref.out"; then
    ok "conditional certificate with a buggy non-assumed function stays refused"
else bad "conditional certificate with a buggy non-assumed function stays refused (crc=$crc vrc=$vrc)"; cat "$CC/ref.out" "$CC/ref_v.out" | head -20; fi

# Tamper 1: an index dropped from `def assumed` in Program.lean.
cp -r "$CC/cond.cert" "$CC/t1.cert"
python3 - "$CC/t1.cert" <<'EOF3'
import hashlib, json, os, re, sys
d = sys.argv[1]
p = os.path.join(d, "Program.lean")
txt = open(p).read()
txt = re.sub(r"^def assumed : List Nat := \[.*\]\n", "", txt, flags=re.M)
open(p, "w").write(txt)
mp = os.path.join(d, "manifest.json")
m = json.load(open(mp))
m["hashes"]["program_lean"] = hashlib.sha256(txt.encode()).hexdigest()
json.dump(m, open(mp, "w"), indent=2)
EOF3
if ! "$C" verify "$CC/t1.cert" --formal "$ROOT/formal" > "$CC/t1.out" 2>&1; then
    ok "conditional tamper: assumed index dropped from Program.lean fails verify"
else bad "conditional tamper: assumed index dropped from Program.lean should fail verify"; fi

# Tamper 2: a stub's body changed (still `.seq _ .panic`, different callees),
# even with Program.lean's hash updated: fails both plain verify and --rebuild.
cp -r "$CC/cond.cert" "$CC/t2.cert"
python3 - "$CC/t2.cert" <<'EOF3'
import hashlib, json, os, sys
d = sys.argv[1]
p = os.path.join(d, "Program.lean")
txt = open(p).read()
assert "(.letcall 0 0 [] .skip)" in txt
txt = txt.replace("(.letcall 0 0 [] .skip)", "(.letcall 0 2 [] .skip)", 1)
open(p, "w").write(txt)
mp = os.path.join(d, "manifest.json")
m = json.load(open(mp))
m["hashes"]["program_lean"] = hashlib.sha256(txt.encode()).hexdigest()
json.dump(m, open(mp, "w"), indent=2)
EOF3
if ! "$C" verify "$CC/t2.cert" --formal "$ROOT/formal" > "$CC/t2.out" 2>&1 \
    && ! "$C" verify "$CC/t2.cert" --formal "$ROOT/formal" --rebuild --nurlc "$NURLC" --stdlib "$ROOT" > "$CC/t2r.out" 2>&1; then
    ok "conditional tamper: stub callees changed fails verify and --rebuild"
else bad "conditional tamper: stub callees changed should fail verify"; fi

# Tamper 3: a stub's hasThru bit flipped (`.edit true` removed), even with
# Program.lean's hash updated: fails both plain verify and --rebuild.
cp -r "$CC/cond.cert" "$CC/t3.cert"
python3 - "$CC/t3.cert" <<'EOF3'
import hashlib, json, os, sys
d = sys.argv[1]
p = os.path.join(d, "Program.lean")
txt = open(p).read()
assert "(.edit true 0 (.trunc (.lit 0)))" in txt
txt = txt.replace("(.edit true 0 (.trunc (.lit 0)))", ".skip", 1)
open(p, "w").write(txt)
mp = os.path.join(d, "manifest.json")
m = json.load(open(mp))
m["hashes"]["program_lean"] = hashlib.sha256(txt.encode()).hexdigest()
json.dump(m, open(mp, "w"), indent=2)
EOF3
if ! "$C" verify "$CC/t3.cert" --formal "$ROOT/formal" > "$CC/t3.out" 2>&1 \
    && ! "$C" verify "$CC/t3.cert" --formal "$ROOT/formal" --rebuild --nurlc "$NURLC" --stdlib "$ROOT" > "$CC/t3r.out" 2>&1; then
    ok "conditional tamper: stub hasThru bit flipped fails verify and --rebuild"
else bad "conditional tamper: stub hasThru bit flipped should fail verify"; fi

# Tamper 4: an assumed-fn:* ledger row dropped from manifest.json.
cp -r "$CC/cond.cert" "$CC/t4.cert"
python3 - "$CC/t4.cert/manifest.json" <<'EOF3'
import json, sys
mp = sys.argv[1]
m = json.load(open(mp))
m["ledger"] = [r for r in m["ledger"] if not r["id"].startswith("assumed-fn:")]
json.dump(m, open(mp, "w"), indent=2)
EOF3
if ! "$C" verify "$CC/t4.cert" --formal "$ROOT/formal" > "$CC/t4.out" 2>&1; then
    ok "conditional tamper: assumed-fn ledger row dropped fails verify"
else bad "conditional tamper: assumed-fn ledger row dropped should fail verify"; fi

# Tamper 5: M.safe status upgraded from assumed to proved in manifest.json.
cp -r "$CC/cond.cert" "$CC/t5.cert"
python3 - "$CC/t5.cert/manifest.json" <<'EOF3'
import json, sys
mp = sys.argv[1]
m = json.load(open(mp))
m["claims"][0]["status"] = "proved"
json.dump(m, open(mp, "w"), indent=2)
EOF3
if ! "$C" verify "$CC/t5.cert" --formal "$ROOT/formal" > "$CC/t5.out" 2>&1; then
    ok "conditional tamper: M.safe upgraded from assumed to proved fails verify"
else bad "conditional tamper: M.safe upgraded from assumed to proved should fail verify"; fi

echo "== 3d. A3 (threaded) conditional certificates (AGORA-1035)"
cat > "$CC/tcond.nu" <<'EOF3'
$ `stdlib/core/io.nu`
$ `stdlib/std/thread.nu`

@ relabel → v {
    : s a `hi`
    : ~ s x `yo`
    = x a
}

@ main → i {
    ( relabel )
    : i n 41
    : ( @ v ) body \ → v { : i m + n 1 }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
EOF3
"$C" certify "$CC/tcond.nu" "${CA[@]}" --out "$CC/tcond.cert" > "$CC/tcert.out" 2>&1; crc=$?
"$C" verify "$CC/tcond.cert" --formal "$ROOT/formal" > "$CC/tver.out" 2>&1; vrc=$?
"$C" verify "$CC/tcond.cert" --formal "$ROOT/formal" --rebuild --nurlc "$NURLC" --stdlib "$ROOT" > "$CC/treb.out" 2>&1; rrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && [ "$rrc" = 0 ] \
    && grep -q "M.safe assumed" "$CC/tcert.out" && grep -q "M.leak assumed" "$CC/tcert.out" && grep -q "M.race assumed" "$CC/tcert.out" \
    && grep -q "term: Cert.elab" "$CC/tcert.out" \
    && [ -e "$CC/tcond.cert/Elab.lean" ] \
    && grep -q "C.Elab.elabIR3Cond ir assumed" "$CC/tcond.cert/Elab.lean" \
    && grep -q "^def spawns : List Nat := \[" "$CC/tcond.cert/Program.lean" \
    && grep -q "^def assumed : List Nat := \[" "$CC/tcond.cert/Program.lean" \
    && grep -q "C.certOK3BA P spawns assumed entry 1" "$CC/tcond.cert/Claims.lean" \
    && python3 - "$CC/tcond.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
cl = {c["id"]: c for c in m["claims"]}
lr = {r["id"]: r for r in m["ledger"]}
row = lr.get("assumed-fn:relabel")
ok = (m["program"]["verdict"] == "accepted"
      and "elab_lean" in m["hashes"]
      and "core-ir-words" in lr and "translation" not in lr
      and cl["M.safe"]["status"] == "assumed" and cl["M.leak"]["status"] == "assumed" and cl["M.race"]["status"] == "assumed"
      and all("assumed-fn:relabel" in cl[k]["premises"] for k in ("M.safe", "M.leak", "M.race"))
      and row is not None and "globsAt" in row["what"] and set(row["claims"]) == {"M.safe", "M.leak", "M.race", "N.cap"}
      and cl["N.cap"]["status"] == "assumed" and "assumed-fn:relabel" in cl["N.cap"]["premises"])
sys.exit(0 if ok else 1)
EOF3
then ok "A3 conditional certificate: M.safe/M.leak/M.race assumed, Cert.elab, verifies (+ --rebuild)"
else bad "A3 conditional certificate: accepted and verifies (crc=$crc vrc=$vrc rrc=$rrc)"; cat "$CC/tcert.out" "$CC/tver.out" "$CC/treb.out" | head -40; fi

cat > "$CC/tcond_refused.nu" <<'EOF3'
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

@ relabel → v {
    : s a `hi`
    : ~ s x `yo`
    = x a
}

@ main → i {
    ( relabel )
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ( vec_free [i] v )
    : i bad ( vec_len [i] v )
    : ( @ v ) body \ → v { : i m + bad 1 }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
EOF3
"$C" certify "$CC/tcond_refused.nu" "${CA[@]}" --out "$CC/tcond_refused.cert" > "$CC/tref.out" 2>&1; crc=$?
"$C" verify "$CC/tcond_refused.cert" --formal "$ROOT/formal" > "$CC/tref_v.out" 2>&1; vrc=$?
if [ "$crc" = 3 ] && [ "$vrc" = 0 ] && [ ! -e "$CC/tcond_refused.cert/Claims.lean" ] \
    && grep -q "C.certOK3BA is false" "$CC/tref.out"; then
    ok "A3 conditional certificate with a buggy non-assumed function stays refused"
else bad "A3 conditional certificate with a buggy non-assumed function stays refused (crc=$crc vrc=$vrc)"; cat "$CC/tref.out" "$CC/tref_v.out" | head -20; fi

# A3 tamper: M.race upgraded from assumed to proved fails verify.
cp -r "$CC/tcond.cert" "$CC/tt1.cert"
python3 - "$CC/tt1.cert/manifest.json" <<'EOF3'
import json, sys
mp = sys.argv[1]
m = json.load(open(mp))
m["claims"][2]["status"] = "proved"
json.dump(m, open(mp, "w"), indent=2)
EOF3
if ! "$C" verify "$CC/tt1.cert" --formal "$ROOT/formal" > "$CC/tt1.out" 2>&1; then
    ok "A3 conditional tamper: M.race upgraded from assumed to proved fails verify"
else bad "A3 conditional tamper: M.race upgraded from assumed to proved should fail verify"; fi
fi

if part B; then   # (to the next `if part`)
echo "== 3d2. a spawned closure's capture given to a sink (AGORA-1368)"
# A spawned closure that gives its one capture to a `sink` parameter is
# accepted conditionally: the capture moves into the environment at the
# spawn and out of it at the one run (the environment an option of the
# capture, the code taking it `inout .replace` and taking the capture out,
# the wrapper calling with `callcE` through a `send:take:` interface).
# `mutex_new` and `Mutex_drop` are assumed (their bodies are not
# translated), so the claims are assumed and the term is the translator's.
CS="$TMP/capsink"; mkdir -p "$CS"
cp packages/nurl-cert/tests/thread_capture_given_to_a_sink.nu "$CS/"
"$C" certify "$CS/thread_capture_given_to_a_sink.nu" "${CA[@]}" --out "$CS/pos.cert" > "$CS/pos.out" 2>&1; crc=$?
"$C" verify "$CS/pos.cert" --formal "$ROOT/formal" > "$CS/pos_v.out" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] \
    && grep -q "^accepted" "$CS/pos.out" \
    && grep -q "M.safe assumed" "$CS/pos.out" && grep -q "M.leak assumed" "$CS/pos.out" \
    && grep -q "M.race assumed" "$CS/pos.out" \
    && grep -q "C.certOK3BA P spawns assumed entry 1" "$CS/pos.cert/Claims.lean" \
    && python3 - "$CS/pos.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
cl = {c["id"]: c for c in m["claims"]}
ok = (m["program"]["verdict"] == "accepted"
      and cl["M.safe"]["status"] == "assumed" and cl["M.leak"]["status"] == "assumed"
      and cl["M.race"]["status"] == "assumed"
      and "assumed-fn:mutex_new" in cl["M.safe"]["premises"]
      and "assumed-fn:Mutex_drop" in cl["M.safe"]["premises"]
      and st.get("main") == "conditional" and st.get("__closure_1") == "conditional"
      and {r["id"] for r in m["ledger"]} >= {"assumed-fn:mutex_new", "assumed-fn:Mutex_drop"})
sys.exit(0 if ok else 1)
EOF3
then ok "spawned closure's capture given to a sink: accepted conditionally, verifies"
else bad "spawned closure's capture given to a sink: accepted and verifies (crc=$crc vrc=$vrc)"; cat "$CS/pos.out" "$CS/pos_v.out" | head -40; fi

# (AGORA-1840) Two captures given to `sink` parameters in one spawned
# closure: each an option of its own in the environment.
cp packages/nurl-cert/tests/thread_two_captures_given_to_sinks.nu "$CS/"
"$C" certify "$CS/thread_two_captures_given_to_sinks.nu" "${CA[@]}" --out "$CS/two.cert" > "$CS/two.out" 2>&1; crc=$?
"$C" verify "$CS/two.cert" --formal "$ROOT/formal" > "$CS/two_v.out" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "^accepted" "$CS/two.out" \
    && python3 -c 'import json, sys; m = json.load(open(sys.argv[1])); sys.exit(0 if all(f["status"] == "conditional" for f in m["coverage"]["functions"]) else 1)' "$CS/two.cert/manifest.json"; then
    ok "two captures given to sinks in one spawned closure: accepted, the closure translated, verifies (AGORA-1840)"
else bad "two captures given to sinks in one spawned closure (crc=$crc vrc=$vrc)"; cat "$CS/two.out" "$CS/two_v.out" | head -20; fi
# Negative control: one of them used after the closure was made, whose
# environment owns it.
cp packages/nurl-cert/tests/thread_capture_given_to_a_sink_then_used_refused.nu "$CS/"
"$C" certify "$CS/thread_capture_given_to_a_sink_then_used_refused.nu" "${CA[@]}" --out "$CS/neg.cert" > "$CS/neg.out" 2>&1; crc=$?
"$C" verify "$CS/neg.cert" --formal "$ROOT/formal" > "$CS/neg_v.out" 2>&1; vrc=$?
if [ "$crc" = 3 ] && [ "$vrc" = 0 ] && [ ! -e "$CS/neg.cert/Claims.lean" ] \
    && grep -q "C.certOK3BA is false" "$CS/neg.out"; then
    ok "a capture given to a sink in a spawned closure, then used where it was made, stays refused"
else bad "a capture given to a sink, then used, should stay refused (crc=$crc vrc=$vrc)"; cat "$CS/neg.out" "$CS/neg_v.out" | head -20; fi

fi

echo "== 3e. N.cap: which functions a run can enter, and what they reach (AGORA-1013)"
if part A; then   # (to the next `if part`)
# Every accepted certify program proves N.cap (Caps.lean, Cert.n_cap on the
# standard axioms), every refused one leaves it open with no Caps.lean.
if python3 - "$TMP"/progs/*/*.cert <<'EOF2'
import json, os, sys
bad = []
for b in sys.argv[1:]:
    m = json.load(open(os.path.join(b, "manifest.json")))
    n = [c for c in m["claims"] if c["id"] == "N.cap"]
    caps = os.path.exists(os.path.join(b, "Caps.lean"))
    if m["program"]["verdict"] == "accepted":
        good = (len(n) == 1 and n[0]["status"] == "proved" and caps and "capabilities" in m
                and n[0]["axioms"] and set(n[0]["axioms"]) <= {"propext", "Classical.choice", "Quot.sound"})
    else:
        good = len(n) == 1 and n[0]["status"] == "open" and not caps and "capabilities" not in m
    if not good:
        bad.append(os.path.basename(b))
if bad: print("        " + " ".join(bad))
sys.exit(1 if bad else 0)
EOF2
then ok "every accepted certify program proves N.cap; every refused one leaves it open"
else bad "every accepted certify program proves N.cap; every refused one leaves it open"; fi
fi
if part B; then   # (to the next `if part`)

# Seeded programs: the classes are exactly what the calls a run can make
# reach. A print in main, behind a closure, in a destructor and in a
# spawned thread is there (with a chain through the function that makes
# it); a print in a function nothing calls is not, and that function is
# not in the list.
printf '@ main → i {\n    : i a 40\n    ^ + a 2\n}\n' > "$NC/pure.nu"
printf '@ main → i {\n    ( nurl_println `hello` )\n    ^ 0\n}\n' > "$NC/prints.nu"
printf '@ main → i {\n    : ( @ v ) say \\ → v { ( nurl_println `from a closure` ) }\n    ( say )\n    ^ 0\n}\n' > "$NC/closure.nu"
printf '@ say → v { ( nurl_println `never` ) }\n\n@ main → i {\n    : i a 40\n    ^ + a 2\n}\n' > "$NC/unreached.nu"
printf '@ main → i {\n    : ( @ v ) say \\ → v { ( nurl_println `from a closure` ) }\n    ( nurl_println `not called` )\n    ^ 0\n}\n' > "$NC/uncalled.nu"
printf '$ `stdlib/std/thread.nu`\n\n@ main → i {\n    : ( @ v ) body \\ → v { ( nurl_println_int 7 ) }\n    : !Thread ThreadErr r ( thread_spawn_owned body )\n    ^ ?? r { T t → ( thread_join t ) F _ → 1 }\n}\n' > "$NC/thread.nu"
cp tools/ncore/certify/destructor_reads_a_view_of_a_live_source.nu "$NC/dtor.nu"
for n in pure prints closure uncalled unreached thread dtor; do
    "$C" certify "$NC/$n.nu" "${CA[@]}" > "$NC/$n.out" 2>&1 || true
done
if python3 - "$NC" <<'EOF2'
import json, os, sys
d = sys.argv[1]
def caps(n):
    m = json.load(open(os.path.join(d, n + ".cert", "manifest.json")))
    nc = [c for c in m["claims"] if c["id"] == "N.cap"][0]
    if nc["status"] != "proved":
        return None
    c = m["capabilities"]
    names = {f["index"]: f["name"] for f in c["functions"]}
    chains = {w["class"]: w["chain"] for w in c["classes"]}
    return set(chains), names, chains, nc["sentence"]["en"]
want = {
    "pure": lambda s, names, ch, en: "stdio.out" not in s and "write to standard output" in en.split("It never:")[1],
    "prints": lambda s, names, ch, en: "stdio.out" in s and ch["stdio.out"][-1].startswith("nurl_println ")
              and en.startswith("Outside its own memory it can only: write to standard output"),
    "closure": lambda s, names, ch, en: "stdio.out" in s and any(x.startswith("__closure_") for x in ch["stdio.out"]),
    "unreached": lambda s, names, ch, en: "stdio.out" not in s and "say" not in names.values(),
    "thread": lambda s, names, ch, en: "stdio.out" in s and "thread" in s and any(x.startswith("__closure_") for x in ch["stdio.out"]),
    "dtor": lambda s, names, ch, en: "stdio.out" in s and ch["stdio.out"][0].startswith("drop__W "),
}
bad = []
for n, f in want.items():
    r = caps(n)
    if r is None or not f(*r):
        bad.append(n)
if bad: print("        " + " ".join(bad))
sys.exit(1 if bad else 0)
EOF2
then ok "seeded programs: a print in main, a closure, a destructor and a thread is claimed; one nothing calls is not"
else bad "seeded programs get exactly the classes their reachable calls reach"; fi
for n in pure prints closure uncalled unreached thread dtor; do
    "$C" verify "$NC/$n.cert" --formal "$ROOT/formal" > "$NC/$n.vout" 2>&1 \
        || { bad "$n's N.cap bundle verifies"; grep -v '^  ok' "$NC/$n.vout" | head -5; }
done
ok "the seeded N.cap bundles verify"

# (AGORA-1187) A recursive enum, one holding itself under a `Vec`, is A2's
# `mus`, its literal folded in: Lean checks the term, not the translation
# alone. `width` matches the tag down the chain of sums and lends each
# payload where its arm matched; both functions are proved, and the bundle
# verifies.
RT="$TMP/rectree"; rm -rf "$RT"; mkdir -p "$RT"
cat > "$RT/tree.nu" <<'EOF3'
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
EOF3
"$C" certify "$RT/tree.nu" "${CA[@]}" > "$RT/certify.out" 2>&1; rc=$?
"$C" verify "$RT/tree.cert" --formal "$ROOT/formal" > "$RT/verify.out" 2>&1; vrc=$?
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q '"verdict": "accepted"' "$RT/tree.cert/manifest.json" \
    && python3 -c 'import json, sys; m = json.load(open(sys.argv[1])); sys.exit(0 if sorted((f["name"], f["status"]) for f in m["coverage"]["functions"]) == [("main", "proved"), ("width", "proved")] else 1)' "$RT/tree.cert/manifest.json" \
    && grep -q '(.mus ' "$RT/tree.cert/Program.lean" && grep -q '\.fold ' "$RT/tree.cert/Program.lean"; then
    ok "a recursive enum's term (mus, its literal folded) is checked by Lean: width and main proved, the bundle verifies (AGORA-1187)"
else bad "a recursive enum's term is checked by Lean (certify rc $rc, verify rc $vrc)"; head -5 "$RT/certify.out" "$RT/verify.out"; fi

# A program that writes a file and one that opens a network connection
# (AGORA-1038, AGORA-1044): stdlib's file and network calls return a result
# (`!v IoErr`, `!TcpConn NetErr`), translated as `sum E T` with the error
# enum an integer. A library callee whose stub can be built is taken in,
# assumed (AGORA-1187: `write_file`), else the helper calling it is; either
# way the bundles are conditional, and N.cap names the classes the calls
# reach, with the chain from the function a run enters to the runtime.
cat > "$NC/fwrite.nu" <<'EOF3'
$ `stdlib/std/fs.nu`

@ save → i {
    ?? ( write_file `out.txt` `hello` ) {
        T _ → { ^ 0 }
        F _ → { ^ 1 }
    }
}

@ main → i {
    ^ ( save )
}
EOF3
cat > "$NC/netc.nu" <<'EOF3'
$ `stdlib/std/net.nu`

@ ping → i {
    ?? ( tcp_connect `example.org` 80 ) {
        T c → {
            ( tcp_close_conn c )
            ^ 0
        }
        F _ → { ^ 1 }
    }
}

@ main → i {
    ^ ( ping )
}
EOF3
# A construct N.cap does not reach yet fails closed (AGORA-1038): a foreign
# call reached through a `dyn` method (its `virt` call, and the `%dyn.T` type,
# are not translated): `announce` has no term, `main` is an open stub, and the
# claim still names standard output, by the method's body (AGORA-1644); so
# it does where that runs while a global is made that has no term (`dynu`).
# Where nothing of the program has a term (`none`), it is `unsupported`, N.cap stays open, and the bundle claims no capabilities and
# holds no Caps.lean. (AGORA-1639) One in a
# module global's initialiser is N.cap's: `main` does nothing, `mk` prints,
# and the claim names standard output, by `mk`.
cat > "$NC/dynp.nu" <<'EOF3'
% Speaker [T] {
    @ speak T self i volume → i
}

: Dog { i pitch }

% Speaker Dog { @ speak Dog d i volume → i {
    ( nurl_println `woof` )
    ^ + . d pitch volume
} }

@ announce %Speaker s i v → i { ^ ( speak s v ) }

@ main → i {
    : Dog d @ Dog { 3 }
    ^ ( announce ( dyn Speaker d ) 1 )
}
EOF3
cat > "$NC/globp.nu" <<'EOF3'
$ `stdlib/std/thread.nu`

@ mk → ( Locked i ) {
    ( nurl_println `init` )
    ^ ( locked_new [i] 5 )
}

: ( Locked i ) g ( mk )

@ main → i {
    ^ 0
}
EOF3
{ echo '$ `stdlib/std/thread.nu`'; sed 's/^@ main → i {$/@ mk → ( Locked i ) { ^ ( locked_new [i] ( announce ( dyn Speaker @ Dog { 1 } ) 1 ) ) }\n\n: ( Locked i ) g ( mk )\n\n@ main → i {/' "$NC/dynp.nu"; } > "$NC/dynu.nu"
"$C" certify "$NC/dynp.nu" "${CA[@]}" > "$NC/dynp.out" 2>&1; crc=$?
"$C" verify "$NC/dynp.cert" --formal "$ROOT/formal" > "$NC/dynp.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && python3 - "$NC/dynp.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
nc = [c for c in m["claims"] if c["id"] == "N.cap"][0]
cl = {c["class"]: c["chain"] for c in m["capabilities"]["classes"]}
sys.exit(0 if nc["status"] == "assumed" and any("speak__Dog" in x for x in cl["stdio.out"]) else 1)
EOF3
then ok "dynp: what a dyn method prints is N.cap's, though its caller has no term (AGORA-1644)"
else bad "dynp: N.cap of a dyn method (rc $crc, $vrc)"; tail -3 "$NC/dynp.out"; fi
"$C" certify "$NC/dynu.nu" "${CA[@]}" > "$NC/dynu.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && python3 - "$NC/dynu.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
cl = {c["class"]: c["chain"] for c in m["capabilities"]["classes"]}
sys.exit(0 if any("speak__Dog" in x for x in cl["stdio.out"]) else 1)
EOF3
then ok "dynu: what a dyn method prints while a global with no term is made is N.cap's (AGORA-1644)"
else bad "dynu: N.cap of a global's maker with no term (rc $crc)"; tail -3 "$NC/dynu.out"; fi
cat > "$NC/none.nu" <<'EOF3'
unsafe @ raw_of * u p → *u { ( nurl_println `raw` ) ^ p }

unsafe @ main → i {
    : *u p ( raw_of # *u `a` )
    ^ # i . p 0
}
EOF3
"$C" certify "$NC/none.nu" "${CA[@]}" > "$NC/none.out" 2>&1 || true
if [ ! -e "$NC/none.cert/Caps.lean" ] && python3 - "$NC/none.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
nc = [c for c in m["claims"] if c["id"] == "N.cap"]
sys.exit(0 if m["program"]["verdict"] == "unsupported" and len(nc) == 1 and nc[0]["status"] == "open"
         and "capabilities" not in m else 1)
EOF3
then ok "a program of which nothing has a term: N.cap fails closed (unsupported, open, no capabilities)"
else bad "a program of which nothing has a term: N.cap fails closed"; tail -3 "$NC/none.out"; fi
"$C" certify "$NC/globp.nu" "${CA[@]}" > "$NC/globp.out" 2>&1; crc=$?
"$C" verify "$NC/globp.cert" --formal "$ROOT/formal" > "$NC/globp.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && python3 - "$NC/globp.cert/manifest.json" "$NC/globp.cert/Caps.lean" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1])); caps = json.dumps(m["capabilities"])
sys.exit(0 if "stdio.out" in caps and "C.capsOKGB P globals entry runs" in open(sys.argv[2]).read() else 1)
EOF3
then ok "globp: what a global's initialiser may do is N.cap's (AGORA-1639)"
else bad "globp: N.cap of a global's initialiser (AGORA-1639, rc $crc, $vrc)"; tail -3 "$NC/globp.out"; fi
# A function of the program's own that takes a result and matches it is
# translated (`(.sum .int .int)`, `.isl`, `.getl`, `.getr`) and checked by the
# kernel; only `main`, which calls write_file, is assumed. `code`'s body, its
# arms lending the payload (`.getl`, `.getr`, AGORA-1196), is placed in its
# graph: Drops.lean embeds it.
cat > "$NC/rmatch.nu" <<'EOF3'
$ `stdlib/std/fs.nu`

@ code !v IoErr r → i {
    ?? r {
        T _ → { ^ 0 }
        F _ → { ^ 1 }
    }
}

@ main → i {
    ^ ( code ( write_file `out.txt` `hi` ) )
}
EOF3
"$C" certify "$NC/rmatch.nu" "${CA[@]}" > "$NC/rmatch.out" 2>&1; crc=$?
"$C" verify "$NC/rmatch.cert" --formal "$ROOT/formal" > "$NC/rmatch.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe assumed" "$NC/rmatch.out" \
    && grep -q "params := \[(.inp, (.sum .int .int))\]" "$NC/rmatch.cert/Program.lean" \
    && grep -q "(.getl 0)" "$NC/rmatch.cert/Program.lean" && grep -q "(.getr 0)" "$NC/rmatch.cert/Program.lean" \
    && grep -q "^-- embedded: __nurl_fn.code " "$NC/rmatch.cert/Drops.lean" \
    && grep -q "assumed-fn:write_file" "$NC/rmatch.cert/manifest.json" && grep -q "term: Cert.elab" "$NC/rmatch.out" \
    && python3 - "$NC/rmatch.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
sys.exit(0 if st.get("code") == "conditional" and st.get("main") == "conditional" else 1)
EOF3
then ok "a function matching a result is translated and checked; only the library function it calls is assumed"
else bad "a function matching a result is translated and checked (certify rc $crc, verify rc $vrc)"; tail -3 "$NC/rmatch.out"; fi
# (AGORA-1270) A library function handing back static text (`→ s`,
# `ret_unowned=1`, `rviews=:`) is a stub whose result is a view lending
# nothing, and its callers translate: Cert.elab proves the kernel builds the
# same term.
cp packages/nurl-cert/tests/static_text_from_a_library_function.nu "$NC/"
"$C" certify "$NC/static_text_from_a_library_function.nu" "${CA[@]}" > "$NC/stat.out" 2>&1; crc=$?
"$C" verify "$NC/static_text_from_a_library_function.cert" --formal "$ROOT/formal" > "$NC/stat.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe assumed" "$NC/stat.out" && grep -q "term: Cert.elab" "$NC/stat.out" \
    && grep -q "assumed-fn:parse_err_msg" "$NC/static_text_from_a_library_function.cert/manifest.json" \
    && grep -q "assumed-fn:io_err_msg" "$NC/static_text_from_a_library_function.cert/manifest.json" \
    && [ "$(grep -c "resTy := (.slice .int), resOwn := false, lends := \[\], rholds := \[\]" "$NC/static_text_from_a_library_function.cert/Program.lean")" = 2 ] \
    && python3 - "$NC/static_text_from_a_library_function.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
sys.exit(0 if all(st.get(n) == "conditional" for n in ("show", "both", "main")) else 1)
EOF3
then ok "a library function handing back static text is a stub returning a view that lends nothing; its callers translate, Cert.elab (AGORA-1270)"
else bad "a library function handing back static text: callers translate (AGORA-1270, certify rc $crc, verify rc $vrc)"; tail -4 "$NC/stat.out"; fi
# (AGORA-1187) A library function whose own body calls another function the
# program takes in (elapsed_ms_since calls monotonic_ns, which main calls
# too) is a stub that names that callee, so its callers translate: before,
# it was left out of the program and a call of it refused.
cp packages/nurl-cert/tests/library_function_calling_another_taken_in.nu "$NC/"
"$C" certify "$NC/library_function_calling_another_taken_in.nu" "${CA[@]}" > "$NC/lcall.out" 2>&1; crc=$?
"$C" verify "$NC/library_function_calling_another_taken_in.cert" --formal "$ROOT/formal" > "$NC/lcall.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe assumed" "$NC/lcall.out" && grep -q "term: Cert.elab" "$NC/lcall.out" \
    && grep -q "assumed-fn:elapsed_ms_since" "$NC/library_function_calling_another_taken_in.cert/manifest.json" \
    && grep -qE "body := \(\.seq \(\.letcall 0 [0-9]+ \[\] \.skip\) \.panic\)" "$NC/library_function_calling_another_taken_in.cert/Program.lean" \
    && python3 - "$NC/library_function_calling_another_taken_in.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
sys.exit(0 if st.get("waited") == "conditional" and st.get("main") == "conditional" else 1)
EOF3
then ok "a library function calling another the program takes in is a stub naming it; its callers translate, Cert.elab (AGORA-1187)"
else bad "a library function calling another taken in: callers translate (AGORA-1187, certify rc $crc, verify rc $vrc)"; tail -4 "$NC/lcall.out"; fi
# (AGORA-1197) vec_get answers per call (`retdyn`): its element lent, or a
# `None` it makes, which holds nothing (no `retost`). Its stub is the lend it
# is on the other calls, from inside the elements (AGORA-2101), and its
# callers translate. pick's owned answer is a
# fresh String (`retost=1`): read through an owner cell main hands it
# (A2/DynCell.lean, AGORA-1286); keep hands pick's result back, and the call
# gets keep's own cell (AGORA-1625). The kernel makes the whole term.
cp packages/nurl-cert/tests/option_lent_per_call.nu packages/nurl-cert/tests/owned_or_lent_per_call.nu "$NC/"
"$C" certify "$NC/option_lent_per_call.nu" "${CA[@]}" > "$NC/olpc.out" 2>&1; crc=$?
"$C" verify "$NC/option_lent_per_call.cert" --formal "$ROOT/formal" > "$NC/olpc.vout" 2>&1; vrc=$?
"$C" certify "$NC/owned_or_lent_per_call.nu" "${CA[@]}" > "$NC/oolpc.out" 2>&1; nrc=$?
"$C" verify "$NC/owned_or_lent_per_call.cert" --formal "$ROOT/formal" > "$NC/oolpc.vout" 2>&1; nvrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && [ "$nrc" = 0 ] && [ "$nvrc" = 0 ] && grep -q "M.safe assumed" "$NC/olpc.out" \
    && grep -q "retdyn=1" "$NC/option_lent_per_call.cert/Program.core" && ! grep -q "retost=" "$NC/option_lent_per_call.cert/Program.core" \
    && grep -q "resTy := (.sum .int (.vec .int)), resOwn := false, lends := \[(0, .inner)\]" "$NC/option_lent_per_call.cert/Program.lean" \
    && grep -q "^accepted" "$NC/oolpc.out" && grep -q "term: Cert.elab" "$NC/oolpc.out" \
    && grep -q "((.inout .replace), (.sum .int (.vec .int)))\], resTy := (.vec .int), resOwn := false, lends := \[(0, .view), (0, .self), (2, .inner)\]" "$NC/owned_or_lent_per_call.cert/Program.lean" \
    && python3 - "$NC/option_lent_per_call.cert/manifest.json" "$NC/owned_or_lent_per_call.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
o = {f["name"]: f for f in json.load(open(sys.argv[2]))["coverage"]["functions"]}
ok = all(st.get(n) == "conditional" for n in ("first_len", "main"))
ok = ok and all(o[n]["status"] == "proved" for n in ("pick", "keep", "main"))
sys.exit(0 if ok else 1)
EOF3
then ok "a result answered per call whose owned answer holds nothing is the lend it is; one handing over storage is read through an owner cell its caller hands it, its own where it hands the answer on (AGORA-1197, AGORA-1286, AGORA-1625)"
else bad "a result answered per call (AGORA-1197, AGORA-1286, certify rc $crc, verify rc $vrc, owner cell rc $nrc/$nvrc)"; tail -4 "$NC/olpc.out" "$NC/oolpc.out"; fi
# (AGORA-1284) read_file_bytes answers per call: a fresh Vec it hands over
# (`retost`), or an error literal that holds nothing and lends no parameter
# (no lend key): its result is the owned one it is, and callers translate,
# the kernel's term the translator's (Cert.elab)
cp packages/nurl-cert/tests/owned_per_call_or_holding_nothing.nu "$NC/"
"$C" certify "$NC/owned_per_call_or_holding_nothing.nu" "${CA[@]}" > "$NC/opch.out" 2>&1; crc=$?
"$C" verify "$NC/owned_per_call_or_holding_nothing.cert" --formal "$ROOT/formal" > "$NC/opch.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe assumed" "$NC/opch.out" && grep -q "term: Cert.elab" "$NC/opch.out" \
    && grep -q "retdyn=1.*retost=1" "$NC/owned_per_call_or_holding_nothing.cert/Program.core" \
    && grep -q "resTy := (.sum .int (.vec .int)), resOwn := true, lends := \[\]" "$NC/owned_per_call_or_holding_nothing.cert/Program.lean"; then
    ok "a result answered per call whose other answers hold nothing and lend nothing is the owned one it is; its callers translate (AGORA-1284)"
else bad "a result answered per call, owned or holding nothing (AGORA-1284, certify rc $crc, verify rc $vrc)"; tail -4 "$NC/opch.out"; fi
# A `?` / `??` of raw text whose arms are literals: nurlc's core IR shows
# each arm's literal (`assign vJ use c`), and the join is a view of static
# text (Rhs.slit), printed, handed back, or handed back through a binding
# of it; every function proved, where they were left to stubs (AGORA-1187)
cp packages/nurl-cert/tests/raw_text_join_of_literals.nu "$NC/"
"$C" certify "$NC/raw_text_join_of_literals.nu" "${CA[@]}" > "$NC/rtj.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/rtj.out" | grep -q "^accepted" \
    && python3 - "$NC/raw_text_join_of_literals.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
fs = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
ms = [c for c in m["claims"] if c["id"] == "M.safe"][0]
sys.exit(0 if ms["status"] == "proved" and all(fs.get(n) == "proved" for n in ("pb", "name", "name2", "main")) else 1)
EOF3
then ok "raw text joined from literals is a view of static text: printed, handed back, aliased, every function proved (AGORA-1187)"
else bad "raw text joined from literals (AGORA-1187, certify rc $crc)"; head -3 "$NC/rtj.out"; fi
# A closure whose code hands a Vec of its own to a function its stub takes to
# change it through a borrow (vec_reverse of a Vec of Strings: AGORA-1298's
# libNoThruB takes only a String or a Vec of numbers for a buffer changed as
# its own) is through-changing code (A2's ThruFn); its type's interface says
# it may too (a body, never run, that changes a buffer of its own through a
# borrow), as Implements asks, where the checker refused every such closure
# (AGORA-1187)
cp packages/nurl-cert/tests/closure_code_changes_through_a_borrow.nu "$NC/"
"$C" certify "$NC/closure_code_changes_through_a_borrow.nu" "${CA[@]}" > "$NC/cct.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/cct.out" | grep -q "^accepted" \
    && grep -q '(.inp, (.fn \[[0-9]*\] .any)), (.inp, (.vec .int))\], resTy := (.vec .int)' "$NC/closure_code_changes_through_a_borrow.cert/Program.lean" \
    && grep -A1 '(.inp, (.fn \[[0-9]*\] .any)), (.inp, (.vec .int))\], resTy := (.vec .int)' "$NC/closure_code_changes_through_a_borrow.cert/Program.lean" | grep -q '(.edit true '
then ok "a closure whose code changes a buffer through a borrow: its interface may too, accepted (AGORA-1187)"
else bad "a closure whose code changes a buffer through a borrow (AGORA-1187, certify rc $crc)"; head -3 "$NC/cct.out"; fi
# A closure whose code changes a struct it is handed (AGORA-1553): its
# type's interface takes the struct inout, as a function does (AGORA-2252: its
# field's own buffer moves, `.drop`; of a code with captures too, which are
# numbered before its parameter). Read afresh
# after the call, accepted; through a view held over it (nurlc refuses it),
# refused, where the interface took the struct read only and the program
# was accepted on an assumption its closure does not keep.
cp packages/nurl-cert/tests/closure_changes_a_struct_it_is_handed.nu tools/fuzz/holes/closure_local_growing_a_field_of_its_parameter.nu "$NC/"
"$C" certify "$NC/closure_changes_a_struct_it_is_handed.nu" "${CA[@]}" > "$NC/ccs.out" 2>&1; crc=$?
sed 's/^    : ( @ v App ) g/    : i k ( nurl_str_len `abc` )\n&/; s/^        ( string_push_str nm `bcd` )/        ( string_push_str nm ? > k 9 `b` `bcd` )/' "$NC/closure_changes_a_struct_it_is_handed.nu" > "$NC/ccs_cap.nu"
"$C" certify "$NC/ccs_cap.nu" "${CA[@]}" > "$NC/ccsc.out" 2>&1; cprc=$?
"$C" certify "$NC/closure_local_growing_a_field_of_its_parameter.nu" "${CA[@]}" > "$NC/ccv.out" 2>&1; vrc=$?
if [ "$crc" = 0 ] && head -1 "$NC/ccs.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/ccs.out" \
    && grep -q '(.inp, (.fn \[[0-9]*\] .any)), ((.inout .drop), (.prod (.vec .int) .int))\]' "$NC/closure_changes_a_struct_it_is_handed.cert/Program.lean" \
    && [ "$cprc" = 0 ] && grep -q "term: Cert.elab" "$NC/ccsc.out" && grep -q '(.inp, (.fn \[[0-9]*\] .any)), ((.inout .drop), (.prod (.vec .int) .int))\]' "$NC/ccs_cap.cert/Program.lean" \
    && [ "$vrc" = 3 ] && head -1 "$NC/ccv.out" | grep -q "^refused"
then ok "a closure whose code changes a struct it is handed: accepted, and refused with a view of it held over the call (AGORA-1553)"
else bad "a closure whose code changes a struct it is handed (AGORA-1553, certify rc $crc, $cprc, $vrc)"; head -2 "$NC/ccs.out" "$NC/ccsc.out" "$NC/ccv.out"; fi
# The standard library's Shared T is A3.5's cell share: a handle keeping
# its state in an rcbox (dist/ring's Ring) is translated, the program
# accepted with every own function conditional; one whose payload holds a
# view is left out with its reason, not refused (AGORA-1187)
for n in shared_handle_is_a_cell shared_handle_of_a_view_left_out; do
    cp packages/nurl-cert/tests/$n.nu "$NC/"
    "$C" certify "$NC/$n.nu" "${CA[@]}" > "$NC/$n.out" 2>&1; echo $? > "$NC/$n.rc"
done
if [ "$(cat "$NC/shared_handle_is_a_cell.rc")" = 0 ] && head -1 "$NC/shared_handle_is_a_cell.out" | grep -q "^accepted" \
    && grep -q '(.cell ' "$NC/shared_handle_is_a_cell.cert/Program.lean" \
    && python3 - "$NC/shared_handle_is_a_cell.cert/manifest.json" "$NC/shared_handle_of_a_view_left_out.cert/manifest.json" <<'EOF3'
import json, sys
a = json.load(open(sys.argv[1]))
b = json.load(open(sys.argv[2]))
ok_a = all(f["status"] == "conditional" for f in a["coverage"]["functions"])
fb = {f["name"]: f for f in b["coverage"]["functions"]}
why = {"hold": "a payload a cell may not hold", "hold_raw": "raw text in a cell's payload", "hold_node": "recursive"}
ok_b = b["program"]["verdict"] != "refused" and all(n in fb and fb[n]["status"] == "unsupported"
    and w in fb[n].get("reason", "") for n, w in why.items())
sys.exit(0 if ok_a and ok_b else 1)
EOF3
then ok "Shared T is a cell share: a Ring handle's program accepted; a payload holding a view, raw text, or itself left out with its reason (AGORA-1187)"
else bad "Shared T as a cell share (AGORA-1187)"; head -3 "$NC/shared_handle_is_a_cell.out" "$NC/shared_handle_of_a_view_left_out.out"; fi
# A match on an enum whose variants carry nothing: its arms a chain of
# choices (`.ite .any`), a default run where a variant has none; every
# function proved (AGORA-1187)
cp packages/nurl-cert/tests/plain_enum_matched.nu "$NC/"
"$C" certify "$NC/plain_enum_matched.nu" "${CA[@]}" > "$NC/pem.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/pem.out" | grep -q "^accepted" \
    && python3 - "$NC/plain_enum_matched.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
fs = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
sys.exit(0 if all(fs.get(n) == "proved" for n in ("name", "code", "main")) else 1)
EOF3
then ok "a match on an enum whose variants carry nothing: a chain of choices, every function proved (AGORA-1187)"
else bad "a match on an enum whose variants carry nothing (AGORA-1187, certify rc $crc)"; head -3 "$NC/pem.out"; fi
# A value holding a closure, where the function copies no closure into or
# out of a value (nurlc's nurl_closure_own_copy, which the core IR does not
# show): `.fn` inside a struct, translated; one reading the closure out of
# the struct, a copy, left out with its reason, not refused (AGORA-1293)
cp packages/nurl-cert/tests/closure_held_in_a_value_not_copied.nu "$NC/"
"$C" certify "$NC/closure_held_in_a_value_not_copied.nu" "${CA[@]}" > "$NC/chv.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/chv.out" | grep -q "^accepted" \
    && python3 - "$NC/closure_held_in_a_value_not_copied.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
f = {x["name"]: x for x in m["coverage"]["functions"]}
ok = all(f[n]["status"] == "conditional" for n in ("run", "main")) and f["peek"]["status"] == "unsupported" \
    and "a closure inside a value" in f["peek"].get("reason", "")
sys.exit(0 if ok else 1)
EOF3
then ok "a value holding a closure no function copies: translated; a read of the closure out of it left out (AGORA-1293)"
else bad "a value holding a closure (AGORA-1293, certify rc $crc)"; head -3 "$NC/chv.out"; fi
# A Shared handle whose payload C.Elab reads too (a PNCounter: Vecs of
# numbers): both translators read it as a cell share, and the kernel builds
# the term (Cert.elab); the bundle verifies (AGORA-1187)
cp packages/nurl-cert/tests/shared_counter_is_a_cell.nu "$NC/"
"$C" certify "$NC/shared_counter_is_a_cell.nu" "${CA[@]}" > "$NC/scc.out" 2>&1; crc=$?
"$C" verify "$NC/shared_counter_is_a_cell.cert" --formal "$ROOT/formal" > "$NC/scc.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/scc.out" | grep -q "^accepted" \
    && grep -q "term: Cert.elab" "$NC/scc.out" && grep -q "(.cell " "$NC/shared_counter_is_a_cell.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if "enc-cells" in [r["id"] for r in m["ledger"]] and all("enc-cells" in c["premises"] for c in m["claims"] if c["id"] in ("M.safe","M.leak")) else 1)' "$NC/shared_counter_is_a_cell.cert/manifest.json"; then
    ok "a Shared handle both translators read as a cell share: Cert.elab, its ledger row enc-cells, the bundle verifies (AGORA-1187)"
else bad "a Shared handle as a cell share in C.Elab (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -4 "$NC/scc.out"; fi
# A field holding a number handed to a call: its projection, read where it
# is handed on; weight, show and main proved (AGORA-1187)
cp packages/nurl-cert/tests/number_field_handed_on.nu "$NC/"
"$C" certify "$NC/number_field_handed_on.nu" "${CA[@]}" > "$NC/nfh.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/nfh.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/nfh.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("weight","show","report","main")) else 1)' "$NC/number_field_handed_on.cert/manifest.json"
then ok "a field holding a number handed to a call or written out: its projection, every function proved (AGORA-1187)"
else bad "a field holding a number handed to a call (AGORA-1187, certify rc $crc)"; head -3 "$NC/nfh.out"; fi
# (AGORA-1187) A closure hands back a response a function made: nurlc's
# value clone of the result (`nurl_strdup` of a struct) is a deep copy, the
# headers' Vec copied element by element, each struct part by part (`.fst`,
# `.snd`, `.pair`); the closure's interface makes a fresh struct result.
cp packages/nurl-cert/tests/closure_hands_back_a_vec_of_structs.nu "$NC/"
"$C" certify "$NC/closure_hands_back_a_vec_of_structs.nu" "${CA[@]}" > "$NC/cvs.out" 2>&1; crc=$?
"$C" verify "$NC/closure_hands_back_a_vec_of_structs.cert" --formal "$ROOT/formal" > "$NC/cvs.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/cvs.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/cvs.out" \
    && grep -q "call nurl_strdup 1" "$NC/closure_hands_back_a_vec_of_structs.cert/Program.core" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("handle","__closure_1","main")) else 1)' "$NC/closure_hands_back_a_vec_of_structs.cert/manifest.json"
then ok "a closure handing back a struct of a Vec of structs: its value clone a deep copy, every function proved (AGORA-1187)"
else bad "a closure handing back a struct of a Vec of structs (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/cvs.out"; fi
# (AGORA-1293) A route's handler kept in the router's cell (`Shared
# RouteImpl`): a closure in a cell's payload is of class `send`, and so is a
# library function's closure parameter where its body calls no closure
# (router_get keeps it); the handler literal, a temporary, moves in, packed
# at that class. One that captures a String by name is no `send` pack: the
# verified checker refuses it.
cp packages/nurl-cert/tests/route_handler_kept_in_a_cell.nu packages/nurl-cert/tests/route_handler_capturing_by_name_refused.nu "$NC/"
"$C" certify "$NC/route_handler_kept_in_a_cell.nu" "${CA[@]}" > "$NC/rhk.out" 2>&1; crc=$?
"$C" verify "$NC/route_handler_kept_in_a_cell.cert" --formal "$ROOT/formal" > "$NC/rhk.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/rhk.out" | grep -q "^accepted" \
    && grep -q "(.sink, (.fn \[[0-9]*\] .send))" "$NC/route_handler_kept_in_a_cell.cert/Program.lean" \
    && grep -q "(.cell (.prod (.vec .int) (.prod (.vec .int) \((.prod .int \)\{0,1\}(.fn \[[0-9]*\] .send))))" "$NC/route_handler_kept_in_a_cell.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if f.get("main")=="conditional" and f.get("__closure_1")=="conditional" else 1)' "$NC/route_handler_kept_in_a_cell.cert/manifest.json"
then ok "a route's handler kept in the router's cell: closures of class send there and at router_get, main translated (AGORA-1293)"
else bad "a route's handler kept in the router's cell (AGORA-1293, certify rc $crc, verify rc $vrc)"; head -3 "$NC/rhk.out"; fi
"$C" certify "$NC/route_handler_capturing_by_name_refused.nu" "${CA[@]}" > "$NC/rhr.out" 2>&1; crc=$?
if [ "$crc" = 3 ] && grep -q "C.certOK2BA is false" "$NC/rhr.out"; then
    ok "a route's handler capturing a String by name: no send pack, refused (AGORA-1293)"
else bad "a route's handler capturing a String by name refused (AGORA-1293, certify rc $crc)"; head -3 "$NC/rhr.out"; fi
# (AGORA-1293) A library function that hands a closure on to one that runs
# it (heap_free_with to vec_each) only forwards the closure to a function
# that only runs it: the chain gives both `invoke_only` on the closure
# parameter (AGORA-1359), the stub names the closure's interface as a call,
# and main and the closure translate — accepted (conditional). Before
# AGORA-1359 the copy and capture counted as value loads, no function in
# the chain got `invoke_only`, and the stub was left out with main.
cp packages/nurl-cert/tests/library_forwarding_a_closure_taken_in.nu "$NC/"
"$C" certify "$NC/library_forwarding_a_closure_taken_in.nu" "${CA[@]}" > "$NC/lfc.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/lfc.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; cl={c["id"]: c for c in m["claims"]}; sys.exit(0 if m["program"]["verdict"]=="accepted" and f.get("main")=="conditional" and f.get("__closure_1")=="conditional" and "assumed-fn:heap_free_with__i64" in cl["M.safe"]["premises"] else 1)' "$NC/library_forwarding_a_closure_taken_in.cert/manifest.json"
then ok "a library function handing a closure on to one that runs it: invoke_only up the chain, its stub taken in, main translated (AGORA-1359)"
else bad "a library function handing a closure on to one that runs it taken in (AGORA-1359, certify rc $crc)"; head -3 "$NC/lfc.out"; fi
# (AGORA-1187) A closure whose type's result is a nested type (an option,
# `{ i1, i64 }`): its interface makes a fresh one, the first variant of a
# fresh payload (`.inl`); main matches the call's answer with an early
# return in an arm, a `callc` whose body exits (the checker's `checkXTc`
# takes it, `callcPreXT`). The closure's code, whose fallback `ret c` is
# nurlc's zeroed value, `none` (AGORA-1319: before, left out, assumed, and
# main conditional): every function proved.
cp packages/nurl-cert/tests/closure_hands_back_an_option.nu "$NC/"
"$C" certify "$NC/closure_hands_back_an_option.nu" "${CA[@]}" > "$NC/cho.out" 2>&1; crc=$?
"$C" verify "$NC/closure_hands_back_an_option.cert" --formal "$ROOT/formal" > "$NC/cho.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/cho.out" | grep -q "^accepted" \
    && grep -q "(.inl [0-9]* .int)" "$NC/closure_hands_back_an_option.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if f.get("main")=="proved" and f.get("__closure_1")=="proved" else 1)' "$NC/closure_hands_back_an_option.cert/manifest.json"
then ok "a closure handing back an option, its answer matched with an early return: every function proved (AGORA-1187, AGORA-1319)"
else bad "a closure handing back an option (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/cho.out"; fi
# (AGORA-1293) A closure capturing a library handle's share (`PNCounter`,
# `cell …`) by name: translated as any capture is; main and the closure
# conditional on the library's stubs.
cp packages/nurl-cert/tests/closure_capturing_a_cell_share.nu "$NC/"
"$C" certify "$NC/closure_capturing_a_cell_share.nu" "${CA[@]}" > "$NC/ccs.out" 2>&1; crc=$?
"$C" verify "$NC/closure_capturing_a_cell_share.cert" --formal "$ROOT/formal" > "$NC/ccs.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/ccs.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if f.get("main")=="conditional" and f.get("__closure_1")=="conditional" else 1)' "$NC/closure_capturing_a_cell_share.cert/manifest.json"
then ok "a closure capturing a library handle's cell share: translated, main and the closure conditional (AGORA-1293)"
else bad "a closure capturing a library handle's cell share (AGORA-1293, certify rc $crc, verify rc $vrc)"; head -3 "$NC/ccs.out"; fi
# (AGORA-1187) A closure hands back an option a function made: nurlc's value
# clone of the result (`nurl_strdup` of an enum) is a copy by its tag, the
# result declared before its value (`.undef`), the payload lent and copied
# in each arm; every function proved.
cp packages/nurl-cert/tests/closure_hands_back_an_option_a_function_made.nu "$NC/"
"$C" certify "$NC/closure_hands_back_an_option_a_function_made.nu" "${CA[@]}" > "$NC/cof.out" 2>&1; crc=$?
"$C" verify "$NC/closure_hands_back_an_option_a_function_made.cert" --formal "$ROOT/formal" > "$NC/cof.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/cof.out" | grep -q "^accepted" \
    && grep -q "(.undef (.sum .int .int))" "$NC/closure_hands_back_an_option_a_function_made.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("first_len","__closure_1","main")) else 1)' "$NC/closure_hands_back_an_option_a_function_made.cert/manifest.json"
then ok "a closure handing back an option a function made: its value clone a copy by the tag, every function proved (AGORA-1187)"
else bad "a closure handing back an option a function made (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/cof.out"; fi
# (AGORA-1187) A closure hands back a Vec of a data enum a function made:
# its value clone copies the Vec element by element, each element by its
# tag (`__copy_loop`'s enum element, as C.Elab's `copyLoop`), and the
# closure's interface makes a fresh Vec of enums (C.Elab reads the closure
# type's Vec result through tyR); every function proved, its term Cert.elab.
cp packages/nurl-cert/tests/closure_hands_back_a_vec_of_enums.nu "$NC/"
"$C" certify "$NC/closure_hands_back_a_vec_of_enums.nu" "${CA[@]}" > "$NC/cve.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/cve.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/cve.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("cells","__closure_1","main")) else 1)' "$NC/closure_hands_back_a_vec_of_enums.cert/manifest.json"
then ok "a closure handing back a Vec of enums: copied element by element, each by its tag; every function proved (AGORA-1187)"
else bad "a closure handing back a Vec of enums (AGORA-1187, certify rc $crc)"; head -3 "$NC/cve.out"; fi
# (AGORA-1187) A String field handed to a function that only reads it: lent
# through the pairs (`.fst`), from a parameter and from a local; every
# function proved (before, "a field as an argument").
cp packages/nurl-cert/tests/string_field_handed_to_a_reader.nu "$NC/"
"$C" certify "$NC/string_field_handed_to_a_reader.nu" "${CA[@]}" > "$NC/sfr.out" 2>&1; crc=$?
"$C" verify "$NC/string_field_handed_to_a_reader.cert" --formal "$ROOT/formal" > "$NC/sfr.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/sfr.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("measure","show","main")) else 1)' "$NC/string_field_handed_to_a_reader.cert/manifest.json"
then ok "a String field handed to a reader: lent through the pairs, every function proved (AGORA-1187)"
else bad "a String field handed to a reader (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/sfr.out"; fi
# (AGORA-1298) A String field of a payload vec_get lends, handed to a
# function that builds a String of its own with string_push_int, a library
# function that changes only its own String (__lib_nothru / libNoThruB): no
# change through a borrow, so the call is translated and the checker takes
# it (before: "a field as an argument", the payload's fields left out).
cp packages/nurl-cert/tests/payload_field_to_a_string_builder.nu "$NC/"
"$C" certify "$NC/payload_field_to_a_string_builder.nu" "${CA[@]}" > "$NC/pfs.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/pfs.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; p=[x for c in m["claims"] if c["id"]=="M.safe" for x in c["premises"]]; sys.exit(0 if f.get("main")=="conditional" and f.get("endpoint")=="conditional" and "assumed-fn:main" not in p else 1)' "$NC/payload_field_to_a_string_builder.cert/manifest.json"
then ok "a payload's String field handed to a String builder: translated, the program accepted (AGORA-1298)"
else bad "a payload's String field handed to a String builder (AGORA-1298, certify rc $crc)"; head -3 "$NC/pfs.out"; fi
# (AGORA-1187) A slice literal of numbers read an element at a time: its
# binding an owned buffer (`.vec .int`, each element pushed, a read `.at`),
# released where its scope ends, on an early return too, and once a pass
# in a loop; every function proved, the term the kernel's own (Cert.elab).
# (AGORA-1573) Handed to a function that loops over it, a view of that
# buffer; to one that hands it back, a slice only lent, a view of it too
# (AGORA-1625).
cp packages/nurl-cert/tests/slice_literal_of_numbers.nu "$NC/"
"$C" certify "$NC/slice_literal_of_numbers.nu" "${CA[@]}" > "$NC/sln.out" 2>&1; crc=$?
"$C" verify "$NC/slice_literal_of_numbers.cert" --formal "$ROOT/formal" > "$NC/sln.vout" 2>&1; vrc=$?
printf '@ total [i xs → i {\n    : ~ i s 0\n    ~ x xs { = s + s x }\n    ^ s\n}\n@ main → i {\n    : [i xs [i | 1 2 3 ]\n    ^ - ( total xs ) 6\n}\n' > "$NC/sln_looped.nu"
"$C" certify "$NC/sln_looped.nu" "${CA[@]}" > "$NC/sln_looped.out" 2>&1; lrc=$?
printf '@ same [i xs → [i { ^ xs }\n@ main → i {\n    : [i xs [i | 1 2 3 ]\n    : [i ys ( same xs )\n    ^ - . ys length 3\n}\n' > "$NC/sln_handed.nu"
"$C" certify "$NC/sln_handed.nu" "${CA[@]}" > "$NC/sln_handed.out" 2>&1; trc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/sln.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/sln.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("first_above","pair_sum","main")) else 1)' "$NC/slice_literal_of_numbers.cert/manifest.json" \
    && [ "$lrc" = 0 ] && grep -q "M.safe proved" "$NC/sln_looped.out" && grep -q "M.leak proved" "$NC/sln_looped.out" && grep -q "term: Cert.elab" "$NC/sln_looped.out" \
    && [ "$trc" = 0 ] && grep -q "M.safe proved" "$NC/sln_handed.out" && grep -q "term: Cert.elab" "$NC/sln_handed.out"
then ok "a slice literal of numbers: an owned buffer read an element at a time, looped over by a function, or handed back by one, every function proved (AGORA-1187, AGORA-1573, AGORA-1625)"
else bad "a slice literal of numbers (AGORA-1187, certify rc $crc, verify rc $vrc, handed back $trc)"; head -3 "$NC/sln.out"; tail -1 "$NC/sln_handed.out"; fi
# (AGORA-1187) A match on a number, a variable's or one computed, against
# integer literals, then `_`: its arms a chain of choices (`.ite .any`),
# every function proved, the term the kernel's own. With no `_` (nurlc then
# runs on past the match), not translated (`match arms ['0', '1']`).
cp packages/nurl-cert/tests/match_on_a_number.nu "$NC/"
"$C" certify "$NC/match_on_a_number.nu" "${CA[@]}" > "$NC/mon.out" 2>&1; crc=$?
"$C" verify "$NC/match_on_a_number.cert" --formal "$ROOT/formal" > "$NC/mon.vout" 2>&1; vrc=$?
printf '@ f i n → i {\n    ?? n {\n        0 → ^ 1\n        1 → ^ 2\n    }\n    ^ 3\n}\n@ main → i { ^ ( f 1 ) }\n' > "$NC/mon_nodflt.nu"
"$NURLC" --emit-core "$NC/mon_nodflt.nu" > "$NC/mon_nodflt.core" 2>/dev/null
"$C" translate "$NC/mon_nodflt.core" > "$NC/mon_nodflt.out" 2>&1; trc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/mon.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/mon.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("tone","tally","main")) else 1)' "$NC/match_on_a_number.cert/manifest.json" \
    && [ "$trc" = 2 ] && grep -q "match arms \['0', '1'\]" "$NC/mon_nodflt.out"
then ok "a match on a number: its arms a chain of choices, every function proved; with no _ arm, not translated (AGORA-1187)"
else bad "a match on a number (AGORA-1187, certify rc $crc, verify rc $vrc, translate rc $trc)"; head -3 "$NC/mon.out"; tail -1 "$NC/mon_nodflt.out"; fi
# (AGORA-1187) A number field read as an `if`'s condition, and handed to
# `nurl_str_int`: read through the pairs into a temporary bound around the
# statement; every function proved, the term the kernel's own (before:
# "operand v0/ok").
cp packages/nurl-cert/tests/number_field_as_a_condition.nu "$NC/"
"$C" certify "$NC/number_field_as_a_condition.nu" "${CA[@]}" > "$NC/nfc.out" 2>&1; crc=$?
"$C" verify "$NC/number_field_as_a_condition.cert" --formal "$ROOT/formal" > "$NC/nfc.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/nfc.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/nfc.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("describe","main")) else 1)' "$NC/number_field_as_a_condition.cert/manifest.json"
then ok "a number field as an if's condition and nurl_str_int's argument: read through the pairs, every function proved (AGORA-1187)"
else bad "a number field as a condition (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/nfc.out"; fi
# (AGORA-1187) A file's text read whole and measured: nurl_read_file,
# slice_of_str (of a view argument, and of owned text viewed first),
# slice_byte behind the bounds check nurlc computes on the slice, and
# nurl_argv_count, each a proved row; every function proved, the term the
# kernel's own (before: "call of slice_of_str, not in the program").
cp packages/nurl-cert/tests/file_text_measured.nu "$NC/"
"$C" certify "$NC/file_text_measured.nu" "${CA[@]}" > "$NC/ftm.out" 2>&1; crc=$?
"$C" verify "$NC/file_text_measured.cert" --formal "$ROOT/formal" > "$NC/ftm.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/ftm.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/ftm.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("lines_of","main")) else 1)' "$NC/file_text_measured.cert/manifest.json"
then ok "a file's text read and measured (nurl_read_file, slice_of_str, nurl_argv_count): every function proved (AGORA-1187)"
else bad "a file's text read and measured (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/ftm.out"; fi
# (AGORA-1187) A slice literal of structs of numbers, looped over (an owned
# buffer of pairs, each element lent through a view of it), and one of
# numbers looped over: every function proved, the term the kernel's own.
# A slice literal of structs holding a String stays untranslated.
cp packages/nurl-cert/tests/slice_literal_of_structs.nu "$NC/"
"$C" certify "$NC/slice_literal_of_structs.nu" "${CA[@]}" > "$NC/sls.out" 2>&1; crc=$?
"$C" verify "$NC/slice_literal_of_structs.cert" --formal "$ROOT/formal" > "$NC/sls.vout" 2>&1; vrc=$?
printf '$ `stdlib/core/string.nu`\n: Named { String n i v }\n@ main → i {\n    : [Named ns [Named | @ Named { ( string_from `a` ) 1 } ]\n    : ~ i s 0\n    ~ e ns { = s + s . e v }\n    ^ s\n}\n' > "$NC/sls_owning.nu"
"$NURLC" --emit-core "$NC/sls_owning.nu" > "$NC/sls_owning.core" 2>/dev/null
"$C" translate "$NC/sls_owning.core" > "$NC/sls_owning.out" 2>&1; trc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/sls.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/sls.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("norm1","first_far","total","main")) else 1)' "$NC/slice_literal_of_structs.cert/manifest.json" \
    && [ "$trc" = 2 ] && grep -q "type %{ %Named\*, i64 }" "$NC/sls_owning.out"
then ok "a slice literal of structs of numbers looped over: every function proved; of a struct holding a String, not translated (AGORA-1187)"
else bad "a slice literal of structs (AGORA-1187, certify rc $crc, verify rc $vrc, translate rc $trc)"; head -3 "$NC/sls.out"; tail -1 "$NC/sls_owning.out"; fi
# (AGORA-1187) Raw text chosen among literals by nested `?`s: a join of
# literals given another one's value copies a view of static text; every
# function proved, the term the kernel's own (before: "a result copying a
# view an argument holds").
cp packages/nurl-cert/tests/nested_literal_join.nu "$NC/"
"$C" certify "$NC/nested_literal_join.nu" "${CA[@]}" > "$NC/nlj.out" 2>&1; crc=$?
"$C" verify "$NC/nested_literal_join.cert" --formal "$ROOT/formal" > "$NC/nlj.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/nlj.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/nlj.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("kind_name","level","main")) else 1)' "$NC/nested_literal_join.cert/manifest.json"
then ok "raw text chosen among literals by nested ifs: a view of static text, every function proved (AGORA-1187)"
else bad "nested joins of literals (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/nlj.out"; fi
# (AGORA-1187) An owner of a recursive type declared before its value, the
# join of `??` arms: `.undef` of the recursive type; every function proved
# (before: "an owner bound before its value"; C.Elab takes no recursive
# type, so the term is the translator's).
cp packages/nurl-cert/tests/recursive_owner_joined.nu "$NC/"
"$C" certify "$NC/recursive_owner_joined.nu" "${CA[@]}" > "$NC/roj.out" 2>&1; crc=$?
"$C" verify "$NC/recursive_owner_joined.cert" --formal "$ROOT/formal" > "$NC/roj.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/roj.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("pick","size","main")) else 1)' "$NC/recursive_owner_joined.cert/manifest.json"
then ok "an owner of a recursive type joined before its value: .undef of it, every function proved (AGORA-1187)"
else bad "an owner of a recursive type joined (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/roj.out"; fi
# (AGORA-1187) Lines of stdin read until an empty one: nurl_read_line, a
# proved row (a fresh string through nurl_alloc); every function proved, the
# term the kernel's own (before: "call of nurl_read_line, not in the program").
cp packages/nurl-cert/tests/stdin_lines_counted.nu "$NC/"
"$C" certify "$NC/stdin_lines_counted.nu" "${CA[@]}" > "$NC/slc.out" 2>&1; crc=$?
"$C" verify "$NC/stdin_lines_counted.cert" --formal "$ROOT/formal" > "$NC/slc.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/slc.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/slc.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("count_bytes","main")) else 1)' "$NC/stdin_lines_counted.cert/manifest.json"
then ok "lines of stdin read with nurl_read_line, a proved row: every function proved (AGORA-1187)"
else bad "lines of stdin read (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/slc.out"; fi
# (AGORA-1187) libc's `puts`, a proved row (nurl_println's write): every
# function proved, the term the kernel's own (before: "call of puts, not in
# the program").
cp packages/nurl-cert/tests/puts_written.nu "$NC/"
"$C" certify "$NC/puts_written.nu" "${CA[@]}" > "$NC/puts.out" 2>&1; crc=$?
"$C" verify "$NC/puts_written.cert" --formal "$ROOT/formal" > "$NC/puts.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/puts.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/puts.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if f.get("main")=="proved" else 1)' "$NC/puts_written.cert/manifest.json"
then ok "libc puts, a proved row: main proved (AGORA-1187)"
else bad "libc puts (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/puts.out"; fi
# (AGORA-1187) A slice parameter of numbers the function only reads (its
# length, its elements): a view (`.slice .int`), handed a slice literal's
# buffer viewed; every function proved, the term the kernel's own. One
# handed on to another function that only reads it is a view there too
# (AGORA-1625).
cp packages/nurl-cert/tests/slice_param_of_numbers.nu "$NC/"
"$C" certify "$NC/slice_param_of_numbers.nu" "${CA[@]}" > "$NC/spn.out" 2>&1; crc=$?
"$C" verify "$NC/slice_param_of_numbers.cert" --formal "$ROOT/formal" > "$NC/spn.vout" 2>&1; vrc=$?
printf '@ inner [i s → i { : i n . s length ^ n }\n@ outer [i s → i { ^ ( inner s ) }\n@ main → i {\n    : [i xs [i | 1 2 ]\n    ^ ( outer xs )\n}\n' > "$NC/spn_on.nu"
"$C" certify "$NC/spn_on.nu" "${CA[@]}" > "$NC/spn_on.out" 2>&1; trc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/spn.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/spn.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("total","last","main")) else 1)' "$NC/slice_param_of_numbers.cert/manifest.json" \
    && [ "$trc" = 0 ] && grep -q "M.safe proved" "$NC/spn_on.out" && grep -q "term: Cert.elab" "$NC/spn_on.out"
then ok "a slice parameter of numbers only read: a view handed a slice literal's buffer, handed on too, every function proved (AGORA-1187, AGORA-1625)"
else bad "a slice parameter of numbers (AGORA-1187, certify rc $crc, verify rc $vrc, handed on $trc)"; head -3 "$NC/spn.out"; tail -1 "$NC/spn_on.out"; fi
# (AGORA-1187) Closures and raw text: a literal's binding captured by
# value (a static capture, a view of static text), raw text a closure hands
# back (its interface's view, which nurlc's caller copies), a closure handed
# back holding static text, a closure capturing a Vec of Strings: every
# function proved, the term the kernel's own (before: "closure type …: a
# raw string result", and a captured literal an owned buffer by name, which
# the checker refused once its closure was handed back).
cp packages/nurl-cert/tests/closure_hands_back_static_text.nu "$NC/"
"$C" certify "$NC/closure_hands_back_static_text.nu" "${CA[@]}" > "$NC/chst.out" 2>&1; crc=$?
"$C" verify "$NC/closure_hands_back_static_text.cert" --formal "$ROOT/formal" > "$NC/chst.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/chst.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/chst.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f=m["coverage"]["functions"]; sys.exit(0 if len(f)==5 and all(x["status"]=="proved" for x in f) else 1)' "$NC/closure_hands_back_static_text.cert/manifest.json"
then ok "closures and raw text: a static capture, raw text handed back and copied, a returned closure, a Vec of Strings captured; every function proved (AGORA-1187)"
else bad "closures and raw text (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/chst.out"; fi
# (AGORA-1187, AGORA-1298) A closure holding a raw string parameter's view
# (a view capture), handed back (`retclo`), handed to a function that builds
# a String of its own (a change through a fresh borrow of its own buffer,
# `edit false`: no change through a borrow its callers see), and a copy of
# a raw string parameter handed back (a view of what it views): every
# function proved. A lending capture of a Vec of Strings is not translated.
cp packages/nurl-cert/tests/closure_holds_a_raw_parameter.nu "$NC/"
"$C" certify "$NC/closure_holds_a_raw_parameter.nu" "${CA[@]}" > "$NC/chrp.out" 2>&1; crc=$?
"$C" verify "$NC/closure_holds_a_raw_parameter.cert" --formal "$ROOT/formal" > "$NC/chrp.vout" 2>&1; vrc=$?
printf '$ `stdlib/core/vec.nu`\n$ `stdlib/core/string.nu`\n@ mk ( Vec String ) ws → ( @ i ) {\n    ^ \\ → i { ^ ( vec_len [String] ws ) }\n}\n@ main → i {\n    : ~ ( Vec String ) ws ( vec_new [String] )\n    : ( @ i ) f ( mk ws )\n    ^ ( f )\n}\n' > "$NC/chrp_lend.nu"
"$NURLC" --emit-core "$NC/chrp_lend.nu" > "$NC/chrp_lend.core" 2>/dev/null
"$C" translate "$NC/chrp_lend.core" > "$NC/chrp_lend.out" 2>&1; trc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/chrp.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/chrp.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f=m["coverage"]["functions"]; sys.exit(0 if len(f)==5 and all(x["status"]=="proved" for x in f) else 1)' "$NC/closure_holds_a_raw_parameter.cert/manifest.json" \
    && [ "$trc" = 2 ] && grep -q "a lending capture of type %Vec__String" "$NC/chrp_lend.out"
then ok "a closure holding a raw parameter's view handed back, a String built through a fresh borrow, a view parameter copied back: every function proved; a lending capture of a Vec of Strings, not translated (AGORA-1187, AGORA-1298)"
else bad "a closure holding a raw parameter's view (AGORA-1187, certify rc $crc, verify rc $vrc, translate rc $trc)"; head -3 "$NC/chrp.out"; tail -1 "$NC/chrp_lend.out"; fi
# (AGORA-1187) `vec_with_cap` of numbers, a proved row (B.vec_with_cap_refines):
# vec_new's binding grown at once (vec_reserve's regrow, through a fresh
# borrow), or the size check's panic; every function proved, the term the
# kernel's own (before: an assumed library function).
cp packages/nurl-cert/tests/vec_with_cap_filled.nu "$NC/"
"$C" certify "$NC/vec_with_cap_filled.nu" "${CA[@]}" > "$NC/vwc.out" 2>&1; crc=$?
"$C" verify "$NC/vec_with_cap_filled.cert" --formal "$ROOT/formal" > "$NC/vwc.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/vwc.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/vwc.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("squares","main")) else 1)' "$NC/vec_with_cap_filled.cert/manifest.json"
then ok "vec_with_cap, a proved row: every function proved (AGORA-1187)"
else bad "vec_with_cap (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/vwc.out"; fi
# ...and of an element other than a number, a library function as before,
# assumed by a stub: the program is accepted, conditionally.
printf '$ `stdlib/core/vec.nu`\n$ `stdlib/core/string.nu`\n@ main → i {\n    : ~ ( Vec String ) v ( vec_with_cap [String] 2 )\n    ( vec_push [String] v ( string_from `a` ) )\n    ^ - ( vec_len [String] v ) 1\n}\n' > "$NC/vwc_s.nu"
"$C" certify "$NC/vwc_s.nu" "${CA[@]}" > "$NC/vwc_s.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/vwc_s.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); p=[x for c in m["claims"] if c["id"]=="M.safe" for x in c["premises"]]; sys.exit(0 if "assumed-fn:vec_with_cap__String" in p else 1)' "$NC/vwc_s.cert/manifest.json"
then ok "vec_with_cap of Strings: a library function, assumed (AGORA-1187)"
else bad "vec_with_cap of Strings (AGORA-1187, certify rc $crc)"; head -3 "$NC/vwc_s.out"; fi
# (AGORA-1187) A join of views: raw text an option's arms give, a view of
# the String in one arm and a literal in the other: every function proved,
# the term the kernel's own (before: "raw text assigned from another
# binding").
cp packages/nurl-cert/tests/raw_text_join_of_views.nu "$NC/"
"$C" certify "$NC/raw_text_join_of_views.nu" "${CA[@]}" > "$NC/rjv.out" 2>&1; crc=$?
"$C" verify "$NC/raw_text_join_of_views.cert" --formal "$ROOT/formal" > "$NC/rjv.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/rjv.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/rjv.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("maybe","main")) else 1)' "$NC/raw_text_join_of_views.cert/manifest.json"
then ok "a join of views: an option's String viewed in one arm, a literal in the other; every function proved (AGORA-1187)"
else bad "a join of views (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/rjv.out"; fi
# ...and a join given a view of a temporary (a copy of a view parameter's
# result), read after the temporary's drop: the join is a view of what that
# view views (__views_of / viewEdges), so the read is not translated.
printf '$ `stdlib/core/string.nu`\n@ first s a → s { ^ a }\n@ main → i {\n    : i n ( nurl_argv_count )\n    : s j ? > n 5 ( first ( nurl_str_cat `a ` `b` ) ) `lit`\n    ( nurl_println j )\n    ^ 0\n}\n' > "$NC/rjv_tmp.nu"
"$NURLC" --emit-core "$NC/rjv_tmp.nu" > "$NC/rjv_tmp.core" 2>/dev/null
"$C" translate "$NC/rjv_tmp.core" > "$NC/rjv_tmp.out" 2>&1; trc=$?
if [ "$trc" = 2 ] && grep -q "a temporary, or a view of it, read after its drop" "$NC/rjv_tmp.out"
then ok "a join given a view of a temporary read after its drop: not translated (AGORA-1187)"
else bad "a join given a view of a temporary (AGORA-1187, translate rc $trc)"; tail -1 "$NC/rjv_tmp.out"; fi
# (AGORA-1299) The standard library's `Box T`, proved rows: `box_new` a block
# of one value (B.box_new_refines), `box_get` its value lent
# (B.box_get_refines); a Box of a struct and one of a number, and an option's
# `None` handed back early by `\`: every function proved, the term the
# kernel's own. examples/calculator.nu, a tree of Boxes of a recursive enum
# (before: refused, its Box's pointer a raw string the library manages, and
# its `box` a borrowed result, nurlc taking the enum to hold views): every
# function proved too, the term the translator's (C.Elab refuses a recursive
# enum: stricter).
cp packages/nurl-cert/tests/box_of_values.nu "$NC/"
"$C" certify "$NC/box_of_values.nu" "${CA[@]}" > "$NC/bxv.out" 2>&1; crc=$?
"$C" verify "$NC/box_of_values.cert" --formal "$ROOT/formal" > "$NC/bxv.vout" 2>&1; vrc=$?
"$C" certify examples/calculator.nu --out "$NC/calc.cert" "${CA[@]}" > "$NC/calc.out" 2>&1; ccr=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && [ "$ccr" = 0 ] && head -1 "$NC/bxv.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/bxv.out" \
    && head -1 "$NC/calc.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("boxed","half","quarter","main")) else 1)' "$NC/box_of_values.cert/manifest.json" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("box","eval","print_result","main")) else 1)' "$NC/calc.cert/manifest.json"
then ok "Box, proved rows: a Box of values and the calculator's tree, every function proved (AGORA-1299)"
else bad "Box (AGORA-1299, certify rc $crc, verify rc $vrc, calculator rc $ccr)"; head -3 "$NC/bxv.out"; head -3 "$NC/calc.out"; fi
# ...and a null Box (box_null), no node of one value: refused, not assumed.
printf '$ `stdlib/core/box.nu`\n@ main → i {\n    : ( Box i ) b ( box_null [i] )\n    ^ 0\n}\n' > "$NC/bxn.nu"
"$NURLC" --emit-core "$NC/bxn.nu" > "$NC/bxn.core" 2>/dev/null
"$C" translate "$NC/bxn.core" > "$NC/bxn.out" 2>&1; trc=$?
if [ "$trc" = 2 ] && grep -q "a null or zeroed Box (box_null__i64)" "$NC/bxn.out"
then ok "a null Box: refused (AGORA-1299)"
else bad "a null Box (AGORA-1299, translate rc $trc)"; tail -1 "$NC/bxn.out"; fi
# (AGORA-1299) `\` on a result: its error handed back early, a payload slot
# nurlc gives no type (the result's to say): every function proved, the
# term the kernel's own (before: "type %").
cp packages/nurl-cert/tests/early_return_of_an_error.nu "$NC/"
"$C" certify "$NC/early_return_of_an_error.nu" "${CA[@]}" > "$NC/ere.out" 2>&1; crc=$?
"$C" verify "$NC/early_return_of_an_error.cert" --formal "$ROOT/formal" > "$NC/ere.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/ere.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/ere.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("parse","twice","main")) else 1)' "$NC/early_return_of_an_error.cert/manifest.json"
then ok "an error handed back early by \\: every function proved (AGORA-1299)"
else bad "an error handed back early (AGORA-1299, certify rc $crc, verify rc $vrc)"; head -3 "$NC/ere.out"; fi
# (AGORA-1187) A struct of numbers in a computation nurlc evaluates for its
# checks (`eval scalar 1 v0`): no memory, its numbers any numbers. Every
# function proved, the term the kernel's own (before: "operand v0 of type
# (.prod …)").
cp packages/nurl-cert/tests/struct_of_numbers_in_a_computation.nu "$NC/"
"$C" certify "$NC/struct_of_numbers_in_a_computation.nu" "${CA[@]}" > "$NC/snc.out" 2>&1; crc=$?
"$C" verify "$NC/struct_of_numbers_in_a_computation.cert" --formal "$ROOT/formal" > "$NC/snc.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/snc.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/snc.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("v3_scale","v3_dot","v3_norm","main")) else 1)' "$NC/struct_of_numbers_in_a_computation.cert/manifest.json"
then ok "a struct of numbers in a computation: every function proved (AGORA-1187)"
else bad "a struct of numbers in a computation (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/snc.out"; fi
# (AGORA-1187) A `defer` printing a literal (its block before each `ret` it
# reaches and at the function's end), a global's text printed, a match whose
# one arm is `_`; and a struct handed back holding a view of a raw-text
# parameter it keeps there (the parameter a view, the result owned holding
# it). Every function proved, the term the kernel's own (before: "statement
# defer", "a borrowed result of type %Pair"). examples/showcase.nu, refused
# before for both, has every function proved (the term the translator's:
# C.Elab refuses its recursive enum).
for n in defer_and_a_global_printed struct_holding_a_parameter_view; do
    cp "packages/nurl-cert/tests/$n.nu" "$NC/"
    "$C" certify "$NC/$n.nu" "${CA[@]}" > "$NC/$n.out" 2>&1; crc=$?
    "$C" verify "$NC/$n.cert" --formal "$ROOT/formal" > "$NC/$n.vout" 2>&1; vrc=$?
    if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/$n.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/$n.out" \
        && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/$n.cert/manifest.json"
    then ok "$n: every function proved (AGORA-1187)"
    else bad "$n (AGORA-1187, certify rc $crc, verify rc $vrc)"; head -3 "$NC/$n.out"; fi
done
"$C" certify examples/showcase.nu --out "$NC/showcase.cert" "${CA[@]}" > "$NC/showcase.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/showcase.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/showcase.cert/manifest.json"
then ok "examples/showcase.nu: every function proved (AGORA-1187)"
else bad "examples/showcase.nu (AGORA-1187, certify rc $crc)"; head -3 "$NC/showcase.out"; fi
# (AGORA-1187) A library function handing back raw text that points into
# its argument (json_str_data: nurlc's `retptr=0`, the walk naming no view):
# its body, translated, lends a view of the argument at each kind a call's
# result composes, so the checker accepts it and nothing is assumed: every
# function proved (before: assumed by a stub viewing the argument whole,
# the program accepted conditionally; before that, refused).
printf '$ `stdlib/ext/json.nu`\n@ main → i {\n    : Json j @ Json { JStr ( string_from `hi` ) }\n    : s d ( json_str_data j )\n    ^ - ( nurl_str_len d ) 2\n}\n' > "$NC/jsd.nu"
"$C" certify "$NC/jsd.nu" "${CA[@]}" > "$NC/jsd.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/jsd.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); p=[x for c in m["claims"] if c["id"]=="M.safe" for x in c["premises"]]; sys.exit(0 if not any(x.startswith("assumed-fn:") for x in p) and all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/jsd.cert/manifest.json"
then ok "raw text pointing into an argument (json_str_data): its body translated, every function proved (AGORA-1187)"
else bad "raw text pointing into an argument (AGORA-1187, certify rc $crc)"; head -3 "$NC/jsd.out"; fi
# (AGORA-1303) A library function that only runs the closure it is handed
# (`invoke_only`: vec_each, vec_fold) is assumed by a stub naming the
# closure's interface as a call: main and both closures translate, every
# function conditional, the term the kernel's own (before: the stub left
# out, main with it).
cp packages/nurl-cert/tests/library_runs_a_closure_it_is_handed.nu "$NC/"
"$C" certify "$NC/library_runs_a_closure_it_is_handed.nu" "${CA[@]}" > "$NC/lrc.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/lrc.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/lrc.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="conditional" for x in m["coverage"]["functions"]) else 1)' "$NC/library_runs_a_closure_it_is_handed.cert/manifest.json" \
    && python3 - "$NC/library_runs_a_closure_it_is_handed.cert/Program.lean" <<'EOF3'
import re, sys
# each assumed function handed a closure of class `any` (vec_each, vec_fold:
# two of them) names that closure's interface as a call in its stub
t = open(sys.argv[1]).read()
A = [int(x) for x in re.search(r'def assumed : List Nat := \[([^\]]*)\]', t).group(1).split(',') if x.strip()]
defs = dict((int(k), v) for k, v in re.findall(r'^def fn(\d+) : Fn :=\n(.*?)(?=^def |\Z)', t, re.M | re.S))
seen = 0
for i in A:
    d = defs.get(i, '')
    for s in re.findall(r'\(\.fn \[(\d+)\] \.any\)', d.split('body :=')[0]):
        seen += 1
        if f'(.letcall 0 {s} [] ' not in d:
            sys.exit(1)
sys.exit(0 if seen >= 2 else 1)
EOF3
then ok "a library function that only runs a closure it is handed: its stub names the closure's interface (AGORA-1303)"
else bad "a library function that only runs a closure it is handed (AGORA-1303, certify rc $crc)"; head -3 "$NC/lrc.out"; fi
# (AGORA-1305) A library function whose body the IR holds whole is
# translated as the program's own are, where that leaves nothing assumed: a
# program whose only library calls are such (parse_err_msg, env_args_count)
# is unconditional, every function proved, the term the kernel's own, and
# verify --rebuild makes it again (before: conditional, both stubs). Where
# the checker refuses a function of such a term, certify's probe finds it
# and the term is made as before, every library function a stub: the
# program beside it is refused, as it was.
for n in library_body_translated library_body_beside_a_refused_function; do
    cp "packages/nurl-cert/tests/$n.nu" "$NC/"
    "$C" certify "$NC/$n.nu" "${CA[@]}" > "$NC/$n.out" 2>&1; echo $? > "$NC/$n.rc"
done
"$C" verify "$NC/library_body_translated.cert" --rebuild --formal "$ROOT/formal" > "$NC/lbt.vout" 2>&1; lvrc=$?
if [ "$(cat "$NC/library_body_translated.rc")" = 0 ] && head -1 "$NC/library_body_translated.out" | grep -q "^accepted" \
    && grep -q "M.safe proved" "$NC/library_body_translated.out" \
    && grep -q "term: Cert.elab" "$NC/library_body_translated.out" && ! grep -q "^def assumed" "$NC/library_body_translated.cert/Program.lean" \
    && grep -q "elabIRCond ir \[\]" "$NC/library_body_translated.cert/Elab.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/library_body_translated.cert/manifest.json" \
    && [ "$lvrc" = 0 ] \
    && [ "$(cat "$NC/library_body_beside_a_refused_function.rc")" = 3 ] && grep -q "^refused" "$NC/library_body_beside_a_refused_function.out" \
    && grep -q "^def assumed" "$NC/library_body_beside_a_refused_function.cert/Program.lean"
then ok "a library body the IR holds whole is translated where nothing is assumed; beside a refused function, every library function a stub (AGORA-1305)"
else bad "library bodies translated (AGORA-1305, verify rc $lvrc)"; head -3 "$NC/library_body_translated.out" "$NC/library_body_beside_a_refused_function.out"; fi
# (AGORA-1305) A whole library body that calls another library function
# the program's own code does not: Drops.lean's slot maps number the
# functions as the term does, so main's graph is embedded. And a work
# directory an interrupted certify left in <out>.new (the probe's, in
# `.build`) is certify's own: the next run clears it and goes on.
cp packages/nurl-cert/tests/library_body_calls_another.nu "$NC/"
mkdir -p "$NC/library_body_calls_another.cert.new/.build/x"
"$C" certify "$NC/library_body_calls_another.nu" "${CA[@]}" > "$NC/lbca.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/lbca.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/lbca.out" \
    && grep -q "embedded: 1/1" "$NC/lbca.out" && grep -q "^theorem drops_embedded" "$NC/library_body_calls_another.cert/Drops.lean" \
    && [ ! -e "$NC/library_body_calls_another.cert.new" ]
then ok "a library body calling another: slot maps numbered as the term, main's graph embedded; a stale work directory cleared (AGORA-1305)"
else bad "library body calling another (AGORA-1305, certify rc $crc)"; head -3 "$NC/lbca.out"; fi
# (AGORA-1615) An assumed function's stub counts a host call as a change
# through a borrow by every Vec the call writes over, wherever it stands
# among the operands: over the function's own buffer it is none, over its
# parameter's it is one, as C.Elab says of the body, so the kernel builds the
# term (before: by the first operand, a number, and no Cert.elab).
cp packages/nurl-cert/tests/host_calls_in_assumed_functions.nu "$NC/"
"$C" certify "$NC/host_calls_in_assumed_functions.nu" "${CA[@]}" > "$NC/hcaf.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "assumed: 2 function(s)" "$NC/hcaf.out" && grep -q "M.safe assumed" "$NC/hcaf.out" \
    && grep -q "term: Cert.elab" "$NC/hcaf.out"
then ok "host calls over an assumed function's own buffer and over its parameter's: the kernel builds the stubs (AGORA-1615)"
else bad "host calls in assumed functions (AGORA-1615, certify rc $crc)"; head -8 "$NC/hcaf.out"; fi
# (AGORA-1307) A library function whose only foreign calls are of foreign
# functions of numbers alone (libm's, the C runtime's clocks: each a row of
# B.summaryTable, recorded `lib-summary:` in the ledger) holds its body
# whole: a program over float_sqrt, float_pow, float_abs and monotonic_ns
# is unconditional, every function proved, and verify --rebuild makes it
# again (before: conditional, each wrapper assumed by a stub).
cp packages/nurl-cert/tests/foreign_function_of_numbers.nu "$NC/"
"$C" certify "$NC/foreign_function_of_numbers.nu" "${CA[@]}" > "$NC/ffn.out" 2>&1; crc=$?
"$C" verify "$NC/foreign_function_of_numbers.cert" --rebuild --formal "$ROOT/formal" > "$NC/ffn.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/ffn.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/ffn.out" \
    && grep -q "term: Cert.elab" "$NC/ffn.out" && ! grep -q "^def assumed" "$NC/foreign_function_of_numbers.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); ids=[l["id"] for l in m["ledger"]]; sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) and all("lib-summary:"+f in ids for f in ["sqrt","pow","fabs","nurl_monotonic_ns","nurl_sleep_blocking_ms","nurl_fiber_current","nurl_runtime_is_cooperative","nurl_float_parse_strict","nurl_float_scanned","nurl_is_nan"]) else 1)' "$NC/foreign_function_of_numbers.cert/manifest.json"
then ok "a library body whose foreign calls are of functions of numbers alone is whole: every function proved (AGORA-1307)"
else bad "foreign functions of numbers alone (AGORA-1307, certify rc $crc, verify rc $vrc)"; head -3 "$NC/ffn.out"; fi
# (AGORA-1307) A NURL function that defines a foreign declaration's symbol
# (the program's own `sqrt`) is the program's function, not libm's: a call
# of it, `float_sqrt`'s, runs its body (nurlc's summary of it has no
# `ffi=1`), while `float_abs`'s `fabs`, declared alone, is the row's.
cp packages/nurl-cert/tests/program_defines_a_foreign_name.nu "$NC/"
"$C" certify "$NC/program_defines_a_foreign_name.nu" "${CA[@]}" > "$NC/pdf.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/pdf.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/pdf.out" \
    && grep -qE "body := \(\.block \(\.seq \(\.letcall 2 [0-9]+ \[0\]" "$NC/program_defines_a_foreign_name.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); ids=[l["id"] for l in m["ledger"]]; sys.exit(0 if "lib-summary:fabs" in ids and "lib-summary:sqrt" not in ids else 1)' "$NC/program_defines_a_foreign_name.cert/manifest.json"
then ok "a program function defining a foreign name is the program's: its body runs (AGORA-1307)"
else bad "a program function defining a foreign name (AGORA-1307, certify rc $crc)"; head -3 "$NC/pdf.out"; fi
# (AGORA-1319) A closure that takes a struct `inout`, passed by its
# address: its interface and its code take it as a function's `inout`
# parameter (`.inout .replace`), the program translated, the term the
# kernel's own (before: "a nested or pointer type"); one that takes a
# number `inout`, which A2 owns no place of, stays out.
cp packages/nurl-cert/tests/closure_takes_inout.nu "$NC/"
"$C" certify "$NC/closure_takes_inout.nu" "${CA[@]}" > "$NC/cti.out" 2>&1; crc=$?
sed 's/: P { i pos i n }/: P { i pos }/; s/@ P { 0 0 }/@ P { 0 }/' packages/nurl-cert/tests/closure_takes_inout.nu > "$NC/closure_takes_inout_num.nu"
"$C" certify "$NC/closure_takes_inout_num.nu" "${CA[@]}" > "$NC/ctn.out" 2>&1
if [ "$crc" = 0 ] && head -1 "$NC/cti.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/cti.out" \
    && grep -q "(.inout .replace)" "$NC/closure_takes_inout.cert/Program.lean" \
    && head -1 "$NC/ctn.out" | grep -q "a number or a view taken inout"
then ok "a closure taking a struct inout: a function's inout parameter in its interface and code (AGORA-1319)"
else bad "a closure taking a struct inout (AGORA-1319, certify rc $crc)"; head -3 "$NC/cti.out"; head -1 "$NC/ctn.out"; fi
# (AGORA-1317) An enum whose variants carry numbers alone, built with its
# payloads and matched with them bound: none of it memory the model tracks,
# so every function is proved, the term the kernel's own (before: "match
# arms" unsupported).
cp packages/nurl-cert/tests/numbers_in_enums.nu "$NC/"
"$C" certify "$NC/numbers_in_enums.nu" "${CA[@]}" > "$NC/nef.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/nef.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/nef.out" && grep -q "term: Cert.elab" "$NC/nef.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/numbers_in_enums.cert/manifest.json"
then ok "an enum of numbers with payloads: every function proved (AGORA-1317)"
else bad "an enum of numbers with payloads (AGORA-1317, certify rc $crc)"; head -3 "$NC/nef.out"; fi
# (AGORA-1329) `vec_get` of numbers is an A2 construct with a proved row
# (`B.vec_get_refines`): no function assumed, every function proved, the
# term the kernel's own (before: vec_get__i64 a library function assumed by
# a stub, the program conditional).
cp packages/nurl-cert/tests/vec_get_of_numbers.nu "$NC/"
"$C" certify "$NC/vec_get_of_numbers.nu" "${CA[@]}" > "$NC/vgn.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/vgn.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/vgn.out" && grep -q "term: Cert.elab" "$NC/vgn.out" \
    && ! grep -q "assumed: " "$NC/vgn.out" && grep -q '"lib-summary:vec_get__"' "$NC/vec_get_of_numbers.cert/manifest.json" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/vec_get_of_numbers.cert/manifest.json"
then ok "vec_get of numbers: a construct with a proved row, every function proved (AGORA-1329)"
else bad "vec_get of numbers (AGORA-1329, certify rc $crc)"; head -3 "$NC/vgn.out"; fi
# (AGORA-1319) A combinator handing back a closure that keeps the closure
# it was handed: nurlc copies it (`nurl_closure_clone`), so the caller's
# temporary may end before the combinator's result does. A2's class `lent`
# (an environment that owns nothing) and its copy (`Rhs.dup`): the caller
# hands the combinator a copy (its parameter taken `sink`), the combinator's
# literal a copy of it. Every function proved, the kernel's own term (before:
# "a capture of type …", "a borrowed result of type …", and "a temporary,
# or a view of it, read after its drop").
cp packages/nurl-cert/tests/closure_kept_by_a_combinator.nu "$NC/"
"$C" certify "$NC/closure_kept_by_a_combinator.nu" "${CA[@]}" > "$NC/ckc.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/ckc.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/ckc.out" && grep -q "term: Cert.elab" "$NC/ckc.out" \
    && ! grep -q "assumed: " "$NC/ckc.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/closure_kept_by_a_combinator.cert/manifest.json"
then ok "a closure kept by a combinator: copies of class lent, every function proved (AGORA-1319)"
else bad "a closure kept by a combinator (AGORA-1319, certify rc $crc)"; head -3 "$NC/ckc.out"; fi
# (AGORA-1337) The byte at an index of a text, `nurl_str_get`, of a struct's
# text field at its number field: the library's proved row
# (B.nurl_str_get_refines), the index read, the text's read checked live.
# Every function proved by C.Elab's term, nothing assumed (before: a library
# function assumed, and its raw reads kept the program's library calls
# stubs).
cp packages/nurl-cert/tests/byte_of_a_text_by_index.nu "$NC/"
"$C" certify "$NC/byte_of_a_text_by_index.nu" "${CA[@]}" > "$NC/bti.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/bti.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/bti.out" && grep -q "term: Cert.elab" "$NC/bti.out" \
    && ! grep -q "assumed: " "$NC/bti.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/byte_of_a_text_by_index.cert/manifest.json"
then ok "a text's byte by index: nurl_str_get's proved row, every function proved (AGORA-1337)"
else bad "a text's byte by index (AGORA-1337, certify rc $crc)"; head -3 "$NC/bti.out"; fi
# (AGORA-1338) Closures over an arena of enums, as chaotic-showcase's
# combinators: a closure type with an option result, a struct taken
# `inout` and a `Vec` of an enum; an enum with payloads read out of the
# `Vec` in place. C.Elab reads them as the translator does, so the term is
# the kernel's own (before: C.Elab built no term, and the certificate rested
# on the translation ledger row).
cp packages/nurl-cert/tests/closure_over_an_arena_of_enums.nu "$NC/"
"$C" certify "$NC/closure_over_an_arena_of_enums.nu" "${CA[@]}" > "$NC/coa.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/coa.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/coa.out" && grep -q "term: Cert.elab" "$NC/coa.out" \
    && ! grep -q "assumed: " "$NC/coa.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/closure_over_an_arena_of_enums.cert/manifest.json"
then ok "closures over an arena of enums: C.Elab's own term, every function proved (AGORA-1338)"
else bad "closures over an arena of enums (AGORA-1338, certify rc $crc)"; head -3 "$NC/coa.out"; fi
# (AGORA-1319, review of #3020) A closure of class `lent` handed to a library
# function that runs it (`vec_each`): no stub of it is made, which would not
# name the call its body makes, so the caller is assumed in its place, as
# C.Elab refuses the stub (tyHoldsClo). Before, the stub hid the call.
cp packages/nurl-cert/tests/lent_closure_handed_to_a_library_callback.nu "$NC/"
"$C" certify "$NC/lent_closure_handed_to_a_library_callback.nu" "${CA[@]}" > "$NC/lcb.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/lcb.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); ids=[r["id"] for r in m["ledger"]]; f={x["name"]:x for x in m["coverage"]["functions"]}; sys.exit(0 if "assumed-fn:vec_each__i64" not in ids and f["main"]["status"]=="unsupported" and "vec_each__i64" in f["main"]["reason"] else 1)' "$NC/lent_closure_handed_to_a_library_callback.cert/manifest.json"
then ok "a lent closure handed to a library callback: no stub hides the call, its caller is assumed (review of #3020)"
else bad "a lent closure handed to a library callback (certify rc $crc)"; head -3 "$NC/lcb.out"; fi
# (AGORA-1339) Match arms that more than the variant decides: an
# or-pattern, a guarded arm, an arm with a literal payload, each with the
# arms after it for its variant, and a default that returns, of an enum of
# numbers and of one owning a String. A marked arm is a choice between it
# and the arms after it; the default runs in place where a variant's arms
# may all fail, so a function ending in such a match keeps its result on
# every path (before: the or-pattern and the guard refused, and a default
# run after the chain behind a flag left a path with no result).
cp packages/nurl-cert/tests/match_arms_guarded_literal_or_and_default.nu "$NC/"
"$C" certify "$NC/match_arms_guarded_literal_or_and_default.nu" "${CA[@]}" > "$NC/mag.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/mag.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/mag.out" && grep -q "term: Cert.elab" "$NC/mag.out" \
    && ! grep -q "assumed: " "$NC/mag.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/match_arms_guarded_literal_or_and_default.cert/manifest.json"
then ok "guarded, literal and or-pattern arms, a default in place: every function proved (AGORA-1339)"
else bad "guarded, literal and or-pattern arms (AGORA-1339, certify rc $crc)"; head -3 "$NC/mag.out"; fi
# (AGORA-1346) A data enum's match whose default holds a match of its own
# and runs for several variants: the default runs once, after the chain,
# in a block every variant whose arms may all fail leaves to it, and each
# arm that ends leaves the block around both. A function ending in such a
# match keeps its result on every path; inside a loop, `break` and
# `continue` leave the match's blocks too (before: a flag the chain set
# left the checker a path with no result, and break/continue were fixed
# exits that the match's blocks would have miscounted).
cp packages/nurl-cert/tests/match_default_holding_a_match_after_the_chain.nu "$NC/"
"$C" certify "$NC/match_default_holding_a_match_after_the_chain.nu" "${CA[@]}" > "$NC/mdc.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/mdc.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/mdc.out" && grep -q "term: Cert.elab" "$NC/mdc.out" \
    && ! grep -q "assumed: " "$NC/mdc.out" \
    && grep -q "(.block (.seq (.block" "$NC/match_default_holding_a_match_after_the_chain.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/match_default_holding_a_match_after_the_chain.cert/manifest.json"
then ok "a default holding a match, run after the chain in a block: every function proved (AGORA-1346)"
else bad "a default holding a match after the chain (AGORA-1346, certify rc $crc)"; head -3 "$NC/mdc.out"; fi
# (AGORA-1343) A slice of an enum whose variants carry only numbers: a
# literal walked by foreach, a parameter read by length and index, each
# element matched. A2 takes the enum for a number, its tag, so the slice
# is one of numbers (before: the program unsupported, "type %{ %Op*, i64 }").
cp packages/nurl-cert/tests/slice_of_an_enum_of_numbers.nu "$NC/"
"$C" certify "$NC/slice_of_an_enum_of_numbers.nu" "${CA[@]}" > "$NC/sen.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/sen.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/sen.out" && grep -q "term: Cert.elab" "$NC/sen.out" \
    && ! grep -q "assumed: " "$NC/sen.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/slice_of_an_enum_of_numbers.cert/manifest.json"
then ok "a slice of an enum of numbers: every function proved, C.Elab's own term (AGORA-1343)"
else bad "a slice of an enum of numbers (AGORA-1343, certify rc $crc)"; head -3 "$NC/sen.out"; fi
# (AGORA-1327) A String's bytes read by index: string_get is a proved row
# (B.string_get_refines), the string's length read, checked live, then a
# number; every function proved, the kernel's own term (before: string_get
# assumed, the certificate conditional).
cp packages/nurl-cert/tests/string_bytes_read_by_index.nu "$NC/"
"$C" certify "$NC/string_bytes_read_by_index.nu" "${CA[@]}" > "$NC/sbi.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/sbi.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/sbi.out" && grep -q "term: Cert.elab" "$NC/sbi.out" \
    && ! grep -q "assumed: " "$NC/sbi.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/string_bytes_read_by_index.cert/manifest.json"
then ok "a String's bytes by index: string_get's proved row, every function proved (AGORA-1327)"
else bad "a String's bytes by index (AGORA-1327, certify rc $crc)"; head -3 "$NC/sbi.out"; fi
# (AGORA-1327) uuidgen, the smallest example over library chains: its
# library functions' bodies read whole (uuid_parse through slice_byte, its
# private helper safe code wherever it lies in its file; string_get and
# rand_hex_str rows), so no function is assumed: M.safe, M.leak and N.cap
# proved, the rows of the CSPRNG (rand_hex_str) and the clock
# (nurl_realtime_ns) the summaries still trusted.
cp examples/uuidgen.nu "$NC/"
"$C" certify "$NC/uuidgen.nu" "${CA[@]}" > "$NC/uug.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/uug.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/uug.out" && grep -q "M.leak proved" "$NC/uug.out" \
    && grep -q "N.cap proved" "$NC/uug.out" && ! grep -q "assumed: " "$NC/uug.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/uuidgen.cert/manifest.json"
then ok "uuidgen: no function assumed, M.safe, M.leak and N.cap proved (AGORA-1327)"
else bad "uuidgen fully proved (AGORA-1327, certify rc $crc)"; head -3 "$NC/uug.out"; fi
# (AGORA-1187) A struct holding a slice of numbers: its literal given a
# slice literal's binding, which nurlc copies in, so the struct owns a
# buffer of its own (A2's `.vec .int` field); read by a field of a field,
# by its slice's length, and by its slice handed to a function reading a
# view; a result matched by `T` and `_`. Every function proved, the
# kernel's own term (before: "type %{ i64*, i64 }").
cp packages/nurl-cert/tests/struct_holding_a_slice_of_numbers.nu "$NC/"
"$C" certify "$NC/struct_holding_a_slice_of_numbers.nu" "${CA[@]}" > "$NC/shs.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/shs.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/shs.out" && grep -q "M.leak proved" "$NC/shs.out" \
    && grep -q "term: Cert.elab" "$NC/shs.out" && ! grep -q "assumed: " "$NC/shs.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/struct_holding_a_slice_of_numbers.cert/manifest.json"
then ok "a struct holding a slice of numbers: the struct's own copy, every function proved (AGORA-1187)"
else bad "a struct holding a slice of numbers (AGORA-1187, certify rc $crc)"; head -3 "$NC/shs.out"; fi
# (AGORA-1187) enigma: the same struct shape, a recursive enum in a Box
# and literal arms; every function proved (its term the translator's:
# C.Elab takes no recursive enum yet). Before: unsupported.
cp examples/enigma.nu "$NC/"
"$C" certify "$NC/enigma.nu" "${CA[@]}" > "$NC/eng.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/eng.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/eng.out" && ! grep -q "assumed: " "$NC/eng.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/enigma.cert/manifest.json"
then ok "enigma: every function proved (AGORA-1187)"
else bad "enigma fully proved (AGORA-1187, certify rc $crc)"; head -3 "$NC/eng.out"; fi
# (AGORA-1187) find: certified, conditionally. Its helpers that push only into
# their own Strings change nothing through a borrow (print_match,
# join_path); regex_compile's raw-text pattern is read only; a Regex an arm
# pushes is taken out of its result (`.taker`, AGORA-1618), as nurlc moves
# it; nurl_path_type is a foreign function of a text.
# make_literal_matcher and make_regex_matcher (lending captures of a Vec)
# stay assumed (before: unsupported).
cp examples/find.nu "$NC/"
"$C" certify "$NC/find.nu" "${CA[@]}" > "$NC/fnd.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/fnd.out" | grep -q "^accepted" \
    && grep -q "(.taker " "$NC/find.cert/Program.lean" && ! grep -q "(.cellClone " "$NC/find.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if f.get("main")=="conditional" and f.get("join_path")=="conditional" and f.get("make_literal_matcher")=="unsupported" else 1)' "$NC/find.cert/manifest.json"
then ok "find: accepted, conditionally; a Regex pushed by an arm taken out of its result (AGORA-1187, AGORA-1618)"
else bad "find accepted (AGORA-1187, certify rc $crc)"; head -3 "$NC/fnd.out"; fi
# (AGORA-1187) claude_agent: certified, conditionally. json_arr_push and
# json_obj_set change the Json they are handed in place: their caller's
# owner, taken `inout`, no change through a borrow, so the message
# builders and run_tool are no through-changing functions. input_str's
# raw text points into its Json parameter (`retptr`: a view of it, every
# kind a call's result composes); truncate_for_model hands back the
# String it takes over (`sink`), a move, owned (before: unsupported).
cp examples/claude_agent.nu "$NC/"
"$C" certify "$NC/claude_agent.nu" "${CA[@]}" > "$NC/cag.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/cag.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="conditional" for n in ("main","input_str","truncate_for_model")) else 1)' "$NC/claude_agent.cert/manifest.json"
then ok "claude_agent: accepted, conditionally; Json changed in place inout, input_str's view, truncate_for_model's move (AGORA-1187)"
else bad "claude_agent accepted (AGORA-1187, certify rc $crc)"; head -3 "$NC/cag.out"; fi
# (AGORA-1644) A closure that hands back a function's `Json`: nurlc's copy
# there (`__nurl_ret_copy_v`) is made on no run, and is a use of the answer
cp packages/nurl-cert/tests/closure_hands_back_json.nu "$NC/"
"$C" certify "$NC/closure_hands_back_json.nu" "${CA[@]}" > "$NC/chj.out" 2>&1; chjrc=$?
if [ "$chjrc" = 0 ] && grep -q "^accepted" "$NC/chj.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="conditional" for x in m["coverage"]["functions"]) else 1)' "$NC/closure_hands_back_json.cert/manifest.json"; then
    ok "a closure that hands back a function's Json: every function of the program translated (AGORA-1644)"
else bad "a closure that hands back a function's Json (AGORA-1644, rc $chjrc)"; head -3 "$NC/chj.out"; fi
# (AGORA-1324) A closure handing back a recursive enum its callee makes
# fresh: nurlc's `nurl_strdup` of the answer is a copy it never makes (the
# callee lends on no run), a use; the closure type's interface makes a
# fresh value of the enum (its unfolding's first variant, `.fold`). Every
# function proved (before: "closure type …: a result of type (.mus …)",
# and "nurl_strdup of a (.mus …)").
cp packages/nurl-cert/tests/closure_returns_a_recursive_enum.nu "$NC/"
"$C" certify "$NC/closure_returns_a_recursive_enum.nu" "${CA[@]}" > "$NC/cre.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/cre.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/cre.out" \
    && grep -q "(.fold " "$NC/closure_returns_a_recursive_enum.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/closure_returns_a_recursive_enum.cert/manifest.json"
then ok "a closure handing back a recursive enum: the copy never made is a use, the interface makes one; every function proved (AGORA-1324)"
else bad "a closure handing back a recursive enum (AGORA-1324, certify rc $crc)"; head -3 "$NC/cre.out"; fi
# (AGORA-1323) Numbers stored into a struct's fields (one taken `inout`,
# one of the function's own, one beside a buffer): the field reached and
# nothing changed that A2 sees, every read of one any number (AGORA-1676; no
# `.unpair` of the struct, which would end its views), every function proved,
# the term the kernel's own (before: "store to v0/b").
cp packages/nurl-cert/tests/numbers_in_fields.nu "$NC/"
"$C" certify "$NC/numbers_in_fields.nu" "${CA[@]}" > "$NC/nif.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/nif.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/nif.out" && grep -q "term: Cert.elab" "$NC/nif.out" \
    && ! grep -q "(.unpair " "$NC/numbers_in_fields.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/numbers_in_fields.cert/manifest.json"
then ok "numbers stored into a struct's fields: the struct left whole, every function proved (AGORA-1323, AGORA-1676)"
else bad "numbers stored into a struct's fields (AGORA-1323, certify rc $crc)"; head -3 "$NC/nif.out"; fi
# (AGORA-1326) A payload a match binds, read by calls that lend it, then
# handed whole to a `sink` (on every path, and on one branch only): nurlc
# moves it out of its enum, A2's match by value (`.taker`). Every function
# proved, the term the kernel's own (before: refused, the payload lent and
# its move a copy of a borrowed owner).
cp packages/nurl-cert/tests/payload_to_a_sink.nu "$NC/"
"$C" certify "$NC/payload_to_a_sink.nu" "${CA[@]}" > "$NC/pts.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/pts.out" | grep -q "^accepted" && grep -q "M.safe proved" "$NC/pts.out" && grep -q "term: Cert.elab" "$NC/pts.out" \
    && grep -q "(.taker " "$NC/payload_to_a_sink.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/payload_to_a_sink.cert/manifest.json"
then ok "a payload lent, then handed to a sink: taken out of its enum, every function proved (AGORA-1326)"
else bad "a payload lent, then handed to a sink (AGORA-1326, certify rc $crc)"; head -3 "$NC/pts.out"; fi
# (AGORA-1315) A copy nurlc records at `^ ( shout s )` (`__nurl_ret_copyif`)
# but never makes, shout's answer its own on every call (no `lkind` digit
# other than 0): a use of the answer, so the program translates, the term
# the kernel's own, and no library row is asked for the copy (before:
# "call of __nurl_ret_copyif, not in the program").
cp packages/nurl-cert/tests/return_copy_never_made.nu "$NC/"
"$C" certify "$NC/return_copy_never_made.nu" "${CA[@]}" > "$NC/rcn.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/rcn.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/rcn.out" \
    && grep -q "call __nurl_ret_copyif" "$NC/return_copy_never_made.cert/Program.core" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); ids=[l["id"] for l in m["ledger"]]; sys.exit(0 if "lib-summary:__nurl_ret_copyif" not in ids and all(x["status"] in ("proved","conditional") for x in m["coverage"]["functions"]) else 1)' "$NC/return_copy_never_made.cert/manifest.json"
then ok "a copy nurlc never makes at a return: a use of the call's answer (AGORA-1315)"
else bad "a copy never made at a return (AGORA-1315, certify rc $crc)"; head -3 "$NC/rcn.out"; fi
# (AGORA-1314) A Response holds its finished request by value (no counted
# share of library state): http_body_str's raw text is a stub whose result
# views its argument, so a program reading a body is accepted, every
# function conditional, the Response no cell (before: refused, the result
# lent from a library handle's state).
cp packages/nurl-cert/tests/response_body_view.nu "$NC/"
"$C" certify "$NC/response_body_view.nu" "${CA[@]}" > "$NC/rbv.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/rbv.out" | grep -q "^accepted" \
    && ! grep -q "(.cell" "$NC/response_body_view.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); p=[x for c in m["claims"] if c["id"]=="M.safe" for x in c["premises"]]; sys.exit(0 if "assumed-fn:http_body_str" in p and all(x["status"]=="conditional" for x in m["coverage"]["functions"]) else 1)' "$NC/response_body_view.cert/manifest.json"
then ok "a Response's body: a view of the Response it came from, assumed by a stub (AGORA-1314)"
else bad "a Response's body (AGORA-1314, certify rc $crc)"; head -3 "$NC/rbv.out"; fi
# (AGORA-1304) A handle of the standard library whose state holds nothing
# of the program's own (a `Mutex`, nurlc's `s`) is a share of a block whose
# payload only the library sees: the program accepted (conditional: the
# library's functions on it assumed), the handle a lock's share, `.lk .int`
# (AGORA-1639: two threads may use it at once), the term the
# kernel's own (before: its payload's library destructor refused it).
cp packages/nurl-cert/tests/library_handle_state.nu "$NC/"
"$C" certify "$NC/library_handle_state.nu" "${CA[@]}" > "$NC/lhs.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && head -1 "$NC/lhs.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/lhs.out" \
    && grep -q "(.lk .int)" "$NC/library_handle_state.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="conditional" for x in m["coverage"]["functions"]) else 1)' "$NC/library_handle_state.cert/manifest.json"
then ok "a library handle's own state: a lock share the program does not see into (AGORA-1304, AGORA-1639)"
else bad "a library handle's own state (AGORA-1304, certify rc $crc)"; head -3 "$NC/lhs.out"; fi
# (AGORA-1664) A library function's result that is lent - rc_get's, arc_get's
# and slice_at's part of what they are handed, slice_sub's option of a slice
# of it - is no value of the caller's own in its stub: a program that reads
# one after its source changed or went, which nurlc refuses too, is refused,
# or its reader left untranslated. (Accepted before, with only the library's
# functions assumed.) The nightly run asks it of every probe (coverage.sh).
lentbad=""
lent_probe() { # NAME: NAME.nu, not accepted, or accepted with its main assumed
    "$C" certify "$NC/$1.nu" "${CA[@]}" > "$NC/$1.out" 2>&1
    python3 - "$NC/$1.cert/manifest.json" <<'EOF3' || lentbad="$lentbad $1"
import json, sys
m = json.load(open(sys.argv[1])); st = [f["status"] for f in m["coverage"]["functions"]]
sys.exit(0 if m["program"]["verdict"] != "accepted" or "unsupported" in st else 1)
EOF3
}
for k in rc:rc:Rc arc:arc:Arc; do
    IFS=: read -r pre mod ty <<< "$k"
    cat > "$NC/${pre}_lent.nu" <<EOF3
\$ \`stdlib/std/$mod.nu\`
\$ \`stdlib/core/string.nu\`

@ main → i {
    : ( $ty String ) r ( ${pre}_new [String] ( string_from \`a string long enough to own a heap buffer\` ) )
    : String x ( ${pre}_get [String] r )
    ( ${pre}_free [String] r )
    ^ ( string_len x )
}
EOF3
    lent_probe "${pre}_lent"
done
for n in slice_sub_after_free element_lent_out_of_a_slice_field_then_its_vec_cleared_is_refused rc_view_kept_across_set_through_a_clone; do
    cp "tools/fuzz/holes/$n.nu" "$NC/"; lent_probe "$n"
done
if [ -z "$lentbad" ]; then ok "a library function's lent result is not the caller's own in its stub: five reads past their source, none accepted but where its own reader is assumed (AGORA-1664)"
else bad "a library function's lent result kept past its source, accepted (AGORA-1664):$lentbad"; fi
# (AGORA-1644) A library handle over the program's own types, in a handle of
# the program's whose `_share` only shares it: every function that makes,
# shares or sends one is translated, and what is assumed is the library's.
cp packages/nurl-cert/tests/handle_over_library_handles.nu tools/ncore/certify/closure_reads_a_borrowed_parameter.nu "$NC/"
"$C" certify "$NC/handle_over_library_handles.nu" "${CA[@]}" > "$NC/hlh.out" 2>&1; crc=$?
"$C" verify "$NC/handle_over_library_handles.cert" --formal "$ROOT/formal" > "$NC/hlh.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$NC/hlh.out" \
    && python3 - "$NC/handle_over_library_handles.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1])); st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
sys.exit(0 if all(st[k] == "conditional" for k in ("Kit_drop", "kit_new", "enter", "main")) else 1)
EOF3
then ok "a handle over library handles that hold the program's own types: translated, the library's functions assumed (AGORA-1644)"
else bad "a handle over library handles (AGORA-1644, rc $crc, $vrc)"; head -3 "$NC/hlh.out"; fi
# …and one whose `_share` does more keeps its `k`: no code hides behind a copy
sed 's/@ Kit_share Kit k → Kit {/@ Kit_share Kit k → Kit { ( nurl_println `shared` )/' "$NC/handle_over_library_handles.nu" > "$NC/hlh_hook.nu"
"$C" certify "$NC/hlh_hook.nu" "${CA[@]}" > "$NC/hlhk.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && fn_why "$NC/hlh_hook.cert" "a handle of the program's own: a hook of it" kit_new; then
    ok "a handle whose _share does more than share is not translated (AGORA-1644)"
else bad "a handle whose _share prints (AGORA-1644, rc $crc)"; head -2 "$NC/hlhk.out"; fi
# (AGORA-1644) A closure reading what its function borrows holds a view of
# it: proved whole. One of a type no view of it is translated of is left out
"$C" certify "$NC/closure_reads_a_borrowed_parameter.nu" "${CA[@]}" > "$NC/crb.out" 2>&1; crc=$?
sed 's/( Vec i ) v i k/( Vec String ) v i k/; s/( vec_at \[i\] v j )/( vec_len [String] v )/; s/: ( Vec i ) v ( vec_new \[i\] )/: ( Vec String ) v ( vec_new [String] )/; s/( vec_push \[i\] v 4 )//; s/( vec_push \[i\] v 5 )//; s/( vec_len \[i\] v )/( vec_len [String] v )/' "$NC/closure_reads_a_borrowed_parameter.nu" > "$NC/crb_strings.nu"
"$C" certify "$NC/crb_strings.nu" "${CA[@]}" > "$NC/crbs.out" 2>&1; crc2=$?
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$NC/crb.out" && [ "$crc2" = 0 ] \
    && python3 - "$NC/crb_strings.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1])); f = {x["name"]: x for x in m["coverage"]["functions"]}
sys.exit(0 if f["total"]["status"] == "unsupported" and "captured by name" in f["total"].get("reason", "") and f["longer"]["status"] == "conditional" else 1)
EOF3
then ok "a closure reads what its function borrows through a view of it: proved; a Vec of Strings it captures by name is assumed, not refused (AGORA-1644)"
else bad "a closure over a borrowed parameter (AGORA-1644, rc $crc, $crc2)"; head -3 "$NC/crb.out" "$NC/crbs.out"; fi
# (AGORA-1644) A function that calls one outside the program with no stub of
# its own (`sort_by`, handed a closure) is assumed, the closure's interface
# among its callees; before, the whole program was unsupported. A literal
# that leaves out its last fields, numbers, is a whole value. And where no
# stub can be written, the reason names that function, with why.
cp packages/nurl-cert/tests/calls_the_program_does_not_hold.nu "$NC/"
"$C" certify "$NC/calls_the_program_does_not_hold.nu" "${CA[@]}" > "$NC/cnh.out" 2>&1; crc=$?
"$C" verify "$NC/calls_the_program_does_not_hold.cert" --formal "$ROOT/formal" > "$NC/cnh.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$NC/cnh.out" \
    && python3 - "$NC/calls_the_program_does_not_hold.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1])); st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
row = [r["what"] for r in m["ledger"] if r["id"] == "assumed-fn:sort_in_place"]
sys.exit(0 if st["shelf"] == st["main"] == "conditional" and st["sort_in_place"] == "unsupported"
         and len(row) == 1 and "callees [fn" in row[0] else 1)
EOF3
then ok "a function that calls one the program does not hold is assumed, the closure it hands on among its callees (AGORA-1644)"
else bad "a call of a function the program does not hold (AGORA-1644, rc $crc, $vrc)"; head -3 "$NC/cnh.out"; fi
if grep -q "^unsupported: .*: not translated (.*), and it can not be assumed either (" "$NC/none.out"; then
    ok "a program with no term: the reason names the function that is neither translated nor assumed (AGORA-1644)"
else bad "the function that is neither translated nor assumed is not named (AGORA-1644)"; head -2 "$NC/none.out"; fi
# (AGORA-1678) A stub of a program's own function says all its summary says,
# or is not made: a closure it hands back that will grow what it was handed,
# a view it stores beside the value viewed, a buffer moved through another
# name. And a closure handed back by its name owns only what the core IR says.
# The reader, translated, is refused, or the program has no certificate.
stubbad=""
for n in returned_closure_reserving_a_captured_argument_run_by_the_caller self_view_pushed_into_a_by_value_structs_vec_field_then_its_string_grown_is_refused closure_capturing_by_reference_re_pointed_at_a_parameter_before_it_runs closure_bound_then_returned_over_a_local; do
    cp "tools/fuzz/holes/$n.nu" "$NC/"
    "$C" certify "$NC/$n.nu" "${CA[@]}" > "$NC/$n.out" 2>&1; crc=$?
    [ "$crc" = 0 ] && stubbad="$stubbad $n"
done
if [ -z "$stubbad" ] && grep -q "a closure handed back that changes what the function was handed" "$NC/returned_closure_reserving_a_captured_argument_run_by_the_caller.out"; then
    ok "a stub says all its function's summary says, or is not made: four reads after a change it left out, none accepted (AGORA-1678)"
else bad "a stub that leaves out what its function's summary says (AGORA-1678):$stubbad"; fi
# (AGORA-1677) A push into a field ends the views of what the field holds: a
# slice of it read afterwards is refused, one taken afterwards is not. And
# (AGORA-1674) an index a callee changed is any number: checked, not known.
cat > "$NC/field_view.nu" <<'EOF3'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: St { ( Vec i ) items i n }

@ f inout St s inout i k → i {
    ( vec_push [i] . s items 3 )
    = k + k 1
    : ( Slice i ) sl ( slice_from_vec [i] . s items )
    ^ + ( slice_at [i] sl 0 ) ( vec_at [i] . s items k )
}

@ main → i {
    : ~ St s @ St { ( vec_new [i] ) 0 }
    : ~ i k -1
    ^ - ( f s k ) 6
}
EOF3
awk '/vec_push/ { p = $0; next } { print } /slice_from_vec/ { print p }' "$NC/field_view.nu" > "$NC/field_view_bad.nu"
"$C" certify "$NC/field_view.nu" "${CA[@]}" > "$NC/fv.out" 2>&1; fvrc=$?
"$C" certify "$NC/field_view_bad.nu" "${CA[@]}" > "$NC/fvb.out" 2>&1; fvbrc=$?
if [ "$fvrc" = 0 ] && grep -q "^accepted" "$NC/fv.out" && [ "$fvbrc" != 0 ] && ! grep -q "^accepted" "$NC/fvb.out"; then
    ok "a push into a struct's field: accepted, and a view of the field read across it refused (AGORA-1677)"
else bad "a push into a struct's field (AGORA-1677, rc $fvrc, $fvbrc)"; head -2 "$NC/fv.out" "$NC/fvb.out"; fi
# (AGORA-1674) An Arc's payload handed to a closure that changes it, in a
# function that is not translated: not assumed either (no body that meets the
# signature does this); a closure that reads it, or sends on a channel in it,
# is no such change
cp "$ROOT/tools/fuzz/holes/arc_payload_changed_by_a_closure_parameter_called_on_it_is_refused.nu" "$NC/ap_bad.nu"
cp "$ROOT/tools/fuzz/holes/arc_payload_read_or_sent_through_by_closures_runs_clean.nu" "$NC/ap_good.nu"
"$C" certify "$NC/ap_bad.nu" "${CA[@]}" > "$NC/apb.out" 2>&1; apbrc=$?
# (…through ten names of the payload, and through one given it later, too)
python3 - "$NC/ap_bad.nu" "$NC/ap_names.nu" "$NC/ap_later.nu" <<'PY3' || bad "an Arc's payload handed on through its names: the probe has another form"
import sys
s = open(sys.argv[1], encoding='utf-8').read()
call = '    ( g ( arc_get [App] mine ) )\n'
if s.count(call) != 1:
    sys.exit(1)
names = '    : App p0 ( arc_get [App] mine )\n' + ''.join('    : App p%d p%d\n' % (k + 1, k) for k in range(10)) + '    ( g p10 )\n'
later = '    : App p0 ( arc_get [App] mine )\n    : ~ App q p0\n    = q ( arc_get [App] mine )\n    ( g q )\n'
open(sys.argv[2], 'w', encoding='utf-8').write(s.replace(call, names))
open(sys.argv[3], 'w', encoding='utf-8').write(s.replace(call, later))
PY3
for v in names later; do
    "$C" certify "$NC/ap_$v.nu" "${CA[@]}" > "$NC/ap_$v.out" 2>&1
    fn_why "$NC/ap_$v.cert" "handed to a closure that changes it" || { apbrc=1; cat "$NC/ap_$v.out"; }
done
"$C" certify "$NC/ap_good.nu" "${CA[@]}" > "$NC/apg.out" 2>&1; apgrc=$?
if [ "$apbrc" != 1 ] && [ "$apgrc" = 0 ] && grep -q "^accepted" "$NC/apg.out" && [ -f "$NC/ap_good.cert/manifest.json" ] \
    && fn_why "$NC/ap_bad.cert" "can not be assumed (what a shared handle lends, handed to a closure that changes it)" && ! fn_why "$NC/ap_good.cert" "handed to a closure that changes it"; then
    ok "an Arc's payload handed to a closure that changes it: no stub; to one that reads it or sends through it: as before (AGORA-1674)"
else bad "an Arc's payload handed to a closure (AGORA-1674, rc $apbrc, $apgrc)"; head -2 "$NC/apb.out" "$NC/apg.out"; fi
# (AGORA-1716) An element of a field's Vec read past a push into that Vec is
# refused; a function that releases a part of what it is handed
# (`drops=0.p.h.rows`) and is assumed says so in its stub, so a caller that
# reads an element past it is refused
cat > "$NC/elem_past.nu" <<'EOF3'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Tab { ( Vec String ) names i n }

@ f inout Tab t → i {
    : String s ( vec_at [String] . t names 0 )
    ( vec_clear [String] . t names )
    ^ ( string_len s )
}

@ main → i {
    : ~ Tab t @ Tab { ( vec_new [String] ) 0 }
    ( vec_push [String] . t names ( string_from `one` ) )
    ^ ( f t )
}
EOF3
"$C" certify "$NC/elem_past.nu" "${CA[@]}" > "$NC/ep.out" 2>&1; eprc=$?
cp "$ROOT/tools/fuzz/holes/struct_read_out_of_a_param_field_and_its_field_handed_to_a_clearing_callee.nu" "$NC/part_released.nu"
"$C" certify "$NC/part_released.nu" "${CA[@]}" > "$NC/ed.out" 2>&1; edrc=$?
if [ "$eprc" != 0 ] && [ "$edrc" != 0 ] && grep -q "the verified checker refuses" "$NC/ep.out" && grep -q "the verified checker refuses" "$NC/ed.out"; then
    ok "an element read past a change of its Vec, in the function or by an assumed one that releases a part of its argument: refused (AGORA-1716)"
else bad "an element read past a change of its Vec (AGORA-1716, rc $eprc, $edrc)"; head -2 "$NC/ep.out" "$NC/ed.out"; fi
# (AGORA-1738) An Arc's payload read after its last share was given away: the
# checker refuses it, and with a second share alive it does not
cat > "$NC/arc_gone.nu" <<'EOF3'
$ `stdlib/std/arc.nu`
$ `stdlib/core/string.nu`

: App { String name i n }

@ gone sink ( Arc App ) a → v {}

@ main → i {
    : ( Arc App ) a ( arc_new [App] @ App { ( string_from `a name long enough for the heap` ) 0 } )
    : ( Arc App ) b ( arc_clone [App] a )
    : App p ( arc_get [App] a )
    ( gone b )
    ^ . p n
}
EOF3
sed 's/( gone b )/( gone a )/' "$NC/arc_gone.nu" > "$NC/arc_gone_bad.nu"
"$C" certify "$NC/arc_gone.nu" "${CA[@]}" > "$NC/ag.out" 2>&1; agrc=$?
"$C" certify "$NC/arc_gone_bad.nu" "${CA[@]}" > "$NC/agb.out" 2>&1; agbrc=$?
if [ "$agrc" = 0 ] && grep -q "M.safe proved" "$NC/ag.out" && [ "$agbrc" != 0 ] && grep -q "the verified checker refuses" "$NC/agb.out"; then
    ok "an Arc's payload read while a share lives: proved; after its share was given away: refused (AGORA-1738)"
else bad "an Arc's payload read (AGORA-1738, rc $agrc, $agbrc)"; head -2 "$NC/ag.out" "$NC/agb.out"; fi
# (AGORA-2264) An assumed function that changes what a slice it is handed views:
# its signature can not say so, so it is not assumed, and what calls it has no term.
# One that only reads through the slice is assumed.
cat > "$NC/thru_slice.nu" <<'EOF3'
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

unsafe @ first ( Slice ( Vec String ) ) ss → i { ^ ( vec_len [String] ( slice_at [( Vec String )] ss 0 ) ) }

@ main → i {
    : ( Vec ( Vec String ) ) vs ( vec_new [( Vec String )] )
    ( vec_push [( Vec String )] vs ( vec_new [String] ) )
    ^ ( first ( slice_from_vec [( Vec String )] vs ) )
}
EOF3
sed 's/{ ^ ( vec_len/{ ( vec_push [String] ( slice_at [( Vec String )] ss 0 ) ( string_new ) ) ^ ( vec_len/; s/^    ^ ( first/    ^ - 1 ( first/' "$NC/thru_slice.nu" > "$NC/thru_slice_grown.nu"
"$C" certify "$NC/thru_slice.nu" "${CA[@]}" > "$NC/ts.out" 2>&1; tsrc=$?
"$C" certify "$NC/thru_slice_grown.nu" "${CA[@]}" > "$NC/tsg.out" 2>&1; tsgrc=$?
if [ "$tsrc" = 0 ] && [ "$tsgrc" = 2 ] && grep -q "what a slice it is handed views, changed" "$NC/tsg.out"; then
    ok "an assumed function that reads through a slice of owners: accepted; one that grows an element through it: not assumed (AGORA-2264)"
else bad "an assumed function over a slice of owners (AGORA-2264, rc $tsrc, $tsgrc)"; head -2 "$NC/ts.out" "$NC/tsg.out"; fi
# …and a closure that can be neither translated nor assumed, and changes what it is
# handed: a function that calls a closure of its type has no term either, and one
# that calls a closure of another type keeps its own.
cat > "$NC/clo_cut.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: G { ( Vec String ) v ( Vec s ) b }

@ fill ( @ v G ) f → v {
    : G h @ G { ( vec_new [String] ) ( vec_new [s] ) }
    ( vec_push [String] . h v ( string_from `a` ) )
    ( f h )
}

@ twice ( @ i i ) f → i { ^ ( f ( f 1 ) ) }

@ main → i {
    ( fill \ G x → v { ( vec_push [s] . x b ( string_data ( vec_at [String] . x v 0 ) ) ) } )
    ^ - ( twice \ i n → i { ^ + n 1 } ) 3
}
EOF3
"$C" certify "$NC/clo_cut.nu" "${CA[@]}" -o "$NC/clo_cut.cert" > "$NC/cc.out" 2>&1; ccrc=$?
if [ "$ccrc" = 0 ] && python3 - "$NC/clo_cut.cert/manifest.json" <<'EOF2'
import json, sys
fns = {f['name']: f for f in json.load(open(sys.argv[1], encoding='utf-8'))['coverage']['functions']}
assert fns['fill']['status'] == 'unsupported' and 'a closure it may call, is none' in fns['fill']['reason'], fns['fill']
assert fns['twice']['status'] in ('proved', 'conditional'), fns['twice']
EOF2
then ok "a closure with no term that changes its argument: the callers of its type have none, the others do (AGORA-2264)"
else bad "a closure with no term that changes its argument (AGORA-2264, rc $ccrc)"; head -3 "$NC/cc.out"; fi
# …but where it takes its argument `inout`, its type says the change: the caller
# keeps its term, and an element kept across the call is refused.
cat > "$NC/clo_inout.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: G { ( Vec String ) v ( Vec s ) b }

@ fill ( @ v inout G ) f → i {
    : ~ G h @ G { ( vec_new [String] ) ( vec_new [s] ) }
    ( vec_push [String] . h v ( string_from `a` ) )
    : String e ( vec_at [String] . h v 0 )
    : i n ( string_len e )
    ( f h )
    ^ n
}

@ main → i { ^ - ( fill \ inout G x → v { ( vec_push [s] . x b `t` ) ( vec_clear [String] . x v ) } ) 1 }
EOF3
sed 's/^    ^ n$/    ^ ( string_len e )/' "$NC/clo_inout.nu" > "$NC/clo_inout_bad.nu"
"$C" certify "$NC/clo_inout.nu" "${CA[@]}" > "$NC/ci.out" 2>&1; circ=$?
"$C" certify "$NC/clo_inout_bad.nu" --core-only "${CA[@]}" > "$NC/cib.out" 2>&1; cibrc=$?
if [ "$circ" = 0 ] && [ "$cibrc" = 3 ] && grep -q "the verified checker refuses fill" "$NC/cib.out"; then
    ok "a closure with no term that changes its inout argument: accepted; an element kept over the call: refused (AGORA-2264)"
else bad "a closure with no term that changes its inout argument (AGORA-2264, rc $circ, $cibrc)"; head -2 "$NC/ci.out" "$NC/cib.out"; fi
# (AGORA-2252) A name for a field of an element, and a field beside the Vec that
# holds the element changed by a call under it: nurlc follows the path, the loan in
# the term is of the whole struct, so the function is assumed and not refused. The
# Vec itself cleared under the name is refused, and no change at all is proved.
cat > "$NC/elem_name.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Blk { ( Vec String ) lines i id }
: G { ( Vec Blk ) blocks ( Vec i ) known }

@ learn G g i x → v { ( vec_push [i] . g known x ) }

@ through G g i b → i {
    : ( Vec String ) ls . ( vec_at [Blk] . g blocks b ) lines
    : ~ i n 0
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        ( learn g j )
        = n + n ( string_len ( vec_at [String] ls j ) )
        = j + j 1
    }
    ^ n
}

@ main → i {
    : G g @ G { ( vec_new [Blk] ) ( vec_new [i] ) }
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l ( string_from `a` ) )
    ( vec_push [Blk] . g blocks @ Blk { l 1 } )
    ^ - ( through g 0 ) 1
}
EOF3
sed '/^        ( learn g j )$/d' "$NC/elem_name.nu" > "$NC/elem_name_read.nu"
sed 's/^        ( learn g j )$/        ( vec_clear [Blk] . g blocks )/' "$NC/elem_name.nu" > "$NC/elem_name_bad.nu"
"$C" certify "$NC/elem_name.nu" "${CA[@]}" > "$NC/en.out" 2>&1; enrc=$?
"$C" certify "$NC/elem_name_read.nu" "${CA[@]}" > "$NC/enr.out" 2>&1; enrrc=$?
"$C" certify "$NC/elem_name_bad.nu" --core-only "${CA[@]}" > "$NC/enb.out" 2>&1; enbrc=$?
if [ "$enrc" = 0 ] && grep -q "M.safe assumed" "$NC/en.out" && [ "$enrrc" = 0 ] && ! grep -q "M.safe assumed" "$NC/enr.out" \
    && [ "$enbrc" = 3 ] && grep -q "the verified checker refuses through" "$NC/enb.out"; then
    ok "a name for an element's field: proved; a field beside its Vec changed under it: assumed; the Vec cleared: refused (AGORA-2252)"
else bad "a name for an element's field (AGORA-2252, rc $enrc, $enrrc, $enbrc)"; head -2 "$NC/en.out" "$NC/enr.out" "$NC/enb.out"; fi
# (AGORA-2252) A parameter's field changed through a name for it, where the summary
# names no change of the parameter (its `thru`, or none for numbers stored): nurlc
# accepts it, the term holds the parameter frozen, so the function is assumed and
# not refused. A push through the name, which the summary does name, is proved.
cat > "$NC/fn_push.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Config { String name ( Vec i ) xs }

@ change Config c → i {
    : ( Vec i ) l . c xs
    ( vec_push [i] l 2 )
    ^ ( vec_len [i] l )
}

@ main → i {
    : Config c @ Config { ( string_from `m` ) ( vec_new [i] ) }
    ^ ? > ( change c ) 9 1 0
}
EOF3
sed 's/( vec_push \[i\] l 2 )/( vec_clear [i] l )/' "$NC/fn_push.nu" > "$NC/fn_clear.nu"
sed 's/( vec_push \[i\] l 2 )/( vec_put [i] l 0 2 )/' "$NC/fn_push.nu" > "$NC/fn_put.nu"
fnbad=0
"$C" certify "$NC/fn_push.nu" "${CA[@]}" > "$NC/fn_push.out" 2>&1 && grep -q "M.safe proved" "$NC/fn_push.out" || fnbad=1
for v in clear put; do
    "$C" certify "$NC/fn_$v.nu" "${CA[@]}" > "$NC/fn_$v.out" 2>&1 && grep -q "M.safe assumed" "$NC/fn_$v.out" || fnbad=1
done
if [ "$fnbad" = 0 ]; then ok "a parameter's field pushed into through a name: proved; cleared or stored into: assumed, not refused (AGORA-2252)"
else bad "a parameter's field changed through a name (AGORA-2252)"; head -2 "$NC"/fn_{push,clear,put}.out; fi
# (AGORA-1758) A cursor over a Vec, handed back by a function: the Vec grown,
# or given away, before a read through the cursor is refused
cat > "$NC/cur_ok.nu" <<'EOF3'
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Cur { ( Slice i ) data i pos }

@ over ( Vec i ) xs → Cur { ^ @ Cur { ( slice_from_vec [i] xs ) 0 } }

@ eat sink ( Vec i ) v → v {}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : Cur c ( over v )
    : i n ( slice_len [i] . c data )
    ^ - n 1
}
EOF3
sed 's/^    : i n /    ( vec_push [i] v 8 )\n    : i n /' "$NC/cur_ok.nu" > "$NC/cur_grown.nu"
sed 's/^    : i n /    ( eat v )\n    : i n /' "$NC/cur_ok.nu" > "$NC/cur_gone.nu"
curbad=0
"$C" certify "$NC/cur_ok.nu" "${CA[@]}" > "$NC/cur_ok.out" 2>&1 && grep -q "M.safe proved" "$NC/cur_ok.out" || curbad=1
for v in grown gone; do
    "$C" certify "$NC/cur_$v.nu" "${CA[@]}" > "$NC/cur_$v.out" 2>&1 && curbad=1
    grep -q "the verified checker refuses" "$NC/cur_$v.out" || curbad=1
done
if [ "$curbad" = 0 ]; then ok "a cursor over a Vec handed back: proved; read after the Vec grew or was given away: refused (AGORA-1758)"
else bad "a cursor over a Vec handed back (AGORA-1758)"; head -2 "$NC/cur_ok.out" "$NC/cur_grown.out" "$NC/cur_gone.out"; fi
# (AGORA-1738, review of github#3705) An `unsafe` function that replaces what
# an Arc shares, itself (it may take its share over: the other shares still
# read the payload) or through a closure, has no stub, whatever its summary
# says of a handle that locks for itself
cat > "$NC/arc_swap.nu" <<'EOF3'
$ `stdlib/std/arc.nu`
$ `stdlib/core/string.nu`

unsafe @ swap sink ( Arc String ) a → v {
    ( arc_set [String] a ( string_from `another text long enough for the heap` ) )
}

@ main → i {
    : ( Arc String ) a ( arc_new [String] ( string_from `a text long enough for the heap` ) )
    : ( Arc String ) b ( arc_clone [String] a )
    : String s ( arc_get [String] a )
    ( swap b )
    ^ - ( string_len s ) 31
}
EOF3
cat > "$NC/arc_swap_clo.nu" <<'EOF3'
$ `stdlib/std/arc.nu`
$ `stdlib/core/string.nu`

: In { ( Arc String ) t i n }

@ run ( @ v In ) g ( Arc In ) a → v { ( g ( arc_get [In] a ) ) }

unsafe @ swapper ( Arc In ) a → v {
    ( run \ In x → v { ( arc_set [String] . x t ( string_from `another text long enough for the heap` ) ) } a )
}

@ main → i {
    : ( Arc In ) a ( arc_new [In] @ In { ( arc_new [String] ( string_from `a text long enough for the heap` ) ) 0 } )
    : String s ( arc_get [String] . ( arc_get [In] a ) t )
    ( swapper a )
    ^ - ( string_len s ) 31
}
EOF3
swbad=0
for v in arc_swap arc_swap_clo; do
    "$C" certify "$NC/$v.nu" "${CA[@]}" > "$NC/$v.out" 2>&1 && swbad=1
    grep -q "can not be assumed either (what a" "$NC/$v.out" || swbad=1
done
if [ "$swbad" = 0 ]; then ok "an unsafe function that replaces an Arc's payload, itself or through a closure: no stub (AGORA-1738)"
else bad "an unsafe function that replaces an Arc's payload (AGORA-1738)"; head -2 "$NC/arc_swap.out" "$NC/arc_swap_clo.out"; fi
# (AGORA-1644) What a scalar instruction answers has no value in the model of
# what a program computes: `fmodel` says so, and writes no model that names it
NURL_STDLIB="$ROOT" "$NURLC" --emit-core=values "$ROOT/tools/ncore/certify/scalar_instructions.nu" > "$NC/si.core" 2> /dev/null
"$C" fmodel "$NC/si.core" > "$NC/si.lean" 2> "$NC/si.err"; sic=$?
if [ "$sic" = 2 ] && grep -q "^unsupported: bits: nurl_[a-z]* (values)" "$NC/si.err"; then
    ok "a scalar instruction: no model of its value, said so (AGORA-1644)"
else bad "a scalar instruction in the values mode (AGORA-1644, exit $sic)"; head -2 "$NC/si.err"; fi
# (AGORA-1676) An assumed function that takes a struct `inout` keeps it
# `inout` in its stub, whatever its summary leaves out: a view of a field read
# after a call of one that gives the struct another value is refused
cat > "$NC/set_whole.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: M { String name i n }

unsafe @ set inout M m → v {
    = . m n 1
    : i _x {
        = m @ M { ( string_from `another name, on the heap` ) 2 }
        3
    }
}

@ f inout M m → i {
    : s t ( string_data . m name )
    ( set m )
    ^ ( nurl_str_len t )
}

@ main → i {
    : ~ M m @ M { ( string_from `a name on the heap` ) 0 }
    ^ ( f m )
}
EOF3
"$C" certify "$NC/set_whole.nu" "${CA[@]}" > "$NC/sw.out" 2>&1; swrc=$?
if [ "$swrc" != 0 ] && grep -q "^refused: the verified checker" "$NC/sw.out"; then
    ok "a view of a field read after an assumed function changed the struct: refused (AGORA-1676)"
else bad "a view read after an assumed function changed its owner (AGORA-1676, rc $swrc)"; head -2 "$NC/sw.out"; fi
# (AGORA-1830) A function that hands its parameter to a thread in a closure
# takes it over: nurlc's core IR says so (`sink=0`), the assumed function's stub
# with it, and a caller that reads it afterwards is refused. The same program
# without the reads is accepted; an IR of a nurlc that did not say it is of an
# older format, and refused as such.
cat > "$NC/took.nu" <<'EOF3'
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

@ serve ( Vec i ) names → v {
    : ( @ v ) job \ → v { ( nurl_println_int ( vec_at [i] names 0 ) ) }
    ?? ( thread_spawn job ) { T th → { : i _r ( thread_join th ) } F _ → {} }
}

@ main → i {
    : ~ ( Vec i ) t ( vec_new [i] )
    ( vec_push [i] t 7 )
    ( serve t )
    // later
    ^ 0
}
EOF3
sed 's|    // later|    ( nurl_println_int ( vec_len [i] t ) )|' "$NC/took.nu" > "$NC/tookx.nu"
"$C" certify "$NC/took.nu" "${CA[@]}" > "$NC/took.out" 2>&1; tkrc=$?
"$C" certify "$NC/tookx.nu" "${CA[@]}" > "$NC/tookx.out" 2>&1; tkx=$?
sed 's/^version	7$/version	6/' "$NC/took.cert/Program.core" > "$NC/took5.core"
"$C" translate "$NC/took5.core" > "$NC/took5.out" 2>&1; tk4=$?
if [ "$tkrc" = 0 ] && [ "$tkx" != 0 ] && grep -q "^refused: the verified checker" "$NC/tookx.out" \
    && grep -q "^sum	serve	1	sink=0" "$NC/took.cert/Program.core" && [ "$tk4" = 1 ] && grep -q "format older than 7" "$NC/took5.out"; then
    ok "a parameter handed to a thread in a closure is taken over: a read of it after the call refused (AGORA-1830)"
else bad "a parameter handed to a thread in a closure (AGORA-1830, rc $tkrc, $tkx, $tk4)"; head -2 "$NC/took.out" "$NC/tookx.out" "$NC/took5.out"; fi
# (AGORA-1830) A closure handed back over the payload of an option its function
# was lent: the core IR names the parameter its result views (`rlend`), which no
# stub's signature says, so the function is not assumed
cp "$ROOT/tools/fuzz/holes/closure_over_an_option_parameters_payload_run_after_the_option_is_given_away.nu" "$NC/rlend.nu"
"$C" certify "$NC/rlend.nu" "${CA[@]}" > "$NC/rlend.out" 2>&1; rlrc=$?
if [ "$rlrc" != 1 ] && fn_why "$NC/rlend.cert" "a result that views a parameter, which its signature does not say"; then
    ok "a closure over a parameter's payload, handed back by a function not translated: not assumed (AGORA-1830)"
else bad "a closure over a parameter's payload handed back (AGORA-1830, rc $rlrc)"; head -2 "$NC/rlend.out"; fi
# (AGORA-1676) Two windows of one Vec, one written through while the other is
# read, in a function whose struct also changes a number: a certificate, the
# library's windows assumed; a window written through after its Vec grew: refused
cat > "$NC/win.nu" <<'EOF3'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: M { ( Vec i ) si ( Vec i ) xr i drain }

@ row inout M m i k → i { ^ + . m drain k }

@ mix inout M m → v {
    : ( Slice i ) s ( slice_from_vec [i] . m si )
    : ( Slice i ) w ( slice_window [i] s ( row m 0 ) 1 )
    : ( Slice i ) x ( slice_window [i] s 1 1 )
    ( slice_put [i] w 0 ( slice_at [i] x 0 ) )
    = . m drain 1
}

@ main → i {
    : ~ M m @ M { ( vec_new [i] ) ( vec_new [i] ) 0 }
    ( vec_push [i] . m si 4 )
    ( vec_push [i] . m si 9 )
    ( mix m )
    ^ - ( vec_at [i] . m si 0 ) 9
}
EOF3
sed 's/    : ( Slice i ) x ( slice_window \[i\] s 1 1 )/&\n    ( vec_push [i] . m si 3 )/' "$NC/win.nu" > "$NC/winx.nu"
"$C" certify "$NC/win.nu" "${CA[@]}" > "$NC/win.out" 2>&1; wn=$?
"$C" certify "$NC/winx.nu" "${CA[@]}" > "$NC/winx.out" 2>&1; wx=$?
if [ "$wn" = 0 ] && [ "$wx" != 0 ] && grep -q "^refused: the verified checker" "$NC/winx.out"; then
    ok "a Vec written through one window while another is read: accepted; after the Vec grew: refused (AGORA-1676)"
else bad "windows of one Vec (AGORA-1676, rc $wn, $wx)"; head -2 "$NC/win.out" "$NC/winx.out"; fi
# (AGORA-1758) A slice of numbers handed back that `rviews` names a parameter
# of: a lent slice of it. Read while the parameter stands: a certificate, the
# library's window assumed; read after what it views changed: refused
cat > "$NC/key_lent.nu" <<'EOF3'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Tab { ( Vec i ) buf i n }

@ key Tab t i a i n → ( Slice i ) { ^ ( slice_window [i] ( slice_from_vec [i] . t buf ) a n ) }

@ main → i {
    : ~ Tab t @ Tab { ( vec_new [i] ) 0 }
    ( vec_push [i] . t buf 7 )
    ( vec_push [i] . t buf 8 )
    : ( Slice i ) s ( key t 1 1 ) ^ - ( slice_len [i] s ) 1
}
EOF3
cat > "$NC/key_stale.nu" <<'EOF3'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Tab { ( Vec i ) buf i n }

@ key Tab t i a i n → ( Slice i ) { ^ ( slice_window [i] ( slice_from_vec [i] . t buf ) a n ) }

@ main → i {
    : ~ Tab t @ Tab { ( vec_new [i] ) 0 }
    ( vec_push [i] . t buf 7 )
    ( vec_push [i] . t buf 8 )
    : ( Slice i ) s ( key t 0 1 ) ( vec_clear [i] . t buf ) ^ ( slice_at [i] s 0 )
}
EOF3
"$C" certify "$NC/key_lent.nu" "${CA[@]}" > "$NC/kl.out" 2>&1; kl=$?
"$C" certify "$NC/key_stale.nu" "${CA[@]}" > "$NC/ks.out" 2>&1; ks=$?
if [ "$kl" = 0 ] && [ "$ks" != 0 ] && grep -q "^refused: the verified checker" "$NC/ks.out"; then
    ok "a slice out of a parameter's field, handed back: lent; read after the field changed: refused (AGORA-1758)"
else bad "a slice handed back out of a parameter's field (AGORA-1758, rc $kl, $ks)"; head -2 "$NC/kl.out" "$NC/ks.out"; fi
# (AGORA-1304) A payload the arm moves out whole, of a result or an option
# a local binding holds (a buffer into a binding, a struct into an option's
# literal): A2's match by value. Every function proved, the term the
# kernel's own (before: lent, its move a copy of a borrowed owner, refused
# by the verified checker).
cp packages/nurl-cert/tests/payload_moved_out_of_a_result.nu "$NC/"
"$C" certify "$NC/payload_moved_out_of_a_result.nu" "${CA[@]}" > "$NC/pmo.out" 2>&1; crc=$?
"$C" verify "$NC/payload_moved_out_of_a_result.cert" --formal "$ROOT/formal" > "$NC/pmo.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/pmo.out" | grep -q "^accepted" && grep -q "term: Cert.elab" "$NC/pmo.out" \
    && grep -q "(.taker " "$NC/payload_moved_out_of_a_result.cert/Program.lean" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if all(x["status"]=="proved" for x in m["coverage"]["functions"]) else 1)' "$NC/payload_moved_out_of_a_result.cert/manifest.json"
then ok "a payload moved out of its result: taken, every function proved (AGORA-1304)"
else bad "a payload moved out of its result (AGORA-1304, certify rc $crc, verify rc $vrc)"; head -3 "$NC/pmo.out"; fi
# (AGORA-1301) A `vec_at` of an element that is not a number, read in
# place: lent (A2's `at`), bound (a binding codegen links to no owner,
# CORE_VF_UNLINKED, is a view) and read by callees that only read it; every
# function proved, the term the translator's (C.Elab stays stricter). The
# element lent to a call that clears its Vec is refused by the verified
# checker, as nurlc refuses it: the lend still depends on the Vec.
for n in vec_string_elements_read_in_place vec_string_element_lent_to_a_call_that_clears_its_vec_refused; do
    cp "packages/nurl-cert/tests/$n.nu" "$NC/"
done
"$C" certify "$NC/vec_string_elements_read_in_place.nu" "${CA[@]}" > "$NC/vsr.out" 2>&1; crc=$?
"$C" verify "$NC/vec_string_elements_read_in_place.cert" --formal "$ROOT/formal" > "$NC/vsr.vout" 2>&1; vrc=$?
"$C" certify "$NC/vec_string_element_lent_to_a_call_that_clears_its_vec_refused.nu" "${CA[@]}" > "$NC/vsc.out" 2>&1; rrc=$?
"$C" verify "$NC/vec_string_element_lent_to_a_call_that_clears_its_vec_refused.cert" --formal "$ROOT/formal" > "$NC/vsc.vout" 2>&1; rvrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && head -1 "$NC/vsr.out" | grep -q "^accepted" \
    && grep -q "M.safe proved" "$NC/vsr.out" && grep -q "M.leak proved" "$NC/vsr.out" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(n)=="proved" for n in ("len_at","main")) else 1)' "$NC/vec_string_elements_read_in_place.cert/manifest.json" \
    && [ "$rrc" = 3 ] && [ "$rvrc" = 0 ] && grep -q "C.certOK2B is false" "$NC/vsc.out" \
    && [ ! -e "$NC/vec_string_element_lent_to_a_call_that_clears_its_vec_refused.cert/Claims.lean" ]
then ok "a vec_at of String and Vec elements read in place: lent, every function proved; lent to a call that clears its Vec, refused (AGORA-1301)"
else bad "a vec_at of an element that is not a number (AGORA-1301, certify rc $crc / $rrc, verify rc $vrc / $rvrc)"; head -3 "$NC/vsr.out" "$NC/vsc.out"; fi
for n in fwrite netc; do
    "$C" certify "$NC/$n.nu" "${CA[@]}" > "$NC/$n.out" 2>&1; crc=$?
    "$C" verify "$NC/$n.cert" --formal "$ROOT/formal" > "$NC/$n.vout" 2>&1; vrc=$?
    if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && python3 - "$NC/$n.cert/manifest.json" "$n" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1])); n = sys.argv[2]
nc = [c for c in m["claims"] if c["id"] == "N.cap"][0]
ch = {w["class"]: [x.split(" (")[0] for x in w["chain"]] for w in m["capabilities"]["classes"]}
fns = {f["name"] for f in m["capabilities"]["functions"]}
# (AGORA-1187: `write_file` is taken into the term, assumed by a stub, so
# a run enters it and its chains start there)
# (AGORA-1187: so are `tcp_connect` and `tcp_close_conn`, whose `TcpConn`
# is a cell share)
ok = m["program"]["verdict"] == "accepted" and nc["status"] == "assumed" and fns == ({"main", "save", "write_file"} if n == "fwrite" else {"main", "ping", "tcp_connect", "tcp_close_conn"})
if n == "fwrite":
    ok = ok and ch.get("fs.write", [])[:1] == ["write_file"] and ch["fs.write"][-1] == "fopen" \
        and not any(c.startswith("net.") for c in ch) and "create, write or remove files" in nc["sentence"]["en"].split("It never:")[0]
else:
    ok = ok and ch.get("net.connect", [])[:1] == ["tcp_connect"] and ch["net.connect"][-1] == "nurl_tcp_connect_ms" \
        and ch.get("net.io", [])[:1] == ["tcp_close_conn"] and ch["net.io"][-1] == "nurl_tcp_close" \
        and "fs.write" not in ch and "open network connections" in nc["sentence"]["en"].split("It never:")[0]
sys.exit(0 if ok else 1)
EOF3
    then ok "$n: a result-returning library call certified conditionally; N.cap names what it reaches, and the bundle verifies"
    else bad "$n: N.cap of a result-returning library call (certify rc $crc, verify rc $vrc)"; tail -3 "$NC/$n.out"; fi
done
# The words keep the records of the library functions the term takes in
# (`write_file`, a stub; `heap_free_with`, handed a closure it forwards to
# one that only runs it — `invoke_only` up the chain since AGORA-1359, its
# stub built): both `fn` lines are in their Elab.lean. (History of the
# left-out arm: until AGORA-1187 netc's `tcp_connect` was the one left out;
# its `TcpConn` is a cell share now, and its stub is built. Until AGORA-1303
# `vec_each` was: a closure it only runs is a call its stub names now. Until
# AGORA-1359 `heap_free_with` was: a closure it forwards to one that only
# runs it is invoke_only up the chain now.)
cat > "$NC/vmap.nu" <<'EOF3'
$ `stdlib/std/heap.nu`

@ total ( Heap i ) h → i {
    ( heap_free_with [i] h \ i x → v { ( nurl_print_int x ) } )
    ^ 0
}

@ main → i {
    : ( Heap i ) h ( heap_new [i] )
    ^ ( total h )
}
EOF3
"$C" certify "$NC/vmap.nu" "${CA[@]}" > "$NC/vmap.out" 2>&1
fnline() { python3 -c 'import sys; print(" (nat_lit 0x16e66) (nat_lit 0x1" + sys.argv[1].encode()[::-1].hex() + ")")' "$1"; }
if [ -f "$NC/fwrite.cert/Elab.lean" ] && grep -qF "$(fnline write_file)" "$NC/fwrite.cert/Elab.lean" \
    && grep -q "^fn	heap_free_with__i64	" "$NC/vmap.cert/Program.core" \
    && [ -f "$NC/vmap.cert/Elab.lean" ] && grep -qF "$(fnline heap_free_with__i64)" "$NC/vmap.cert/Elab.lean"; then
    ok "the words keep a library function the term takes in, including one newly taken in (invoke_only up the forwarding chain)"
else bad "the words keep a library function the term takes in, including one newly taken in (invoke_only up the forwarding chain)"; fi

# Tampering with N.cap: each is refused by verify.
K="$NC/prints.cert"
kfresh() { rm -rf "$NC/k"; cp -r "$K" "$NC/k"; }
krehash() {
    python3 - "$NC/k/manifest.json" "$1" "$2" <<'EOF3'
import hashlib, json, sys
p, k, f = sys.argv[1:]; m = json.load(open(p))
m["hashes"][k] = hashlib.sha256(open(f, "rb").read()).hexdigest()
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
}
kexpect() {
    out="$("$C" verify "$NC/k" --formal "$ROOT/formal" 2>&1)"; rc=$?
    if [ "$rc" != 0 ] && printf '%s\n' "$out" | grep -q "FAIL  .*$2"; then ok "$1"
    else bad "$1 (verify rc $rc; expected a FAIL naming: $2)"; printf '%s\n' "$out" | grep -v "^  ok" | sed 's/^/        /'; fi
}
# (a) the list cut short in Caps.lean and the manifest alike: the template
# check passes, the capabilities made again differ (main's index gone)
kfresh
python3 - "$NC/k" <<'EOF3'
import json, os, re, sys
d = sys.argv[1]; p = os.path.join(d, "manifest.json"); m = json.load(open(p))
m["capabilities"]["runs"] = []
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
c = open(os.path.join(d, "Caps.lean")).read()
open(os.path.join(d, "Caps.lean"), "w").write(re.sub(r"def runs : List Nat := \[[0-9, ]*\]", "def runs : List Nat := []", c))
EOF3
krehash caps_lean "$NC/k/Caps.lean"
kexpect "N.cap's list emptied in Caps.lean and the manifest: refused" "the capabilities are the ones"
# (b) the table edited (nurl_println made pure), its hash updated
kfresh; sed -i 's/^nurl_println\tstdio.out\t/nurl_println\tcompute\t/' "$NC/k/caps.tsv"; krehash caps_tsv "$NC/k/caps.tsv"
kexpect "caps.tsv edited to call a print pure, its hash updated: refused" "the capabilities are the ones"
# (c) the table edited, hash kept
kfresh; sed -i 's/^nurl_println\tstdio.out\t/nurl_println\tcompute\t/' "$NC/k/caps.tsv"
kexpect "caps.tsv edited, its hash kept: refused" "caps.tsv hashes as recorded"
# (d) a class dropped from the manifest
kfresh
python3 - "$NC/k/manifest.json" <<'EOF3'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
m["capabilities"]["classes"] = [w for w in m["capabilities"]["classes"] if w["class"] != "stdio.out"]
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
kexpect "a class dropped from the manifest's capabilities: refused" "the capabilities are the ones"
# (e) the sentence made to say it never prints
kfresh
python3 - "$NC/k/manifest.json" <<'EOF3'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
for c in m["claims"]:
    if c["id"] == "N.cap":
        c["sentence"]["en"] = c["sentence"]["en"].replace("write to standard output", "do nothing")
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
kexpect "N.cap's sentence edited: refused" "N.cap's sentences name exactly the classes"
# (f) the proof removed, the status kept
kfresh; rm "$NC/k/Caps.lean"
kexpect "Caps.lean removed, N.cap still proved in the manifest: refused" "Caps.lean hashes as recorded"
# (g) the theorem weakened in Caps.lean, its hash updated
kfresh; sed -i 's/= true := by decide +kernel/= true ∨ True := by decide +kernel/' "$NC/k/Caps.lean"; krehash caps_lean "$NC/k/Caps.lean"
kexpect "Caps.lean's check weakened, its hash updated: refused" "Caps.lean is the template"
# (h) the kernel itself: a list that leaves out a function the program
# calls is not closed, and Lean refuses Cert.runs_closed (the module way,
# so no template check stands between): what guards a wrong list from the
# scan that makes it.
KW="$NC/kw"; mkdir -p "$KW"
KB="$NC/closure.cert"
sed 's/def runs : List Nat := \[[0-9, ]*\]/def runs : List Nat := [0]/' "$KB/Caps.lean" > "$KW/Caps.lean"
grep -q 'def runs : List Nat := \[0\]' "$KW/Caps.lean" && ! cmp -s "$KW/Caps.lean" "$KB/Caps.lean" \
    || bad "the closure program's list has more than its first function"
if ( cd "$ROOT/formal" && lake env lean --root="$KB" -o "$KW/Program.olean" "$KB/Program.lean" > "$KW/p.log" 2>&1 \
        && ! LEAN_PATH="$KW" lake env lean "$KW/Caps.lean" > "$KW/k.log" 2>&1 ) && grep -q "C.capsOKB P entry runs = true" "$KW/k.log" && grep -q "is false" "$KW/k.log"; then
    ok "a list missing a called function: the kernel refuses Cert.runs_closed"
else bad "a list missing a called function: the kernel refuses Cert.runs_closed"; head -5 "$KW/k.log"; fi
# (i) a `def fn<k>` with a huge index, its hash updated: the capabilities
# are not made from it (an index is the next declaration's, so the work grows
# with the declarations, not with the index: verify ends at once), and Lean
# is not run. (AGORA-1127: Drops.lean's maps read the counts off the same
# definitions, in the same order, and refuse it first: no maps, so the
# capabilities are not run; a bundle with no Drops.lean is refused by the
# capabilities' own order check.)
kfresh; sed -i 's/^def fn0 : Fn :=/def fn1000000000 : Fn :=/' "$NC/k/Program.lean"; krehash program_lean "$NC/k/Program.lean"
out="$(timeout 60 "$C" verify "$NC/k" --formal "$ROOT/formal" 2>&1)"; rc=$?
if [ "$rc" != 0 ] && [ "$rc" != 124 ] && printf '%s\n' "$out" | grep -q "FAIL  Lean checks Program.lean and Claims.lean: not run" \
    && printf '%s\n' "$out" | grep -q "FAIL  the capabilities can be made again from the bundle: .*\(out of order\|not run: the bundle failed the checks above\)"; then
    ok "a def fn<k> with a huge index: refused at once, the capabilities not made"
else bad "a def fn<k> with a huge index: refused at once, the capabilities not made (rc $rc)"; printf '%s\n' "$out" | grep -v "^  ok" | head -5; fi
# (i1) the capabilities' own order check: the last definition of a
# program that makes a closure and never calls it (its closure type's
# interface, no function of the program's, so no Drops.lean graph, and no
# call through the closure reads it: a called one's is read by the call's
# embedding, AGORA-1248) renumbered past the next index, its hash updated.
# Drops.lean's maps read the definitions before it and agree; the
# capabilities refuse the order.
rm -rf "$NC/k"; cp -r "$NC/uncalled.cert" "$NC/k"
python3 - "$NC/k/Program.lean" <<'EOF3'
import re, sys
p = sys.argv[1]; s = open(p).read()
ks = [int(m) for m in re.findall(r"^def fn(\d+) : Fn :=$", s, re.M)]
last = max(ks); assert ks == list(range(last + 1)) and last >= 2
s = s.replace("def fn%d : Fn :=" % last, "def fn%d : Fn :=" % (last + 5), 1)
open(p, "w").write(s)
EOF3
krehash program_lean "$NC/k/Program.lean"
out="$(timeout 60 "$C" verify "$NC/k" --formal "$ROOT/formal" 2>&1)"; rc=$?
if [ "$rc" != 0 ] && [ "$rc" != 124 ] \
    && printf '%s\n' "$out" | grep -q "ok    Drops.lean is what the Phase D extractor makes of Program.ll, byte for byte" \
    && printf '%s\n' "$out" | grep -q "FAIL  the capabilities can be made again from the bundle: .*out of order" \
    && printf '%s\n' "$out" | grep -q "FAIL  Lean checks Program.lean and Claims.lean: not run"; then
    ok "a def fn<k> out of order past every graph: Drops.lean agrees, the capabilities refuse the order"
else bad "a def fn<k> out of order past every graph: Drops.lean agrees, the capabilities refuse the order (rc $rc)"; printf '%s\n' "$out" | grep -v "^  ok" | head -5; fi
# (i2) a definition no run reaches that names a function the term does not
# declare: refused too (every definition's names are checked, not only
# those the closure walks).
kfresh
python3 - "$NC/k/Program.lean" <<'EOF3'
import re, sys
p = sys.argv[1]; t = open(p, encoding="utf-8", newline="").read()
k = len(re.findall(r"^def fn\d+ : Fn :=", t, re.M))
t = t.replace("def P : Prog", "def fn%d : Fn :=\n  .letcall 0 999 [] .skip\n\ndef P : Prog" % k, 1)
# (newline="": the file's own LF ends, which Windows' text mode would make CRLF)
open(p, "w", encoding="utf-8", newline="").write(t)
EOF3
krehash program_lean "$NC/k/Program.lean"
kexpect "an unreached definition naming an undeclared function: refused" "the capabilities can be made again from the bundle: .*names one it does not declare"
# (j) a runtime function the table does not class (ffi.unknown): the
# sentence says no "never", only that its effects outside its memory are not
# bounded. (A standard library root whose caps.tsv has no nurl_println row.)
SL="$NC/sl"; mkdir -p "$SL/stdlib"
for e in "$ROOT"/stdlib/*; do [ "$(basename "$e")" = caps.tsv ] || ln -s "$e" "$SL/stdlib/"; done
grep -v $'^nurl_println\t' "$ROOT/stdlib/caps.tsv" > "$SL/stdlib/caps.tsv"
# (from a root with no stdlib/ of its own: the checkout's is not this library)
( cd "$NC" && "$C" certify prints.nu "${CA[@]}" --stdlib "$SL" --out "$NC/unk.cert" ) > "$NC/unk.out" 2>&1 || true
if python3 - "$NC/unk.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
nc = [c for c in m["claims"] if c["id"] == "N.cap"][0]
en, fi = nc["sentence"]["en"], nc["sentence"]["fi"]
ok = (nc["status"] == "proved" and "ffi.unknown" in {w["class"] for w in m["capabilities"]["classes"]}
      and "never" not in en and en.endswith("Its effects outside its own memory are not bounded.")
      and "ei koskaan" not in fi and fi.endswith("Sen vaikutuksia oman muistinsa ulkopuolella ei ole rajattu."))
sys.exit(0 if ok else 1)
EOF3
then ok "a runtime function the table does not class: no \"never\", its effects are not bounded"
else bad "a runtime function the table does not class: no \"never\", its effects are not bounded"; grep -i "n.cap\|error" "$NC/unk.out" | head -5; fi
"$C" verify "$NC/unk.cert" --root "$NC" --stdlib "$SL" --formal "$ROOT/formal" > "$NC/unk.vout" 2>&1 \
    && ok "the ffi.unknown bundle verifies" || { bad "the ffi.unknown bundle verifies"; grep -v '^  ok' "$NC/unk.vout" | head -5; }
# (k) an optional part's import that cannot be loaded (a formal tree whose
# C.Caps lake cannot build: its source does not compile — a missing .olean
# alone is built again, AGORA-1069): the claims are checked again alone and
# stand; N.cap is open and says why. (The copy's files are links to the
# real tree's: every file of C.Caps's build is removed from it, and its
# source replaced, so lake writes only files of the copy's own.)
F2="$NC/f2"; cp -rs "$ROOT/formal" "$F2"
find "$F2/.lake/build" -path "*/C/Caps.*" -exec rm -f {} +
rm -f "$F2/C/Caps.lean"; printf 'module\ntheorem capsDoesNotBuild : (1 : Nat) = 2 := by decide\n' > "$F2/C/Caps.lean"
"$C" certify "$NC/prints.nu" --nurlc "$NURLC" --formal "$F2" --out "$NC/noimp.cert" > "$NC/noimp.out" 2>&1 || true
if python3 - "$NC/noimp.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {c["id"]: c["status"] for c in m["claims"]}
nc = [c for c in m["claims"] if c["id"] == "N.cap"][0]
sys.exit(0 if st["M.safe"] == "proved" and st["N.cap"] == "open" and "caps_lean" not in m["hashes"] else 1)
EOF3
then ok "C.Caps not loadable: the M claims stand, N.cap is open"
else bad "C.Caps not loadable: the M claims stand, N.cap is open"; tail -8 "$NC/noimp.out"; fi
rm -rf "$F2"
# (l) wasm import-section cross-check against N.cap (AGORA-1038):
# `verify --binary prog.wasm` parses the wasm import section (section 2) and
# checks every function import against the classes N.cap names, trusting
# neither nurlc nor the runtime source.
python3 - "$NC" <<'EOF3'
import os, sys

def uleb(n):
    out = bytearray()
    while True:
        b = n & 0x7f
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)

def sec(sid, payload):
    return bytes([sid]) + uleb(len(payload)) + payload

def mk_wasm(imports):
    # Minimal valid wasm v1 module: type 0 = () -> (), import section with
    # function imports of type 0 (and optional memory import).
    tsec = sec(1, uleb(1) + b"\x60\x00\x00")
    if imports:
        body = bytearray(uleb(len(imports)))
        for mod, name, kind in imports:
            mb, nb = mod.encode(), name.encode()
            body += uleb(len(mb)) + mb + uleb(len(nb)) + nb
            if kind == 0:
                body += b"\x00" + uleb(0)
            elif kind == 2:
                body += b"\x02\x00" + uleb(1)
        isec = sec(2, bytes(body))
    else:
        isec = b""
    return b"\x00asm\x01\x00\x00\x00" + tsec + isec

d = sys.argv[1]
open(os.path.join(d, "pure.wasm"), "wb").write(mk_wasm([("env", "memory", 2)]))
open(os.path.join(d, "pure_seeded.wasm"), "wb").write(mk_wasm([("wasi_snapshot_preview1", "path_open", 0)]))
open(os.path.join(d, "pure_unknown.wasm"), "wb").write(mk_wasm([("host", "secret", 0)]))
open(os.path.join(d, "prints_ok.wasm"), "wb").write(mk_wasm([("wasi_snapshot_preview1", "fd_write", 0)]))
open(os.path.join(d, "prints_net.wasm"), "wb").write(mk_wasm([("wasi_snapshot_preview1", "fd_write", 0), ("nurl_net", "tcp_connect", 0)]))
open(os.path.join(d, "bad.wasm"), "wb").write(b"\x00asm\x01\x00\x00\x00\x02\x7f")
# Valid wasm v2 module with datacount (section 12) before code (section 10).
open(os.path.join(d, "datacount.wasm"), "wb").write(
    b"\x00asm\x01\x00\x00\x00" + sec(1, uleb(1) + b"\x60\x00\x00")
    + sec(3, uleb(1) + uleb(0)) + sec(12, uleb(0)) + sec(10, uleb(1) + uleb(2) + b"\x00\x0b")
)
# Invalid UTF-8 (0xff) in global import name.
open(os.path.join(d, "bad_utf8.wasm"), "wb").write(
    b"\x00asm\x01\x00\x00\x00" + sec(2, uleb(1) + b"\x01\xff\x01a\x03\x7f\x00")
)
EOF3
# Pure program + pure.wasm (only memory import): verifies with wasm check ok.
"$C" certify "$ROOT/tools/ncore/certify/vec_push_len.nu" "${CA[@]}" --binary "$NC/pure.wasm" --out "$NC/wpure.cert" > "$NC/wpure.cout" 2>&1
if "$C" verify "$NC/wpure.cert" --formal "$ROOT/formal" --binary "$NC/pure.wasm" > "$NC/wpure.vout" 2>&1 \
    && grep -q "ok    wasm imports match N.cap" "$NC/wpure.vout"; then
    ok "wasm import check: pure bundle + import-free wasm verifies"
else bad "wasm import check: pure bundle + import-free wasm verifies"; cat "$NC/wpure.vout" | head -15; fi
# Pure program + seeded path_open import (even with matching binary hash!): caught.
"$C" certify "$ROOT/tools/ncore/certify/vec_push_len.nu" "${CA[@]}" --binary "$NC/pure_seeded.wasm" --out "$NC/wseed.cert" > "$NC/wseed.cout" 2>&1
if ! "$C" verify "$NC/wseed.cert" --formal "$ROOT/formal" --binary "$NC/pure_seeded.wasm" > "$NC/wseed.vout" 2>&1 \
    && grep -q "FAIL  wasm imports match N.cap: unlisted import(s): wasi_snapshot_preview1.path_open" "$NC/wseed.vout"; then
    ok "wasm import check: catches a seeded extra WASI import (path_open)"
else bad "wasm import check: catches a seeded extra WASI import (path_open)"; cat "$NC/wseed.vout" | head -15; fi
# Pure program + unknown host import: fails closed.
"$C" certify "$ROOT/tools/ncore/certify/vec_push_len.nu" "${CA[@]}" --binary "$NC/pure_unknown.wasm" --out "$NC/wunk.cert" > "$NC/wunk.cout" 2>&1
if ! "$C" verify "$NC/wunk.cert" --formal "$ROOT/formal" --binary "$NC/pure_unknown.wasm" > "$NC/wunk.vout" 2>&1 \
    && grep -q "FAIL  wasm imports match N.cap: unlisted import(s): host.secret (ffi.unknown)" "$NC/wunk.vout"; then
    ok "wasm import check: unknown host import fails closed"
else bad "wasm import check: unknown host import fails closed"; cat "$NC/wunk.vout" | head -15; fi
# Printing program (stdio.out) + fd_write wasm verifies; + seeded nurl_net.tcp_connect fails.
"$C" certify "$NC/prints.nu" "${CA[@]}" --binary "$NC/prints_ok.wasm" --out "$NC/wprt.cert" > "$NC/wprt.cout" 2>&1
if "$C" verify "$NC/wprt.cert" --formal "$ROOT/formal" --binary "$NC/prints_ok.wasm" > "$NC/wprt.vout" 2>&1 \
    && grep -q "ok    wasm imports match N.cap" "$NC/wprt.vout"; then
    ok "wasm import check: stdio.out bundle + WASI fd_write wasm verifies"
else bad "wasm import check: stdio.out bundle + WASI fd_write wasm verifies"; cat "$NC/wprt.vout" | head -15; fi
"$C" certify "$NC/prints.nu" "${CA[@]}" --binary "$NC/prints_net.wasm" --out "$NC/wprtn.cert" > "$NC/wprtn.cout" 2>&1
if ! "$C" verify "$NC/wprtn.cert" --formal "$ROOT/formal" --binary "$NC/prints_net.wasm" > "$NC/wprtn.vout" 2>&1 \
    && grep -q "FAIL  wasm imports match N.cap: unlisted import(s): nurl_net.tcp_connect (net.connect)" "$NC/wprtn.vout"; then
    ok "wasm import check: stdio.out bundle catches seeded nurl_net.tcp_connect"
else bad "wasm import check: stdio.out bundle catches seeded nurl_net.tcp_connect"; cat "$NC/wprtn.vout" | head -15; fi
# Malformed wasm binary: fails closed.
"$C" certify "$ROOT/tools/ncore/certify/vec_push_len.nu" "${CA[@]}" --binary "$NC/bad.wasm" --out "$NC/wbad.cert" > "$NC/wbad.cout" 2>&1
if ! "$C" verify "$NC/wbad.cert" --formal "$ROOT/formal" --binary "$NC/bad.wasm" > "$NC/wbad.vout" 2>&1 \
    && grep -q "FAIL  wasm imports match N.cap:" "$NC/wbad.vout"; then
    ok "wasm import check: malformed wasm fails closed"
else bad "wasm import check: malformed wasm fails closed"; cat "$NC/wbad.vout" | head -15; fi
# Wasm v2 datacount (12) before code (10): verifies; invalid UTF-8 import name: fails closed.
"$C" certify "$ROOT/tools/ncore/certify/vec_push_len.nu" "${CA[@]}" --binary "$NC/datacount.wasm" --out "$NC/wdc.cert" > "$NC/wdc.cout" 2>&1
if "$C" verify "$NC/wdc.cert" --formal "$ROOT/formal" --binary "$NC/datacount.wasm" > "$NC/wdc.vout" 2>&1 \
    && grep -q "ok    wasm imports match N.cap" "$NC/wdc.vout"; then
    ok "wasm import check: datacount (12) before code (10) verifies"
else bad "wasm import check: datacount (12) before code (10) verifies"; cat "$NC/wdc.vout" | head -15; fi
"$C" certify "$ROOT/tools/ncore/certify/vec_push_len.nu" "${CA[@]}" --binary "$NC/bad_utf8.wasm" --out "$NC/wutf.cert" > "$NC/wutf.cout" 2>&1
if ! "$C" verify "$NC/wutf.cert" --formal "$ROOT/formal" --binary "$NC/bad_utf8.wasm" > "$NC/wutf.vout" 2>&1 \
    && grep -q "FAIL  wasm imports match N.cap: invalid UTF-8" "$NC/wutf.vout"; then
    ok "wasm import check: invalid UTF-8 import name fails closed"
else bad "wasm import check: invalid UTF-8 import name fails closed"; cat "$NC/wutf.vout" | head -15; fi
fi

if part A; then   # (to the next `if part`)
echo "== 3f. a package with dependencies, certified from its root; no machine's paths (AGORA-1032)"
# A package's root holds deps/<name>/, as an installed package's does, and no
# stdlib/: certify compiles from the root, where the build compiles, so the
# dependency resolves there and the library from $NURL_STDLIB. Every file is
# named relative to the root (the library stdlib/…): a bundle holds no path
# of the machine it was made on.
PK="$TMP/pkg"; mkdir -p "$PK/src" "$PK/deps/greet/src"
cat > "$PK/deps/greet/src/greet.nu" <<'EOF3'
$ `stdlib/core/string.nu`
@ greet_len s who → i { ^ + ( nurl_str_len who ) 1 }
EOF3
cat > "$PK/src/main.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `deps/greet/src/greet.nu`
@ main → i { ^ - ( greet_len `abc` ) 4 }
EOF3
( cd "$PK" && "$C" certify src/main.nu "${CA[@]}" --out "$PK/main.cert" ) > "$PK/out" 2>&1; prc=$?
if [ "$prc" = 0 ] && [ -f "$PK/main.cert/manifest.json" ]; then ok "a package with a deps/ import certifies from its root"
else bad "a package with a deps/ import certifies from its root (rc $prc)"; tail -5 "$PK/out"; fi
# The dependency's function is the program's own (its file is deps/…), no
# function of the library is (each is named stdlib/… and left out), and
# every name in the bundle is relative to the root.
if python3 - "$PK/main.cert/manifest.json" "$PK/main.cert/Program.core" <<'EOF3'
import json, re, sys
NAME = re.compile(r"^(?!.*(?:^|/)\.\.?(?:/|$))[^/\\:]+(?:/[^/\\:]+)*$")
m = json.load(open(sys.argv[1], encoding="utf-8"))
rows = {r["name"]: r["file"] for r in m["coverage"]["functions"]}
files = {l.split("\t")[5] for l in open(sys.argv[2], encoding="utf-8") if l.startswith("fn\t")}
srcs = [s["path"] for s in m["hashes"]["sources"]]
names = [m["program"]["source"]] + srcs + list(rows.values()) + list(files)
ok = (m["program"]["source"] == "src/main.nu" and "root" not in m["program"]
      and rows.get("greet_len") == "deps/greet/src/greet.nu" and rows.get("main") == "src/main.nu"
      and not any(f.startswith("stdlib/") for f in rows.values())
      and "stdlib/core/string.nu" in files and "stdlib/core/string.nu" in srcs
      and all(NAME.match(n) for n in names)
      and all(isinstance(r["lines"], int) and r["lines"] >= 1 for r in m["coverage"]["functions"]))
sys.exit(0 if ok else 1)
EOF3
then ok "names relative to the root: src/main.nu, deps/greet/…, stdlib/…; the library's functions left out; each function's lines"
else bad "names relative to the root: src/main.nu, deps/greet/…, stdlib/…; the library's functions left out; each function's lines"; fi
# No file of the bundle holds the checkout's path, in any spelling.
leak=0
spells=("$ROOT")
[ "$WIN" = 1 ] && spells+=("$(cygpath -m "$ROOT")" "$(cygpath -w "$ROOT")")
for spell in "${spells[@]}"; do
    grep -rqiF -- "$spell" "$PK/main.cert" && leak=1
done
[ "$leak" = 0 ] && ok "no file of the bundle holds a path of the machine" || { bad "no file of the bundle holds a path of the machine"; grep -rliF -- "$ROOT" "$PK/main.cert"; }
# The same package elsewhere (another directory, deeper) gives the same bytes.
PK2="$TMP/elsewhere/a/b/pkg"; mkdir -p "$PK2"; cp -r "$PK/src" "$PK/deps" "$PK2/"
( cd "$PK2" && "$C" certify src/main.nu "${CA[@]}" --out "$PK2/main.cert" ) > "$PK2.out" 2>&1
same=1
for f in manifest.json Program.core Program.lean Elab.lean; do
    [ -e "$PK/main.cert/$f" ] || continue
    cmp -s "$PK/main.cert/$f" "$PK2/main.cert/$f" || { same=0; echo "    differs: $f"; }
done
[ "$same" = 1 ] && ok "the same package in another directory: the same manifest, core IR and term, byte for byte" \
    || bad "the same package in another directory: the same manifest, core IR and term, byte for byte"
"$C" verify "$PK/main.cert" --root "$PK" --formal "$ROOT/formal" > "$PK/vout" 2>&1 \
    && ok "the package's bundle verifies (--root)" || { bad "the package's bundle verifies (--root)"; grep -v '^  ok' "$PK/vout" | head -5; }
( cd "$PK2" && "$C" verify "$PK/main.cert" --formal "$ROOT/formal" ) > "$PK/vout2" 2>&1 \
    && ok "the bundle verifies against the other copy of the package, from its root" \
    || { bad "the bundle verifies against the other copy of the package, from its root"; grep -v '^  ok' "$PK/vout2" | head -5; }
( cd "$TMP" && "$C" verify "$PK/main.cert" --rebuild --root "$PK" --nurlc "$NURLC" --formal "$ROOT/formal" ) > "$PK/rout" 2>&1 \
    && ok "the package's bundle verifies with --rebuild --root, run from another directory" \
    || { bad "the package's bundle verifies with --rebuild --root, run from another directory"; grep -v '^  ok' "$PK/rout" | head -5; }
# `--root ..` from a directory inside the root names that root (resolved by
# the file system, not as text).
mkdir -p "$PK/sub"
( cd "$PK/sub" && "$C" certify "$PK/src/main.nu" --root .. "${CA[@]}" --out "$TMP/dotdot.cert" ) > "$TMP/dotdot.out" 2>&1
cmp -s "$PK/main.cert/manifest.json" "$TMP/dotdot.cert/manifest.json" \
    && ok "--root .. from inside the root: the same bundle" || { bad "--root .. from inside the root: the same bundle"; tail -3 "$TMP/dotdot.out"; }
# `--root .` and `./src/main.nu` name the same program in the same root.
( cd "$PK" && "$C" certify ./src/main.nu --root . "${CA[@]}" --out "$TMP/dots.cert" ) > "$TMP/dots.out" 2>&1
cmp -s "$PK/main.cert/manifest.json" "$TMP/dots.cert/manifest.json" \
    && ok "--root . and ./src/main.nu: the same bundle" || { bad "--root . and ./src/main.nu: the same bundle"; tail -3 "$TMP/dots.out"; }
# Fail closed: a program outside its root, and an import that climbs out of
# it, certify nothing; a bundle whose manifest names a machine's path does
# not verify.
echo '@ main → i { ^ 0 }' > "$TMP/outside.nu"
if out=$(cd "$PK" && "$C" certify "$TMP/outside.nu" "${CA[@]}" --out "$TMP/outside.cert" 2>&1); then bad "a program outside its root certifies nothing"
else case "$out" in *"does not lie under its root"*) ok "a program outside its root certifies nothing" ;; *) bad "a program outside its root certifies nothing ($out)" ;; esac; fi
PK3="$TMP/pkg3"; mkdir -p "$PK3/src"
echo '@ shared → i { ^ 0 }' > "$TMP/shared.nu"
printf '$ `../../shared.nu`\n@ main → i { ^ ( shared ) }\n' > "$PK3/src/main.nu"
if out=$(cd "$PK3" && "$C" certify src/main.nu "${CA[@]}" --out "$PK3/main.cert" 2>&1); then bad "an import that climbs out of the root certifies nothing"
else case "$out" in *"outside the program's root: ../shared.nu"*) ok "an import that climbs out of the root certifies nothing" ;; *) bad "an import that climbs out of the root certifies nothing ($out)" ;; esac; fi
# A root that holds a stdlib/ of its own (here one file of it). nurlc no
# longer reads or trusts it as the library's (AGORA-1050); certify still
# refuses such a root, as defence in depth.
PK4="$TMP/pkg4"; mkdir -p "$PK4/src" "$PK4/stdlib/core"
cp "$ROOT/stdlib/core/string.nu" "$PK4/stdlib/core/string.nu"
printf '$ `stdlib/core/string.nu`\n@ main → i { ^ ( nurl_str_len `ab` ) }\n' > "$PK4/src/main.nu"
if out=$(cd "$PK4" && "$C" certify src/main.nu "${CA[@]}" --out "$PK4/main.cert" 2>&1); then bad "a root with a stdlib/ of its own certifies nothing"
else case "$out" in *"holds a stdlib/ of its own"*) ok "a root with a stdlib/ of its own certifies nothing" ;; *) bad "a root with a stdlib/ of its own certifies nothing ($out)" ;; esac; fi
# --rebuild from such a root fails without running nurlc (a stub that
# records each run stands in for it; a script runs as nurlc off Windows).
if [ "$WIN" = 1 ]; then echo "  SKIP  --rebuild from a root with its own stdlib/ runs no nurlc: the stub is a shell script"
else
# (the package's own sources, so verify gets as far as --rebuild, and a
# stdlib/ beside them)
PK7="$TMP/pkg7"; mkdir -p "$PK7"; cp -r "$PK/src" "$PK/deps" "$PK7/"; cp -r "$PK4/stdlib" "$PK7/"
printf '#!/bin/sh\necho run >> "%s"\nexit 1\n' "$TMP/stub.runs" > "$TMP/stub-nurlc"; chmod +x "$TMP/stub-nurlc"
out=$("$C" verify "$PK/main.cert" --rebuild --root "$PK7" --nurlc "$TMP/stub-nurlc" --formal "$ROOT/formal" 2>&1); rc=$?
if [ "$rc" != 0 ] && [ ! -e "$TMP/stub.runs" ] && printf '%s\n' "$out" | grep -q "FAIL  --rebuild: nurlc runs from the program's root"; then
    ok "--rebuild from a root with its own stdlib/: refused, and nurlc is not run"
else bad "--rebuild from a root with its own stdlib/: refused, and nurlc is not run (rc $rc, runs $(cat "$TMP/stub.runs" 2>/dev/null | wc -l))"; printf '%s\n' "$out" | grep -E 'FAIL|verif' | head -6; fi
fi
# A `stdlib/…` import resolves in the selected library only (AGORA-1050),
# never in a `stdlib/` the package keeps beside the importer, even under the
# name of a file the library has (core/pair.nu). The package's file is
# poison: read, it would stop the compile.
PK6="$TMP/pkg6"; mkdir -p "$PK6/src/stdlib/core"
echo 'POISON ( ( (' > "$PK6/src/stdlib/core/pair.nu"
printf '$ `stdlib/core/pair.nu`\n@ main → i { ^ 0 }\n' > "$PK6/src/main.nu"
( cd "$PK6" && "$C" certify src/main.nu "${CA[@]}" --out "$PK6/main.cert" ) > "$PK6.out" 2>&1; src6=$?
if [ "$src6" = 0 ] && python3 - "$PK6/main.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
srcs = [s["path"] for s in m["hashes"]["sources"]]
ok = (m["program"]["verdict"] == "accepted"
      and "stdlib/core/pair.nu" in srcs and "src/stdlib/core/pair.nu" not in srcs)
sys.exit(0 if ok else 1)
EOF3
then ok "a stdlib/ beside the importer is not reached: stdlib/core/pair.nu is the library's"
else bad "a stdlib/ beside the importer is not reached: stdlib/core/pair.nu is the library's (rc $src6)"; tail -3 "$PK6.out"; fi
# Two files under one name: `deps/link/../x.nu` is `deps/x.nu` as text, but
# the file system reads it through the symlink. nurlc stops. (On Windows a
# path's `..` is resolved as text before any link is followed: no such pair.)
if [ "$WIN" = 1 ]; then echo "  SKIP  two files under one name: Windows resolves .. as text"
else
PK5="$TMP/pkg5"; mkdir -p "$PK5/src" "$PK5/deps" "$PK5/other/inner"
echo '@ x_a → i { ^ 1 }' > "$PK5/deps/x.nu"; echo '@ x_b → i { ^ 2 }' > "$PK5/other/x.nu"
ln -s ../other/inner "$PK5/deps/link"
printf '$ `deps/x.nu`\n$ `deps/link/../x.nu`\n@ main → i { ^ + ( x_a ) ( x_b ) }\n' > "$PK5/src/main.nu"
out=$(cd "$PK5" && "$NURLC" --emit-core --list-sources=t src/main.nu 2>&1 >/dev/null); rc=$?
if [ "$rc" != 0 ] && printf '%s\n' "$out" | grep -q "two source files go by the name 'deps/x.nu'"; then ok "two files under one name: nurlc stops"
else bad "two files under one name: nurlc stops (rc $rc)"; printf '%s\n' "$out" | grep -v '^source:' | head -3; fi
# a binary whose file name is not a plain one is not recorded
cp "$PK/src/main.nu" "$TMP/bin:x"
if out=$(cd "$PK" && "$C" certify src/main.nu "${CA[@]}" --binary "$TMP/bin:x" --out "$TMP/binx.cert" 2>&1); then bad "a --binary whose file name has a colon: refused"
else case "$out" in *"not a plain file name"*) ok "a --binary whose file name has a colon: refused" ;; *) bad "a --binary whose file name has a colon: refused ($out)" ;; esac; fi
fi
cp -r "$PK/main.cert" "$TMP/empty.cert"
python3 - "$TMP/empty.cert/manifest.json" <<'EOF3'
import json, sys
p = sys.argv[1]; m = json.load(open(p, encoding="utf-8"))
m["program"]["source"] = ""
open(p, "w", encoding="utf-8", newline="").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
if out=$("$C" verify "$TMP/empty.cert" --root "$PK" --formal "$ROOT/formal" 2>&1); then bad "a manifest with an empty program.source: refused"
else printf '%s\n' "$out" | grep -q "FAIL  the bundle names no machine's paths" && ok "a manifest with an empty program.source: refused" \
    || { bad "a manifest with an empty program.source: refused"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
cp -r "$PK/main.cert" "$TMP/abs.cert"
python3 - "$TMP/abs.cert/manifest.json" "$PK" <<'EOF3'
import json, sys
p = sys.argv[1]; m = json.load(open(p, encoding="utf-8"))
m["program"]["source"] = sys.argv[2] + "/src/main.nu"
open(p, "w", encoding="utf-8", newline="").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
if out=$("$C" verify "$TMP/abs.cert" --root "$PK" --formal "$ROOT/formal" 2>&1); then bad "a manifest naming a machine's path: refused"
else printf '%s\n' "$out" | grep -q "FAIL  the bundle names no machine's paths" && ok "a manifest naming a machine's path: refused" \
    || { bad "a manifest naming a machine's path: refused"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
# ... nor in an error's words: a claim's reason that names the bundle's
# Lean file by the machine's path (as Lean's messages did, AGORA-1069), and
# one naming a drive.
for rp in "$PK/main.cert/.build/All.lean:1:0: error: unknown constant" "Lean did not check the claims: C:\\build\\All.lean:3:0: error: x"; do
    cp -r "$PK/main.cert" "$TMP/rsn.cert"
    python3 - "$TMP/rsn.cert/manifest.json" "$rp" <<'EOF3'
import json, sys
p = sys.argv[1]; m = json.load(open(p, encoding="utf-8"))
m["claims"][0]["reason"] = sys.argv[2]
open(p, "w", encoding="utf-8", newline="").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
    if out=$("$C" verify "$TMP/rsn.cert" --root "$PK" --formal "$ROOT/formal" 2>&1); then bad "a reason naming a machine's path: refused ($rp)"
    else printf '%s\n' "$out" | grep -q "FAIL  the bundle names no machine's paths" && ok "a reason naming a machine's path: refused (${rp:0:24}…)" \
        || { bad "a reason naming a machine's path: refused ($rp)"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
    rm -rf "$TMP/rsn.cert"
done
# The core IR of one program is the same bytes from the stdlib's root and
# from a directory with no stdlib/ (the library then found by $NURL_STDLIB).
CP="$ROOT/tools/ncore/certify/cursor_over_a_vec.nu"
"$NURLC" --emit-core "$CP" > "$PK/a.core" 2> /dev/null
( cd "$TMP" && "$NURLC" --emit-core "$CP" ) > "$PK/b.core" 2> /dev/null
if [ -s "$PK/a.core" ] && cmp -s "$PK/a.core" "$PK/b.core" && grep -q $'^fn\t.*\tstdlib/core/vec.nu\t' "$PK/a.core"; then
    ok "the core IR names the library's files stdlib/… from any working directory"
else bad "the core IR names the library's files stdlib/… from any working directory"; diff "$PK/a.core" "$PK/b.core" | head -4; fi

echo "== 3g. library-boundary summaries (AGORA-1014)"
# (a) proved summaries (vec_push_len): the ledger has lib-summary:vec_new__, vec_push__ and
#     vec_len__ with [proved], each with the theorem that holds its refinement (a B.Refines
#     over A2's step, AGORA-1072), and none is a premise of M.safe.
if python3 - "$TMP/progs/vec_push_len/vec_push_len.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
proved = {"lib-summary:vec_new__": "B.vec_new_refines", "lib-summary:vec_push__": "B.vec_push_refines",
          "lib-summary:vec_len__": "B.vec_len_refines"}
msafe = [c for c in m["claims"] if c["id"] == "M.safe"][0]
ok = (set(lrows.keys()) == set(proved)
      and all("[proved]" in lrows[k]["what"] and t in lrows[k]["vouches"] and t in lrows[k]["why"]
              for k, t in proved.items())
      and not (set(proved) & set(msafe["premises"])))
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: the proved Vec summaries in the ledger with their theorems, none in M.safe's premises"
else bad "lib-summary: the proved Vec summaries in the ledger with their theorems, none in M.safe's premises"; fi
# (a1) proved summaries of three kinds (chan_string_sent_and_received): string_from and the
#     channel operations hold their refinements against A2's steps, so each is [proved]
#     with its theorem and no premise of M.safe or M.leak.
if python3 - "$TMP/progs/chan_string_sent_and_received/chan_string_sent_and_received.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
proved = {"lib-summary:string_from": "B.string_from_refines", "lib-summary:chan_new__": "B.chan_new_refines",
          "lib-summary:chan_send__": "B.chan_send_refines", "lib-summary:chan_recv__": "B.chan_recv_refines"}
ok = (set(proved) <= set(lrows)
      and all("[proved]" in lrows[k]["what"] and t in lrows[k]["vouches"] for k, t in proved.items()))
for cid in ("M.safe", "M.leak"):
    cl = [c for c in m["claims"] if c["id"] == cid]
    ok = ok and len(cl) == 1 and not (set(proved) & set(cl[0]["premises"]))
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: the proved String and channel summaries in the ledger with their theorems, no premise"
else bad "lib-summary: the proved String and channel summaries in the ledger with their theorems, no premise"; fi
# (a1m) a `model` row (none is in the table today, so against a tree whose table marks
#     string_from `model`): certify writes it [model] and names it in the premises of M.safe
#     and M.leak; and the bundle made against the real tree, where the row is proved and no
#     premise, does not verify against that tree (a certificate cannot leave out a premise
#     the tree asks for).
F_MD="$TMP/formal_model"; cp -rs "$ROOT/formal" "$F_MD"; rm -f "$F_MD/B/Summaries.lean"
sed -e 's|"B.string_from_refines", .proved,|"B.string_from_refines", .model,|' \
    -e 's|, .proved (.of string_from_refines)⟩|, .model⟩|' "$ROOT/formal/B/Summaries.lean" > "$F_MD/B/Summaries.lean"
MD="$TMP/model_row"; rm -rf "$MD"; mkdir -p "$MD"; cp "$ROOT/tools/ncore/certify/chan_string_sent_and_received.nu" "$MD/p.nu"
"$C" certify "$MD/p.nu" --nurlc "$NURLC" --formal "$F_MD" --out "$MD/p.cert" > "$MD/out" 2>&1
if grep -q '"B.string_from_refines", .model,' "$F_MD/B/Summaries.lean" && python3 - "$MD/p.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
k = "lib-summary:string_from"
ok = k in lrows and "[model]" in lrows[k]["what"] and "not yet stated" in lrows[k]["why"]
for cid in ("M.safe", "M.leak"):
    cl = [c for c in m["claims"] if c["id"] == cid]
    ok = ok and len(cl) == 1 and k in cl[0]["premises"]
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: a model row is [model] in the ledger and a premise of M.safe and M.leak"
else bad "lib-summary: a model row is [model] in the ledger and a premise of M.safe and M.leak"; tail -3 "$MD/out"; fi
if out=$("$C" verify "$TMP/progs/chan_string_sent_and_received/chan_string_sent_and_received.cert" --formal "$F_MD" 2>&1); then
    bad "lib-summary: a bundle without the premise a model row asks for is refused"
else printf '%s\n' "$out" | grep -q "FAIL  the claims are the template's: ids, theorems, sentences, premises" \
    && ok "lib-summary: a bundle without the premise a model row asks for is refused" \
    || { bad "lib-summary: a bundle without the premise a model row asks for is refused"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
rm -rf "$F_MD"
# (a1b) a threaded program (thread_sends_on_a_channel_main_receives): its channel summaries
#     are [proved] and no premise of M.race; what it assumes of the runtime (thread_spawn_owned,
#     thread_join) is a premise of M.safe, M.leak and M.race alike.
if python3 - "$TMP/progs/thread_sends_on_a_channel_main_receives/thread_sends_on_a_channel_main_receives.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
chan = {k for k in lrows if k.startswith(("lib-summary:chan_", "lib-summary:Channel_"))}
assumed = {"lib-summary:thread_spawn_owned", "lib-summary:thread_join"}
ok = ({"lib-summary:chan_send__", "lib-summary:chan_new__", "lib-summary:Channel_share__"} <= chan
      and all("[proved]" in lrows[k]["what"] for k in chan)
      and assumed <= set(lrows) and all("[assumed]" in lrows[k]["what"] for k in assumed))
for cid in ("M.safe", "M.leak", "M.race"):
    cl = [c for c in m["claims"] if c["id"] == cid]
    ok = (ok and len(cl) == 1 and assumed <= set(cl[0]["premises"])
          and not (chan & set(cl[0]["premises"])))
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: a threaded program's proved channel summaries are no premise; its assumed runtime calls are, of M.race too"
else bad "lib-summary: a threaded program's proved channel summaries are no premise; its assumed runtime calls are, of M.race too"; fi
# (a2) a proved summary (vec_cleared_then_pushed calls vec_clear, whose theorem is a
#     refinement over A2's step): [proved] in the ledger with its theorem, and not in M.safe's premises.
if python3 - "$TMP/progs/vec_cleared_then_pushed/vec_cleared_then_pushed.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
msafe = [c for c in m["claims"] if c["id"] == "M.safe"][0]
r = lrows.get("lib-summary:vec_clear__")
ok = (r is not None and "[proved]" in r["what"] and "B.vec_clear_refines" in r["vouches"]
      and "lib-summary:vec_clear__" not in msafe["premises"])
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: the proved vec_clear summary in the ledger with its theorem, not in M.safe's premises"
else bad "lib-summary: the proved vec_clear summary in the ledger with its theorem, not in M.safe's premises"; fi
# (b) a runtime text primitive proved over libc's strlen (AGORA-1164; pkg/main.cert calls
#     nurl_str_len): ledger has lib-summary:nurl_str_len [proved] with its theorem, and it is
#     no premise of M.safe (an assumed runtime call is one: (a1b)).
if python3 - "$PK/main.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
msafe = [c for c in m["claims"] if c["id"] == "M.safe"][0]
r = lrows.get("lib-summary:nurl_str_len")
ok = (r is not None and "[proved]" in r["what"] and "B.nurl_str_len_refines" in r["vouches"]
      and "lib-summary:nurl_str_len" not in msafe["premises"])
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: the proved nurl_str_len summary in the ledger with its theorem, not in M.safe's premises"
else bad "lib-summary: the proved nurl_str_len summary in the ledger with its theorem, not in M.safe's premises"; fi
# (b2) a runtime printer proved (AGORA-1169; clo_returned_with_a_number_capture calls
#     nurl_println_int and nothing else of the runtime): [proved] with its theorem, and M.safe,
#     M.leak and M.race have no lib-summary premise left.
if python3 - "$TMP/progs/clo_returned_with_a_number_capture/clo_returned_with_a_number_capture.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
lrows = {r["id"]: r for r in m["ledger"] if r["id"].startswith("lib-summary:")}
r = lrows.get("lib-summary:nurl_println_int")
ok = r is not None and "[proved]" in r["what"] and "B.nurl_println_int_refines" in r["vouches"]
for c in m["claims"]:
    if c["id"] in ("M.safe", "M.leak", "M.race"):
        ok = ok and not any(p.startswith("lib-summary:") for p in c["premises"])
sys.exit(0 if ok else 1)
EOF3
then ok "lib-summary: the proved nurl_println_int summary in the ledger with its theorem, no lib-summary premise left"
else bad "lib-summary: the proved nurl_println_int summary in the ledger with its theorem, no lib-summary premise left"; fi
# (c) tampering: dropping a lib-summary:* row from the ledger is refused by verify.
rm -rf "$TMP/ls_tamper.cert"; cp -r "$PK/main.cert" "$TMP/ls_tamper.cert"
python3 - "$TMP/ls_tamper.cert/manifest.json" <<'EOF3'
import json, sys
p = sys.argv[1]
m = json.load(open(p, encoding="utf-8"))
m["ledger"] = [r for r in m["ledger"] if not r["id"].startswith("lib-summary:")]
open(p, "w", encoding="utf-8", newline="").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF3
if out=$("$C" verify "$TMP/ls_tamper.cert" --root "$PK" --formal "$ROOT/formal" 2>&1); then
    bad "lib-summary tamper: dropped lib-summary row refused"
else printf '%s\n' "$out" | grep -q "FAIL  the trust ledger is the one certify writes" \
    && ok "lib-summary tamper: dropped lib-summary row refused" \
    || { bad "lib-summary tamper: dropped lib-summary row refused"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
# (d) missing row in formal/B/Summaries.lean fails verify closed.
F_M3="$TMP/formal_m3"; cp -rs "$ROOT/formal" "$F_M3"; rm -f "$F_M3/B/Summaries.lean"
grep -v '"nurl_str_len"' "$ROOT/formal/B/Summaries.lean" > "$F_M3/B/Summaries.lean"
if out=$("$C" verify "$PK/main.cert" --root "$PK" --formal "$F_M3" 2>&1); then
    bad "lib-summary: missing row in formal/B/Summaries.lean fails closed"
else printf '%s\n' "$out" | grep -q "FAIL  library summaries match formal/B/Summaries.lean: library summary missing from formal/B/Summaries.lean: nurl_str_len" \
    && ok "lib-summary: missing row in formal/B/Summaries.lean fails closed" \
    || { bad "lib-summary: missing row in formal/B/Summaries.lean fails closed"; printf '%s\n' "$out" | grep FAIL | head -3; }; fi
rm -rf "$F_M3"

echo "== 3h. Phase D (Drops.lean, binary status, tamper, and B.bind, AGORA-1017)"
# (a) Every accepted certify program has Program.ll and valid Phase D statuses;
#     every one with at least one proved-path-model own function has Drops.lean
#     and llvm-path-extractor; total own proved-path-model >= 53, unsupported <= 12
#     (matching Python's 46 validated + 12 unsupported + 1 timeout with 0 timeouts);
#     joins_each_freeing_a_different_vec (2^22 paths) is proved-path-model.
if python3 - "$TMP/progs" "$n_accepted" <<'EOF3'
import glob, json, os, sys
root = sys.argv[1]
want_acc = int(sys.argv[2])
acc = 0
with_drops = 0
own_proved = 0
own_unsup = 0
for mp in sorted(glob.glob(os.path.join(root, "*", "*.cert", "manifest.json"))):
    bdir = os.path.dirname(mp)
    m = json.load(open(mp, encoding="utf-8"))
    if m["program"]["verdict"] != "accepted":
        continue
    acc += 1
    assert os.path.exists(os.path.join(bdir, "Program.ll")), f"missing Program.ll in {bdir}"
    fns = m["coverage"]["functions"]
    n_ok = sum(1 for f in fns if f["binary"] == "proved-path-model")
    n_un = sum(1 for f in fns if f["binary"] == "unsupported")
    own_proved += n_ok
    own_unsup += n_un
    for f in fns:
        assert f["binary"] in ("proved-path-model", "validated", "unsupported")
        assert isinstance(f["binary_reason"], str)
    lids = {r["id"] for r in m["ledger"]}
    if n_ok > 0:
        with_drops += 1
        assert os.path.exists(os.path.join(bdir, "Drops.lean")), f"missing Drops.lean in {bdir}"
        # (AGORA-1100) every graph has its slot map, and the bundle states
        # them in A2's numbering
        dl = open(os.path.join(bdir, "Drops.lean"), encoding="utf-8").read()
        assert "def dropMaps : List D.SlotMap" in dl and "theorem drops_lowered" in dl, f"no slot map in {bdir}"
        assert "drops_lean" in m["hashes"], f"missing hashes.drops_lean in {bdir}"
        assert "llvm-path-extractor" in lids, f"missing llvm-path-extractor ledger row in {bdir}"
    else:
        assert not os.path.exists(os.path.join(bdir, "Drops.lean")), f"unexpected Drops.lean in {bdir}"
        assert "drops_lean" not in m["hashes"], f"unexpected hashes.drops_lean in {bdir}"
    for c in m["claims"]:
        if c["id"] in ("M.safe", "M.leak", "M.race"):
            if n_ok > 0:
                assert "llvm-path-extractor" in c["premises"], f"missing premise in {bdir}"
            assert c["binary_status"] in ("proved-path-model", "validated", "unsupported")
            assert c["effective_status"] == "assumed"
j22 = json.load(open(os.path.join(root, "joins_each_freeing_a_different_vec", "joins_each_freeing_a_different_vec.cert", "manifest.json"), encoding="utf-8"))
assert j22["claims"][0]["binary_status"] == "proved-path-model"
assert all(f["binary"] == "proved-path-model" for f in j22["coverage"]["functions"])
assert acc == want_acc, f"expected {want_acc} accepted certify programs, got {acc}"
assert own_proved >= 58, f"expected >= 58 proved-path-model own functions, got {own_proved}"
# (string_lent_back_by_a_forwarder's main binds a lent result in a view
# slot: no drop flag, never released, AGORA-1126. raw_strings_held_in_a_vec's
# main releases a raw text vec_at_loc hands over at run time via select on
# nurl_ret_owned_get through a non-escaping shuttle alloca, AGORA-1209,
# which an immutable raw alias's slot is too, AGORA-1254)
# (AGORA-1618) payload_taken_over_by_the_call_it_is_handed_to's main, results
# whose payload an arm takes, in slots with no drop flag: the 13th; (AGORA-1644)
# payload_handed_back_or_up_by_its_arm's three functions, the same: the 16th;
# (AGORA-1644) closure_reads_a_borrowed_parameter's two closures, whose slot
# for a capture the environment lends has no drop flag: the 18th
# (AGORA-1840) …and the closures of four programs that give captures away,
# the same, and the three mains that move them into an environment: the 24th
# (AGORA-2233) …and the functions of the borrow_or_a_value_… programs, whose
# name has a drop flag that is a phi of its arms' constants (AGORA-2243): eight, 25 in all
# (AGORA-2244, AGORA-2246) …and six whose slot for what a Vec's element, or a
# copy of an option, holds has no drop flag, or whose result is lent on one
# path: copies_of_every_kind's some, element_handed_back's cell_at,
# element_or_a_value_handed_back's value_at and measure,
# vec_of_enums_matched's weight, vec_of_options_read's len_at (AGORA-2257): 31
# (AGORA-2259) …and three whose slot for a loop's element, a struct, an enum or a
# share, has no drop flag: loop_element_kept's copied, add and shares
# (AGORA-2257): 34
# (AGORA-2252) …and name_for_a_field's total, the same of a loop over a named
# field (AGORA-2257): 35
# (AGORA-2167) …and text_appended_to_a_matched_payload's grown, whose option is
# matched in place, its slot without a drop flag (AGORA-2257): 36
# (AGORA-2282) …and name_for_a_field_handed_on_in_a_loop's nested, whose name for
# a field of a struct in a struct has such a slot (AGORA-2257): 37
assert own_unsup <= 37, f"expected <= 37 unsupported own functions, got {own_unsup}"
# (AGORA-1573) slice_handed_back_joined_and_taken_over's pick hands over one of
# two slices, each its own on every run: no drop is decided at run time
s1573 = json.load(open(os.path.join(root, "slice_handed_back_joined_and_taken_over", "slice_handed_back_joined_and_taken_over.cert", "manifest.json"), encoding="utf-8"))
u1573 = [(f["name"], f["binary_reason"]) for f in s1573["coverage"]["functions"] if f["binary"] != "proved-path-model"]
assert u1573 == [], f"slice_handed_back_joined_and_taken_over: {u1573}"
# (AGORA-1280) owner_declared_before_its_value's pick hands back its join,
# the phi of its arms' fresh values, which nurlc notes: proved-path-model
o1280 = json.load(open(os.path.join(root, "owner_declared_before_its_value", "owner_declared_before_its_value.cert", "manifest.json"), encoding="utf-8"))
p1280 = [f for f in o1280["coverage"]["functions"] if f["name"] == "pick"]
assert len(p1280) == 1 and p1280[0]["binary"] == "proved-path-model", f"pick is not proved-path-model: {p1280}"
s1126 = json.load(open(os.path.join(root, "string_lent_back_by_a_forwarder", "string_lent_back_by_a_forwarder.cert", "manifest.json"), encoding="utf-8"))
m1126 = [f for f in s1126["coverage"]["functions"] if f["name"] == "main"]
assert len(m1126) == 1 and m1126[0]["binary"] == "proved-path-model", f"string_lent_back_by_a_forwarder main is not proved-path-model: {m1126}"
s1209 = json.load(open(os.path.join(root, "raw_strings_held_in_a_vec", "raw_strings_held_in_a_vec.cert", "manifest.json"), encoding="utf-8"))
m1209 = [f for f in s1209["coverage"]["functions"] if f["name"] == "main"]
assert len(m1209) == 1 and m1209[0]["binary"] == "proved-path-model", f"raw_strings_held_in_a_vec main is not proved-path-model: {m1209}"
EOF3
then ok "Phase D: all $n_accepted accepted certify programs verified (>=58 own proved-path-model, <=37 unsupported, owner_declared_before_its_value pick, incl. joins_each_freeing_a_different_vec, string_lent_back_by_a_forwarder, and raw_strings_held_in_a_vec main)"
else bad "Phase D: accepted certify programs manifest/Drops.lean check"; fi

# (b) Standalone module check of Drops.lean via lake env lean
if ( cd "$ROOT/formal" && lake env lean "$TMP/progs/joins_each_freeing_a_different_vec/joins_each_freeing_a_different_vec.cert/Drops.lean" > "$TMP/drops_mod.log" 2>&1 ) \
    && grep -q "'Cert.drops_safe' depends on axioms: \[propext, Classical.choice, Quot.sound\]\|'Cert.drops_safe' depends on axioms: \[propext, Quot.sound\]\|'Cert.drops_safe' does not depend on any axioms" "$TMP/drops_mod.log"; then
    ok "Phase D: standalone Drops.lean for joins_each_freeing_a_different_vec proves Cert.drops_safe on standard axioms"
    if grep -q "'Cert.drops_lowered' depends on axioms: \[propext, Classical.choice, Quot.sound\]" "$TMP/drops_mod.log" \
        && grep -q "⟨91, \[45, 43, 41," "$TMP/progs/joins_each_freeing_a_different_vec/joins_each_freeing_a_different_vec.cert/Drops.lean"; then
        ok "Phase D: its graph in A2's numbering, Cert.drops_lowered, on standard axioms (AGORA-1100)"
    else bad "Phase D: Cert.drops_lowered for joins_each_freeing_a_different_vec"; fi
else bad "Phase D: standalone Drops.lean check"; cat "$TMP/drops_mod.log" | head -8; fi

# (b2) AGORA-1127: the slot map names A2's variables as Program.lean numbers
# them. main's map counts main's `nvars`; its numbers below that are exactly
# the variables main's term binds `w` (the call of mk) and `u` (a new Vec)
# to, and every other slot's number is past them, so none is a temporary of
# the term. (`u` is bound where its new Vec is made, AGORA-1190.)
SM="$TMP/slotmap"; mkdir -p "$SM"; cp packages/nurl-cert/tests/slot_map_names_a2_variables.nu "$SM/"
"$C" certify "$SM/slot_map_names_a2_variables.nu" "${CA[@]}" > "$SM/certify.out" 2>&1; rc=$?
"$C" verify "$SM/slot_map_names_a2_variables.cert" --formal "$ROOT/formal" > "$SM/verify.out" 2>&1; vrc=$?
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "drops: Drops.lean" "$SM/certify.out" \
    && python3 - "$SM/slot_map_names_a2_variables.cert" <<'EOF2'
import os, re, sys
b = sys.argv[1]
prog = open(os.path.join(b, "Program.lean"), encoding="utf-8").read()
drops = open(os.path.join(b, "Drops.lean"), encoding="utf-8").read()
mi = re.search(r"def entry : Stmt := \.letcall 0 (\d+)", prog).group(1)
body = re.search(r"def fn" + mi + r" : Fn :=\n(.*?)(?=\ndef |\Z)", prog, re.S).group(1)
nvars = int(re.search(r"nvars := (\d+) \}", body).group(1))
wm = re.search(r"\.letcall (\d+) \d+ \[\] \(\.letv (\d+) \(\.var \1\)", body)
w, t = int(wm.group(2)), int(wm.group(1))
u = int(re.search(r"\.letv (\d+) \(\.new \.int\)", body).group(1))
cfgs = drops.split("def dropCFGs", 1)[1].split("\n]\n", 1)[0]
names = re.findall(r"^  -- (\S+)$", cfgs, re.M)
maps = drops.split("def dropMaps", 1)[1].split("\n]\n", 1)[0]
sms = re.findall(r"⟨(\d+), \[([0-9, ]*)\]⟩", maps)
assert len(names) == len(sms), (names, sms)
nv, m = sms[names.index("_nurl_main")]
nv, m = int(nv), [int(x) for x in m.split(", ")]
assert nv == nvars, f"the map counts {nv} variables, main's term {nvars}"
# (AGORA-1263: and the call's temporary, whose register the result is made on)
assert sorted(x for x in m if x < nv) == sorted([w, u, t]), f"map {m}: w is {w}, u is {u}, the call's temporary {t}"
assert len(set(m)) == len(m), f"map {m} repeats a number"
EOF2
then ok "Phase D: the slot map names main's w and u as Program.lean does, the rest past its nvars (AGORA-1127)"
else bad "Phase D: the slot map in Program.lean's numbering (certify rc $rc, verify rc $vrc)"; fi
# (AGORA-1195) Two String temporaries on one line, dropped in an `if` arm:
# nurlc's --slot-names ties each call's register to its core temporary by
# id, so main's map names both (A2's 3 and 4) below its nvars, none twice;
# tied to nothing, they were numbered past it.
cp packages/nurl-cert/tests/slot_map_ties_a_temporary.nu "$SM/"
"$C" certify "$SM/slot_map_ties_a_temporary.nu" "${CA[@]}" > "$SM/tmp.out" 2>&1; rc=$?
"$C" verify "$SM/slot_map_ties_a_temporary.cert" --formal "$ROOT/formal" > "$SM/tmp_verify.out" 2>&1; vrc=$?
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && python3 - "$SM/slot_map_ties_a_temporary.cert" <<'EOF2'
import os, re, sys
b = sys.argv[1]
prog = open(os.path.join(b, "Program.lean"), encoding="utf-8").read()
drops = open(os.path.join(b, "Drops.lean"), encoding="utf-8").read()
nvars = int(re.findall(r"nvars := (\d+) \}", prog)[-1])
maps = drops.split("def dropMaps", 1)[1].split("\n]\n", 1)[0]
sms = re.findall(r"⟨(\d+), \[([0-9, ]*)\]⟩", maps)
assert len(sms) == 1, sms
nv, m = int(sms[0][0]), [int(x) for x in sms[0][1].split(", ")]
assert nv == nvars, (nv, nvars)
assert len(m) == 2 and len(set(m)) == 2 and all(x < nv for x in m), f"map {m}, nvars {nv}"
# (in order: the graph's slots follow the registers, %rN of `xy`'s string_from
# first; its temporary is core v2, A2's 3, and `abc`'s is v3, A2's 4 - a
# same-line swap would pass the checks above, D.Lowers checks no repeat only)
assert m == [3, 4], f"map {m}: expected xy's temporary 3, then abc's 4"
assert "no slot of the graph makes" not in drops
EOF2
then ok "Phase D: a call's temporary is tied to its core variable by id, two on one line (AGORA-1195)"
else bad "Phase D: temporaries tied by id (certify rc $rc, verify rc $vrc)"; sed 's/^/        /' "$SM/tmp.out" | tail -5; fi
# (AGORA-1206) A raw text's release is no operation only where that very
# slot is known to hold null - never set, or emptied by its own release in
# the same block - not where its group is released: two slots holding one
# pointer, the second released after the first, is a double free tv refuses;
# one slot released again after its release frees null, and a null stored
# after a release loses nothing: both accepted. A raw slot owns only a fresh
# value (a call whose summary says `ret_owned=str`): a borrowed parameter
# stored there, then released, is refused. (tv_raw_probes.sums: that summary
# for nurl_str_int.) A fresh value stored into two raw slots is one owner
# copied, released twice: refused, as is a global's address. A fresh value
# released in a loop is a new one each round. A value handed over by
# `__nurl_argxfen` and stored back makes its slot own it again: given to a
# sink after that, its release is a double free, refused. A released value
# keeps its identity when its slot is given another: handed to a sink after,
# it is refused, not taken for the slot's new value. A false-flag hand-over
# lends the text to the next call only: handed over for real later, to a
# keeper, the slot's release is refused, as it is when a keeper takes it in a
# later call, or when another text's hand-over comes between. Lent to a call
# at two keep positions, it is lent at both; handed over through any other
# slot, it is lent no longer. A slot no store gave null in the entry block
# holds what the stack held: its release is no no-op, and a slot given a
# value copied from one is refused; a copy of a slot known null stays null,
# and a write through a pointer into the slot is refused. Owned raw text
# handed over gets its identity on that path: handed over again, or stored,
# it is refused; handed over once in each of two exclusive arms, it is not. A fresh value a call took over is no raw
# slot's, nor handed over again, and a keeps= parameter is a view, no owner.
TP="packages/nurl-cert/tests"; TS="$TP/tv_raw_probes.sums"
# (a probe holds only with tv's exit status too: 3 for a mismatch, 0 otherwise)
tv_rc() { local out rc; out=$("$C" tv "$1" --sums "$TS" --verbose 2>&1); rc=$?; [ "$rc" = "$2" ] && grep -q -- "$3" <<< "$out"; }
# (the same sums with CRLF line ends, made here: git would store them as LF)
TSCR=$(mktemp); sed 's/$/\r/' "$TS" > "$TSCR"
# (AGORA-1261) A closure binding's environment: nurlc keeps it with an owner
# slot beside the binding's (`<name>__envown`), which holds the env of the
# binding's value while the binding owns it, and releases the env of the
# value the binding holds under that slot. tv reads the owner slot as the
# binding's drop flag (`__tv_clo_norm`), so the walk follows the env: its
# release validates; a second closure stored over an owned one (its env
# leaked), or one handed to a sink with the owner slot left set (released
# again), is refused, where tv saw no env before and validated both. A
# callee that keeps the closure keeps a view of its env (nurlc leaves the
# owner slot set), and one handed to a sink with the slot cleared validates.
# (AGORA-1280) A value join nurlc notes (`; nurl.slot %p #N line` on the
# phi of a `?`'s arms): each arm's fresh call result moves into the join's
# slot on its edge, and the function hands the join back; reached over a
# conditional branch (the move would be on one edge only) it is refused. A
# fresh call result freed raw before anything takes it up (an arm's, or a
# result's) is refused, where tv validated it before: the walk gives it its
# slot only where it is consumed.
TJS="$TP/tv_join_probes.sums"
tvj_rc() { local out rc; out=$("$C" tv "$1" --sums "$TJS" --verbose 2>&1); rc=$?; [ "$rc" = "$2" ] && grep -q -- "$3" <<< "$out"; }
if tvj_rc "$TP/tv_join_of_fresh_values_returned.llir" 0 "validated 1, unsupported 0, mismatch 0" \
    && tvj_rc "$TP/tv_join_reached_over_a_conditional_branch.llir" 0 "unsupported: __nurl_fn.pick: a join's phi reached over a conditional branch" \
    && tvj_rc "$TP/tv_join_of_a_freed_value.llir" 0 "unsupported: __nurl_fn.pick: a raw free, copy or destructor call on memory a tracked value owns" \
    && tvj_rc "$TP/tv_join_of_a_block_freed_value.llir" 0 "unsupported: __nurl_fn.pick: a raw free, copy or destructor call on memory a tracked value owns" \
    && tvj_rc "$TP/tv_fresh_result_freed_then_returned.llir" 0 "unsupported: __nurl_fn.pick: a raw free, copy or destructor call on memory a tracked value owns" \
    && tvj_rc "$TP/tv_scalar_call_result_as_a_length.llir" 0 "validated 1, unsupported 0, mismatch 0"; then
    ok "tv: a value join's phi takes its arms' fresh values on their edges; over a conditional branch, or of a value freed raw, refused; a number a call hands back is no tracked memory (AGORA-1280)"
else bad "tv: a value join's phi (AGORA-1280)"; fi
# (AGORA-1385) what cannot start a panic is told by a runtime function's whole
# name: a function of the program's own that keeps a literal name (--keep)
# beginning like one, and that panics, is a call the caller prepares for.
# With the preparation (nurlc's own output) the caller validates; with it
# taken out it does not. A real release needs none.
LN=$(mktemp -d); lnok=1
for ln in own_name nurl_free_mine nurl_block_free_mine nurl_vctl_mine nurl_journal_mine; do
    cat > "$LN/p.nu" <<EOF
\$ \`stdlib/core/string.nu\`
\$ \`stdlib/std/panic.nu\`
@ $ln i n → i { ? > n 100 { ( nurl_panic \`too many\` ) } {} ^ + n 1 }
@ pick i n → i { : String s ( string_from \`held\` ) : i r ( $ln n ) ^ r }
@ main → i { : ~ i out 0 ( recover \\ → v { = out ( pick 1 ) } ) ^ - out 2 }
EOF
    "$NURLC" -g --keep=$ln "$LN/p.nu" > "$LN/with.ll" 2>/dev/null
    "$NURLC" --emit-core --keep=$ln "$LN/p.nu" > "$LN/p.core" 2>/dev/null
    sed '/define i64 @__nurl_fn.pick(/,/^}/{/@nurl_journal_push\|@nurl_journal_forget/d;}' "$LN/with.ll" > "$LN/without.ll"
    grep -q "call i64 @$ln(" "$LN/with.ll" && ! cmp -s "$LN/with.ll" "$LN/without.ll" || lnok=0
    lnt() { "$C" tv "$LN/$1.ll" --core "$LN/p.core" --journal --fn __nurl_fn.pick --verbose 2>&1; }
    [[ "$(lnt with)" == *"validated 1, unsupported 0, mismatch 0"* ]] || lnok=0
    [[ "$(lnt without)" == *"panic journal invariant violated at a call that may panic, to @$ln"* ]] || lnok=0
    sed "s/call i64 @$ln(i64 %\.n)/call i64 @nurl_block_free(i64 %.n)/" "$LN/without.ll" > "$LN/release.ll"
    [[ "$(lnt release)" == *"validated 1, unsupported 0, mismatch 0"* ]] || lnok=0
    # Handed what the caller owns, such a function reads it; a real release
    # there is one the model does not follow.
    sed -i -e "s/@ $ln i n/@ $ln String s i n/" -e "s/( $ln n )/( $ln s n )/" "$LN/p.nu"
    "$NURLC" -g --keep=$ln "$LN/p.nu" > "$LN/lent.ll" 2>/dev/null
    "$NURLC" --emit-core --keep=$ln "$LN/p.nu" > "$LN/p.core" 2>/dev/null
    sed "s/@$ln(/@nurl_block_free(/" "$LN/lent.ll" > "$LN/freed.ll"
    [[ "$(lnt lent)" == *"validated 1, unsupported 0, mismatch 0"* ]] || lnok=0
    [[ "$(lnt freed)" == *"unsupported: __nurl_fn.pick: a raw free, copy or destructor call on memory a tracked value owns"* ]] || lnok=0
done
rm -rf "$LN"
if [ $lnok = 1 ]; then ok "tv: a function whose literal name begins like a runtime function's is read as any other (AGORA-1385)"
else bad "tv: a literal name that begins like a runtime function's (AGORA-1385)"; fi
# (AGORA-1573) a call's named temporary registered with the panic journal for
# the call it is handed to: the journal's slot is a second name of the value,
# so the release by value after the call is its one release (certify failed
# on it, "by-value release of already-released"). Released twice or never,
# left registered at the return, or released while registered with a call
# that may panic to come, it is a mismatch. (--slot-names: the names certify
# reads.) And one a struct literal carries already, registered while the
# literal's later fields are made, is the literal's.
TJ=$(mktemp -d); tjok=1
cp packages/nurl-cert/tests/temporary_handed_to_a_panicking_call.nu "$NC/"
"$C" certify "$NC/temporary_handed_to_a_panicking_call.nu" "${CA[@]}" > "$TJ/c.out" 2>&1 && head -1 "$TJ/c.out" | grep -q "^accepted" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["binary"] for x in m["coverage"]["functions"]}; sys.exit(0 if f.get("__closure_1")=="proved-path-model" else 1)' "$NC/temporary_handed_to_a_panicking_call.cert/manifest.json" || tjok=0
"$NURLC" --slot-names packages/nurl-cert/tests/temporary_handed_to_a_panicking_call.nu > "$TJ/as.ll" 2>/dev/null
"$NURLC" --emit-core packages/nurl-cert/tests/temporary_handed_to_a_panicking_call.nu > "$TJ/p.core" 2>/dev/null
sed '/define void @__closure_1(/,/^}/{/@__dropifv_Vec__i64(/{p}}' "$TJ/as.ll" > "$TJ/twice.ll"
sed '/define void @__closure_1(/,/^}/{/@nurl_journal_forget_slot/d}' "$TJ/as.ll" > "$TJ/kept.ll"
sed '/define void @__closure_1(/,/^}/{/@__dropifv_Vec__i64(/d}' "$TJ/as.ll" > "$TJ/never.ll"
awk '/define void @__closure_1\(/{c=1} /^}/{c=0} c&&/@nurl_journal_forget_slot/{f=$0; next} c&&/@__dropifv_Vec__i64\(/{print; print "  %r99 = call i64 @__nurl_fn.boom(%Vec__i64 zeroinitializer, i64 1)"; print f; next} {print}' "$TJ/as.ll" > "$TJ/late.ll"
# (read through a second name of it after its release: not validated either)
awk '/define void @__closure_1\(/{c=1} /^}/{c=0} c&&/store %Vec__i64 %r0, ptr/{print "  %r90 = call %Vec__i64 @__nurl_cloneif_Vec__i64(i1 false, %Vec__i64 %r0)"} {print} c&&/@__dropifv_Vec__i64\(/{print "  %r91 = call i64 @__nurl_fn.vec_len__i64(%Vec__i64 %r90)"}' "$TJ/as.ll" > "$TJ/alias.ll"
grep -q 'r90 = ' "$TJ/alias.ll" || tjok=0
for x in twice kept never late alias; do cmp -s "$TJ/as.ll" "$TJ/$x.ll" && tjok=0; done
tjt() { "$C" tv "$TJ/$1.ll" --core "$TJ/p.core" --sums "$TJ/p.core" --journal --nurlc "$NURLC" --fn __closure_1 2>&1; }
[[ "$(tjt as)" == *"validated 1, unsupported 0, mismatch 0"* ]] || tjok=0
[[ "$(tjt twice)" == *"by-value release of already-released"* ]] || tjok=0
[[ "$(tjt kept)" == *"value leaks or remains journaled at return"* ]] || tjok=0
[[ "$(tjt never)" == *"value leaks or remains journaled at return"* ]] || tjok=0
[[ "$(tjt late)" == *"panic journal invariant violated at a call that may panic"* ]] || tjok=0
[[ "$(tjt alias)" == *"validated 0, "* ]] || tjok=0
SL=tools/fuzz/holes/struct_literal_whose_later_field_panics_drops_the_earlier_ones_runs_clean.nu
"$NURLC" --slot-names "$SL" > "$TJ/sl.ll" 2>/dev/null; "$NURLC" --emit-core "$SL" > "$TJ/sl.core" 2>/dev/null
[[ "$("$C" tv "$TJ/sl.ll" --core "$TJ/sl.core" --sums "$TJ/sl.core" --journal --nurlc "$NURLC" 2>&1 | tail -1)" == "validated "*", mismatch 0"* ]] || tjok=0
if [ $tjok = 1 ]; then ok "tv: a temporary journaled for a call that may panic: released once by value; twice, never, late, or left registered, a mismatch (AGORA-1573)"
else bad "tv: a temporary journaled for a call that may panic (AGORA-1573)"; head -3 "$TJ/c.out"; for x in as twice kept never late alias; do tjt $x | head -2; done; fi
rm -rf "$TJ"
# (AGORA-1608) a call's result nobody binds is the function's from the call
# on: with its release taken out of the compiled function, or doubled, the
# function is a mismatch, with nurlc's names of the registers and without
# (the first validated: such a value was met at its release alone).
TR=$(mktemp -d); trok=1
"$NURLC" --slot-names packages/nurl-cert/tests/temporaries_released_after_the_call_that_reads_them.nu > "$TR/n.ll" 2>/dev/null
"$NURLC" -g packages/nurl-cert/tests/temporaries_released_after_the_call_that_reads_them.nu > "$TR/g.ll" 2>/dev/null
"$NURLC" --emit-core packages/nurl-cert/tests/temporaries_released_after_the_call_that_reads_them.nu > "$TR/p.core" 2>/dev/null
trt() { "$C" tv "$TR/$1.ll" --core "$TR/p.core" --sums "$TR/p.core" --journal --nurlc "$NURLC" --fn "__nurl_fn.$2" 2>&1 | head -1; }
for v in n g; do for fn in of_a_vec of_a_slice of_an_element on_one_path in_a_loop until_a_panic; do
    sed "/@__nurl_fn.$fn(/,/^}/{/^  call void @__dropifv_/d}" "$TR/$v.ll" > "$TR/never.ll"
    sed "/@__nurl_fn.$fn(/,/^}/{/^  call void @__dropifv_/p}" "$TR/$v.ll" > "$TR/twice.ll"
    if cmp -s "$TR/$v.ll" "$TR/never.ll"; then trok=0; echo "        $v $fn: no release to take out"; fi
    [[ "$(trt $v $fn)" == "validated 1,"* ]] || { trok=0; echo "        $v $fn: $(trt $v $fn)"; }
    [[ "$(trt never $fn)" == "mismatch: "*"leaks"* ]] || { trok=0; echo "        $v $fn, never released: $(trt never $fn)"; }
    [[ "$(trt twice $fn)" == "mismatch: "*"by-value release of already-released"* ]] || { trok=0; echo "        $v $fn, released twice: $(trt twice $fn)"; }
done; done
# (a cast of the element pointer whose type is named as the cast's register
# is; the release replaced by a branch only a panic takes, or only a return)
python3 - "$TR" <<'EOF3'
import re, sys
d = sys.argv[1]; s = open(d + "/n.ll", encoding="utf-8").read()
def edit(fn, out, change):
    i = s.rindex("\n", 0, s.index("@__nurl_fn." + fn + "(")) + 1
    j = s.index("\n}", i) + 2
    open(d + "/" + out, "w", encoding="utf-8").write(s[:i] + change(s[i:j]) + s[j:])
def cast(f):
    m = re.search(r"\n  (%[\w.]+) = extractvalue [^\n]*, 0\n", f)
    return f[:m.end()] + "  %P = bitcast %P* " + m.group(1) + " to i8*\n" + f[m.end():]
def branch(cond, stop="  call void @nurl_panic(i8* null)\n"):
    def go(f):
        m = re.search(r"\n  call void @__dropifv_[^\n]*\n", f)
        return f[:m.start() + 1] + "  br i1 " + cond + ", label %px, label %rx\npx:\n" + stop + "  unreachable\nrx:\n" + f[m.end():]
    return go
edit("of_an_element", "cast.ll", cast)
edit("of_a_vec", "panics.ll", branch("true"))
edit("of_a_vec", "returns.ll", branch("false"))
edit("of_a_vec", "nothing.ll", branch("true", ""))
EOF3
[[ "$(trt cast of_an_element)" == "validated 1,"* ]] || { trok=0; echo "        a cast named as its type: $(trt cast of_an_element)"; }
[[ "$(trt panics of_a_vec)" == "validated 1,"* ]] || { trok=0; echo "        only a panic follows: $(trt panics of_a_vec)"; }
# (…and with no panic there, a run comes to the `unreachable`: AGORA-2140)
[[ "$(trt nothing of_a_vec)" == "validated 0, unsupported 1,"* ]] || { trok=0; echo "        a run comes to an unreachable: $(trt nothing of_a_vec)"; }
[[ "$(trt returns of_a_vec)" == "mismatch: "*"leaks"* ]] || { trok=0; echo "        only a return follows: $(trt returns of_a_vec)"; }
rm -rf "$TR"
if [ $trok = 1 ]; then ok "tv: a call's result nobody binds, released once; its release taken out or doubled, a mismatch; none owed where only a panic follows (AGORA-1608)"
else bad "tv: a call's result nobody binds (AGORA-1608)"; fi
# (AGORA-1251) a callee that publishes "not owned" as its last act on every
# return: the caller's select on the bit right after the call picks null, no
# run-time hand-over owner; one that may publish "owned" stays a hand-over
TRS="$TP/tv_ret_owned_bit_probes.sums"
# (after its 0, the callee publishes 1 in a call spelled with a carriage
# return, made here: the last call, as the reader takes calls, is that one)
awk '{ print } /call void @__nurl_ret_owned_pub\(i1 true, i64 %r2\)/ { printf "  call\rvoid @nurl_ret_owned_set(i64 1)\n" }' \
    "$TP/tv_ret_owned_bit_published_zero.llir" > "$TMP/tv_ret_owned_bit_carriage_return.llir"
tvr_rc() { local out rc; out=$("$C" tv "$1" --sums "$TRS" --verbose 2>&1); rc=$?; [ "$rc" = "$2" ] && grep -q -- "$3" <<< "$out"; }
if tvr_rc "$TP/tv_ret_owned_bit_published_zero.llir" 0 "validated 3, unsupported 0, mismatch 0" \
    && tvr_rc "$TP/tv_ret_owned_bit_published_one.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TP/tv_ret_owned_bit_publisher_not_the_runtimes.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TP/tv_ret_owned_bit_slot_address_stored.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TP/tv_ret_owned_bit_loaded_before_its_store.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TP/tv_ret_owned_bit_second_return_publishes_one.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TP/tv_ret_owned_bit_slot_stored_one_tab_spaced.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TMP/tv_ret_owned_bit_carriage_return.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tvr_rc "$TP/tv_ret_owned_bit_cast_callee_publishes_one.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return"; then
    ok "tv: a call whose callee publishes \"not owned\" on every return hands nothing over at run time; one that may publish \"owned\", through a publisher not the runtime's, a slot whose address is stored, one loaded before its 0 or stored 1 after it, a second return or a last call (a carriage return in it, a cast callee) that publishes 1, does (AGORA-1251)"
else bad "tv: the run-time ownership bit a callee publishes (AGORA-1251)"; fi
# (AGORA-1461) a Set grown under a recover: which runtime functions may stop
# is nurlc's to answer, and the built-in table's where nurlc does not start,
# which says so. (Before, every one might, and right code was a mismatch.)
SG="$TMP/setgrow"; mkdir -p "$SG"
cat > "$SG/p.nu" <<'EOF9'
$ `stdlib/std/set.nu`
$ `stdlib/std/panic.nu`
@ main → i {
    : ( Set i ) s ( set_new [i] )
    ( recover \ → v { ( set_add [i] s 4 \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) } )
    ^ - ( set_len [i] s ) 1
}
EOF9
"$NURLC" -g "$SG/p.nu" > "$SG/p.ll" 2> /dev/null && "$NURLC" --emit-core "$SG/p.nu" > "$SG/p.core" 2> /dev/null
"$C" tv "$SG/p.ll" --core "$SG/p.core" --journal --verbose --nurlc "$NURLC" > "$SG/with.out" 2>&1; wrc=$?
"$C" tv "$SG/p.ll" --core "$SG/p.core" --journal --verbose --nurlc "$SG/no-such-nurlc" > "$SG/without.out" 2>&1; nrc=$?
if [ "$wrc" = 0 ] && [ "$nrc" = 0 ] && grep -q "mismatch 0" "$SG/with.out" && grep -q "mismatch 0" "$SG/without.out" \
    && grep -q "using the built-in table" "$SG/without.out" && ! grep -q "using the built-in table" "$SG/with.out"; then
    ok "tv: a Set grown under a recover validates, with nurlc and with none to ask (AGORA-1461)"
else bad "tv: a Set grown under a recover (with nurlc $wrc, without $nrc)"; grep -h mismatch "$SG"/*.out | head -4 | sed 's/^/        /'; fi
# … and the table says what nurlc says, of every runtime function's name:
# one it takes for a function that cannot stop, and that can, would leave a
# journal check out of certify and verify, which use the table.
grep -rhoE --include='*.nu' --include='*.c' '\bnurl_[A-Za-z0-9_]+' stdlib compiler/nurlc.nu | sort -u > "$SG/names"
"$NURLC" --may-panic="$(paste -sd, "$SG/names")" 2> /dev/null | sed 's/ T$/ 1/; s/ F$/ 0/; s/ ?$/ -1/' > "$SG/nurlc.ans"
{ echo '$ `stdlib/core/string.nu`'
  awk '/^@ __tv_rt_may_panic /{p=1} p{print} p&&/^}/{exit}' packages/nurl-cert/src/tv_core.nu
  echo '@ main → i {'
  sed 's/.*/    ( nurl_print `& ` ) ( nurl_println_int ( __tv_rt_may_panic `&` ) )/' "$SG/names"
  echo '    ^ 0'; echo '}'; } > "$SG/table.nu"
if "$ROOT/nurl.sh" -O0 "$SG/table.nu" "$SG/table" > "$SG/table.log" 2>&1 && "$SG/table" > "$SG/table.ans" \
    && [ "$(wc -l < "$SG/table.ans")" -gt 1000 ] && cmp -s "$SG/nurlc.ans" "$SG/table.ans"; then
    ok "the table of runtime functions that may stop is nurlc's --may-panic, name by name (AGORA-1461)"
else bad "the table of runtime functions that may stop differs from nurlc's --may-panic"; diff "$SG/nurlc.ans" "$SG/table.ans" | head -6 | sed 's/^/        /'; fi
# (AGORA-1281) nurlc's closure frame table registered with the panic journal
# (a recover program): read as each binding registered under its owner slot,
# forgotten before its release and registered again after, as the table's
# entry stays with its owner slot null; a table whose pair is not a binding
# then its owner is not nurlc's (refused); one never forgotten is caught
tcj_rc() { local out rc; out=$("$C" tv "$1" --sums "$TP/tv_clo_probes.sums" --journal --verbose 2>&1); rc=$?; [ "$rc" = "$2" ] && grep -q -- "$3" <<< "$out"; }
if tcj_rc "$TP/tv_clo_frame_table_registered.llir" 0 "validated 2, unsupported 0, mismatch 0, journal-checked 2" \
    && tcj_rc "$TP/tv_clo_frame_table_pair_swapped.llir" 0 "unsupported: _nurl_main: a journal registration of a slot the model does not track" \
    && tcj_rc "$TP/tv_clo_frame_table_never_forgotten.llir" 3 "mismatch: _nurl_main value leaks or remains journaled at return" \
    && tcj_rc "$TP/tv_clo_frame_table_size_word_wrong.llir" 0 "unsupported: _nurl_main: a journal registration of a slot the model does not track" \
    && tcj_rc "$TP/tv_clo_frame_table_owner_never_live.llir" 0 "unsupported: _nurl_main: a journal registration of a slot the model does not track" \
    && tcj_rc "$TP/tv_clo_frame_table_size_stored_twice.llir" 0 "unsupported: _nurl_main: a journal registration of a slot the model does not track" \
    && tcj_rc "$TP/tv_clo_frame_table_empty.llir" 0 "unsupported: _nurl_main: a journal registration of a slot the model does not track" \
    && tcj_rc "$TP/tv_clo_frame_table_forgotten_before_the_release.llir" 0 "unsupported: _nurl_main: a journal registration of a slot the model does not track"; then
    ok "tv: a closure frame table registered with the panic journal is read as each binding's registration under its owner slot (AGORA-1281)"
else bad "tv: a registered closure frame table (AGORA-1281)"; fi
TCS="$TP/tv_clo_probes.sums"
tvc_rc() { local out rc; out=$("$C" tv "$1" --sums "$TCS" --verbose 2>&1); rc=$?; [ "$rc" = "$2" ] && grep -q -- "$3" <<< "$out"; }
if tvc_rc "$TP/tv_clo_env_released_by_its_binding.llir" 0 "validated 1, unsupported 0, mismatch 0" \
    && tvc_rc "$TP/tv_clo_env_overwritten_while_owned.llir" 3 "mismatch: _nurl_main slot overwritten while it owns a value" \
    && tvc_rc "$TP/tv_clo_env_handed_to_a_sink_and_released.llir" 3 "mismatch: _nurl_main slot released twice, after sink, or while borrowed" \
    && tvc_rc "$TP/tv_clo_env_kept_by_a_callee.llir" 0 "validated 1, unsupported 0, mismatch 0" \
    && tvc_rc "$TP/tv_clo_env_handed_to_a_sink.llir" 0 "validated 1, unsupported 0, mismatch 0"; then
    ok "tv: a closure binding's env is followed under its owner slot: released, refused when leaked or released after a sink, a keeper's a view (AGORA-1261)"
else bad "tv: a closure binding's env under its owner slot (AGORA-1261)"; fi
# (AGORA-1254) An immutable raw alias's slot (`: s b a`, a non-escaping
# local given a value loaded from a raw slot) names that value, in the
# loaded copy's group: read while the owner holds it, it is validated; read
# after the owner's release, reassignment or hand-over, or after a join where
# one path did not set it, it is refused.
if tv_rc "$TP/tv_raw_alias_read_while_its_owner_lives.llir" 0 "validated 3, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_alias_read_after_its_owner_is_released.llir" 0 "unsupported: _nurl_main: a value used after it may have been released or handed on" \
    && tv_rc "$TP/tv_raw_alias_read_after_its_owner_is_reassigned.llir" 0 "unsupported: _nurl_main: a value used after it may have been released or handed on" \
    && tv_rc "$TP/tv_raw_alias_read_after_its_owner_is_handed_over.llir" 0 "unsupported: _nurl_main: a value used after it may have been released or handed on" \
    && tv_rc "$TP/tv_raw_alias_set_on_one_path_read_after_the_join.llir" 0 "unsupported: _nurl_main: raw text borrowed from memory the model does not track"; then
    ok "tv: a raw alias's slot names its owner's value: read while it lives, refused after its release, reassignment, hand-over or a join (AGORA-1254)"
else bad "tv: a raw alias's slot names its owner's value (AGORA-1254)"; fi
if tv_rc "$TP/tv_raw_alias_released_twice.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_slot_released_again_empty.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_given_a_parameter.llir" 0 "unsupported: __nurl_fn.f: a raw text slot given a value not known to be fresh: %p into %a" \
    && tv_rc "$TP/tv_raw_slot_given_a_parameter_through_a_forged_sinkstr.llir" 0 "unsupported: __nurl_fn.f: a raw text slot given a value not known to be fresh: %c into %a" \
    && tv_rc "$TP/tv_raw_slot_given_a_parameter_through_nurlc_sinkstr.llir" 0 "validated 3, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_given_a_parameter_through_the_module_strdup.llir" 0 "validated 4, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_given_a_parameter_through_a_forged_strdup.llir" 0 "unsupported: __nurl_fn.f: a raw text slot given a value not known to be fresh: %c into %a" \
    && tv_rc "$TP/tv_raw_slot_given_a_parameter_through_the_strdup_of_a_forged_empty_text.llir" 0 "unsupported: __nurl_fn.f: a raw text slot given a value not known to be fresh: %c into %a" \
    && tv_rc "$TP/tv_raw_slot_nulled_after_release.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_fresh_stored_in_two_slots.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_slot_given_a_global.llir" 0 "a raw text slot given a value not known to be fresh: @byte into %a" \
    && tv_rc "$TP/tv_raw_fresh_released_each_round.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_restored_after_handover.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_slot_reused_after_release.llir" 3 "mismatch: _nurl_main value handed to sink twice, after release" \
    && tv_rc "$TP/tv_raw_lent_then_handed_over.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_lent_past_its_call.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_lent_not_renewed_by_another.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_lent_to_two_keep_positions.llir" 0 "validated 3, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_lent_handed_over_through_another_slot.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_slot_never_set.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_fresh_sunk_then_stored.llir" 3 "mismatch: _nurl_main unconditional drop of released" \
    && tv_rc "$TP/tv_raw_slot_given_a_keeps_parameter.llir" 0 "a raw text slot given a value not known to be fresh: %p into %a" \
    && tv_rc "$TP/tv_raw_slot_given_an_unset_value.llir" 0 "unsupported: _nurl_main: a raw text slot released whose value may never have been set" \
    && tv_rc "$TP/tv_raw_slot_given_a_null_copy.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_written_through_an_alias.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_slot_written_through_a_select.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_slot_written_through_an_indented_select.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_fresh_copied_before_its_store.llir" 0 "unsupported: _nurl_main: a copy of owned raw text taken before the text is tracked" \
    && tv_rc "$TP/tv_raw_slot_address_spilled.llir" 0 "unsupported: _nurl_main: a raw text slot's address stored or handed to a call" \
    && tv_rc "$TP/tv_raw_slot_address_read_back_from_the_panic_frame.llir" 0 "unsupported: _nurl_main: a read of the panic frame that holds raw text slots' addresses" \
    && tv_rc "$TP/tv_raw_null_fact_withdrawn_by_an_unset_copy.llir" 0 "unsupported: _nurl_main: a raw text slot released whose value may never have been set" \
    && tv_rc "$TP/tv_raw_release_flag_not_a_constant.llir" 0 "unsupported: _nurl_main: a raw text release whose flag is not a constant" \
    && tv_rc "$TP/tv_raw_fresh_compared_before_its_store.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_fresh_compared_with_spacing_before_its_store.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_written_through_a_tight_select.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_slot_written_through_a_later_phi.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_slot_address_in_a_false_panic_frame.llir" 0 "unsupported: _nurl_main: a raw text slot's address stored or handed to a call" \
    && tv_rc "$TP/tv_raw_fresh_handed_over_from_untracked_memory.llir" 0 "unsupported: _nurl_main: raw text handed over from memory the model does not track" \
    && tv_rc "$TP/tv_raw_released_text_borrowed_from_untracked_memory.llir" 0 "unsupported: _nurl_main: raw text borrowed from memory the model does not track" \
    && tv_rc "$TP/tv_raw_fresh_selected_with_spacing_then_handed_over.llir" 3 "mismatch: _nurl_main unconditional drop of released, sunk, or borrowed slot" \
    && tv_rc "$TP/tv_raw_hand_over_then_a_branch_to_the_release.llir" 0 "unsupported: _nurl_main: a branch between a raw text hand-over and its call" \
    && tv_rc "$TP/tv_raw_hand_over_flag_not_a_constant.llir" 0 "unsupported: _nurl_main: a raw text hand-over whose flag is not a constant" \
    && tv_rc "$TP/tv_raw_fresh_compared_with_a_tab_before_its_store.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_null_handed_over_then_a_branch.llir" 0 "validated 3, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_hand_over_of_a_value_not_read_from_its_slot.llir" 0 "unsupported: _nurl_main: a raw text hand-over of a value not read from its slot" \
    && tv_rc "$TP/tv_raw_fresh_in_a_flagged_slot_then_handed_over.llir" 0 "unsupported: _nurl_main: owned raw text stored into a slot released under a flag" \
    && TS="$TSCR" tv_rc "$TP/tv_raw_fresh_compared_before_its_store.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_fresh_handed_over_from_untracked_memory_through_a_copy.llir" 0 "unsupported: _nurl_main: raw text handed over from memory the model does not track" \
    && tv_rc "$TP/tv_raw_fresh_copy_stored_in_untracked_memory_then_handed_over.llir" 0 "unsupported: _nurl_main: raw text handed over from memory the model does not track" \
    && tv_rc "$TP/tv_raw_slot_address_reached_through_a_spilled_panic_frame.llir" 0 "unsupported: _nurl_main: a pointer into the panic frame stored to memory" \
    && tv_rc "$TP/tv_raw_view_reloaded_from_a_disjoint_local.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_release_of_null_with_false_flag.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_fresh_handed_over_through_a_volatile_reload.llir" 0 "unsupported: _nurl_main: raw text handed over from memory the model does not track" \
    && tv_rc "$TP/tv_raw_slot_read_through_an_alias_then_handed_over.llir" 0 "unsupported: _nurl_main: a load through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_fresh_borrowed_by_a_notail_call_before_its_store.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_release_of_null_with_false_flag_after_a_tab.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_fresh_borrowed_by_a_notail_call_with_a_tab.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_registered_with_the_panic_journal.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_frame_read_disguised_as_a_registration.llir" 0 "unsupported: _nurl_main: a read of the panic frame that holds raw text slots' addresses" \
    && tv_rc "$TP/tv_raw_handover_faked_by_a_bundle.llir" 0 "unsupported: _nurl_main: a raw text slot's address stored or handed to a call" \
    && tv_rc "$TP/tv_raw_fresh_in_a_generic_slot_then_handed_over.llir" 3 "mismatch: _nurl_main unconditional drop of released, sunk, or borrowed slot" \
    && tv_rc "$TP/tv_raw_release_with_a_tab_before_true.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_spaced_load_lent.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_load_with_a_tab_lent.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_slot_also_released_under_a_flag.llir" 0 "unsupported: _nurl_main: a raw text slot also released under a flag" \
    && tv_rc "$TP/tv_raw_slot_frame_read_with_spacing.llir" 0 "unsupported: _nurl_main: a read of the panic frame that holds raw text slots' addresses" \
    && tv_rc "$TP/tv_raw_slot_read_again_after_a_hand_over.llir" 0 "unsupported: _nurl_main: a raw text slot read again after a hand-over emptied it" \
    && tv_rc "$TP/tv_raw_released_text_handed_over_from_a_reused_slot.llir" 3 "mismatch: _nurl_main value handed to sink twice, after release, or while borrowed" \
    && tv_rc "$TP/tv_raw_generic_release_naming_the_raw_helper_in_a_bundle.llir" 3 "mismatch: __nurl_fn.brw slot released twice, after sink, or while borrowed" \
    && tv_rc "$TP/tv_raw_borrowed_released_by_a_wrapper.llir" 3 "mismatch: __nurl_fn.brw unconditional drop of released, sunk, or borrowed slot" \
    && tv_rc "$TP/tv_raw_null_fact_withdrawn_after_its_copy.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_null_fact_withdrawn_before_its_copy.llir" 0 "unsupported: _nurl_main: a store through a pointer into a raw text slot" \
    && tv_rc "$TP/tv_raw_fresh_handed_over_in_each_arm.llir" 0 "validated 2, unsupported 0, mismatch 0" \
    && tv_rc "$TP/tv_raw_fresh_handed_over_twice.llir" 3 "mismatch: __nurl_fn.two value handed to sink twice" \
    && tv_rc "$TP/tv_raw_fresh_handed_over_twice.llir" 3 "mismatch: _nurl_main value handed to sink twice"; then
    ok "tv: raw-text releases are no operation only on a slot known null; a raw slot owns only a fresh value (AGORA-1206)"
else bad "tv: raw-text release nullness per slot, and fresh-only raw slots (AGORA-1206)"; fi
# (AGORA-1206) A raw runtime text's binding is released through
# `__nurl_rawstr_release`, last bound first, as A2's scope end releases it: main's
# body (fresh texts from nurl_str_int, nurl_strdup, nurl_str_cat3/4, one
# reassigned) is placed in its graph, and the bundle verifies. Released in
# the order they were bound, or by a bare `nurl_free`, it was not.
cp tools/ncore/certify/runtime_fresh_text_from_a_number.nu "$SM/"
"$C" certify "$SM/runtime_fresh_text_from_a_number.nu" "${CA[@]}" > "$SM/raw.out" 2>&1; rc=$?
"$C" verify "$SM/runtime_fresh_text_from_a_number.cert" --formal "$ROOT/formal" > "$SM/raw_verify.out" 2>&1; vrc=$?
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "embedded: 1/1 .*Cert.drops_embedded" "$SM/raw.out" \
    && ! grep -q "not embedded" "$SM/runtime_fresh_text_from_a_number.cert/Drops.lean"; then
    ok "Phase D: raw runtime texts released last first through __nurl_rawstr_release; main embeds (AGORA-1206)"
else bad "Phase D: raw runtime texts embed (certify rc $rc, verify rc $vrc)"; grep -h "embedded\|not embedded" "$SM/raw.out" "$SM/runtime_fresh_text_from_a_number.cert/Drops.lean" 2>/dev/null | sed 's/^/        /'; fi
# An assumed function's stub has no variables (`nvars := 0`): each of its
# slots has a number of its own. A cursor split at its `assign` stands for
# two of A2's variables: no one map names them, so Drops.lean states no slot
# maps, only `drops_safe`. The map lists three slots: a place argument is
# read once, when the call runs (AGORA-1902).
cp packages/nurl-cert/tests/slot_map_of_an_assumed_function.nu packages/nurl-cert/tests/slot_map_none_for_a_split_cursor.nu "$SM/"
"$C" certify "$SM/slot_map_of_an_assumed_function.nu" "${CA[@]}" > "$SM/stub.out" 2>&1; rc=$?
"$C" verify "$SM/slot_map_of_an_assumed_function.cert" --formal "$ROOT/formal" > "$SM/stub_verify.out" 2>&1; vrc=$?
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "drops: Drops.lean (2/2" "$SM/stub.out" \
    && grep -q "fn0 : Fn :=" "$SM/slot_map_of_an_assumed_function.cert/Program.lean" \
    && grep -q "^def assumed : List Nat := \[0\]" "$SM/slot_map_of_an_assumed_function.cert/Program.lean" \
    && [ "$(grep -c 'nvars := 0 }' "$SM/slot_map_of_an_assumed_function.cert/Program.lean")" = 1 ] \
    && grep -q "^  ⟨0, \[0, 1, 2\]⟩,$" "$SM/slot_map_of_an_assumed_function.cert/Drops.lean" \
    && grep -q "^theorem drops_lowered" "$SM/slot_map_of_an_assumed_function.cert/Drops.lean"; then
    ok "Phase D: an assumed function's slots name none of its stub's variables (AGORA-1127)"
else bad "Phase D: an assumed function's slot map (certify rc $rc, verify rc $vrc)"; fi
"$C" certify "$SM/slot_map_none_for_a_split_cursor.nu" "${CA[@]}" > "$SM/split.out" 2>&1; rc=$?
"$C" verify "$SM/slot_map_none_for_a_split_cursor.cert" --formal "$ROOT/formal" > "$SM/split_verify.out" 2>&1; vrc=$?
# (AGORA-1258: `mk`'s local returned on one path, a slot with no drop flag,
# validated too)
# (AGORA-1263: main, a call's result moved into its binding, embeds beside
# it; the split cursor's graph still has no map, so no drops_lowered)
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "drops: Drops.lean (3/3" "$SM/split.out" \
    && grep -q "^theorem drops_safe" "$SM/slot_map_none_for_a_split_cursor.cert/Drops.lean" \
    && grep -q "^-- not embedded: __nurl_fn.f: its graph has no slot map$" "$SM/slot_map_none_for_a_split_cursor.cert/Drops.lean" \
    && grep -q "^-- embedded: _nurl_main (fn2, graph 2)$" "$SM/slot_map_none_for_a_split_cursor.cert/Drops.lean" \
    && ! grep -q "drops_lowered" "$SM/slot_map_none_for_a_split_cursor.cert/Drops.lean"; then
    ok "Phase D: a cursor split at its assign: no slot map, no drops_lowered; main embeds beside it (AGORA-1127, AGORA-1263)"
else bad "Phase D: a split cursor's function has no slot map (certify rc $rc, verify rc $vrc)"; fi
# A graph with no map does not keep the others from embedding: `sum` beside
# the split cursor's `f` gets its record, `f`'s graph a map with no slot that
# no record reads, and still no `drops_lowered`. (AGORA-1259: `mk`, which
# hands its owned result over, is placed too.)
cp packages/nurl-cert/tests/slot_map_none_the_rest_embedded.nu "$SM/"
"$C" certify "$SM/slot_map_none_the_rest_embedded.nu" "${CA[@]}" > "$SM/rest.out" 2>&1; rc=$?
"$C" verify "$SM/slot_map_none_the_rest_embedded.cert" --formal "$ROOT/formal" > "$SM/rest_verify.out" 2>&1; vrc=$?
RD="$SM/slot_map_none_the_rest_embedded.cert/Drops.lean"
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "drops: Drops.lean (4/4" "$SM/rest.out" \
    && grep -q "embedded: 3/4 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$SM/rest.out" \
    && grep -q "^-- embedded: __nurl_fn.mk (fn0, graph 0)$" "$RD" \
    && grep -q "^-- embedded: _nurl_main (fn3, graph 3)$" "$RD" \
    && grep -q "^-- not embedded: __nurl_fn.f: its graph has no slot map$" "$RD" \
    && grep -q "^-- embedded: __nurl_fn.sum (fn2, graph 2)$" "$RD" \
    && grep -q "^  ⟨0, \[\]⟩,$" "$RD" \
    && grep -q "^theorem drops_embedded :$" "$RD" \
    && ! grep -q "drops_lowered" "$RD"; then
    ok "Phase D: a graph with no slot map is listed with its reason, the others still embed (AGORA-1127)"
else bad "Phase D: a graph with no slot map beside one that embeds (certify rc $rc, verify rc $vrc)"; fi
# `eat` takes a `sink` raw string. A record saying the parameter owns
# nothing would be one A2's call never makes true (D.Tie.startB, the break
# AGORA-1199 made), so tv wrote none. Since AGORA-1206 the parameter's slot is
# named (`slot_param_note`) and its arrival read as an owning parameter's of
# any other type: its value made in a register and moved into the slot
# (`new r; copy p r; off r`, D.Tie.FnEmb.k0), so the record's start is the
# call's. `eat` is placed in its graph, its release through
# `__nurl_rawstr_release` the scope end of its parameter.
cp tools/ncore/certify/raw_string_given_to_a_sink.nu "$SM/"
"$C" certify "$SM/raw_string_given_to_a_sink.nu" "${CA[@]}" > "$SM/eat.out" 2>&1; rc=$?
"$C" verify "$SM/raw_string_given_to_a_sink.cert" --formal "$ROOT/formal" > "$SM/eat_verify.out" 2>&1; vrc=$?
ED="$SM/raw_string_given_to_a_sink.cert/Drops.lean"
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "^theorem drops_safe :$" "$ED" \
    && grep -q "^-- embedded: __nurl_fn.eat (fn0, graph 0)$" "$ED" \
    && grep -q "k0 := 3 }" "$ED" && ! grep -q "not embedded" "$ED" \
    && grep -q "embedded: 2/2 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$SM/eat.out"; then
    ok "Phase D: a raw sink parameter arrives as an owning parameter does (new r; copy p r; off r); eat is placed (AGORA-1199, AGORA-1206)"
else bad "Phase D: raw_string_given_to_a_sink's eat (certify rc $rc, verify rc $vrc)"; grep -h "embedded" "$ED" "$SM/eat.out" 2>/dev/null | sed 's/^/        /'; fi

# (b3) AGORA-1127: each validated function's body placed in its graph.
# while_loop_summing's main (a loop, a branch and an exit) embeds: Drops.lean
# states its record, decides it (`emb0_ok`, one `decide +kernel`) and states
# what that gives (`drops_embedded`), against the term of Program.lean, which
# it imports. A record whose end, or whose loop head, is moved is refused by
# the kernel. vec_push_len's main binds its `vec_new` to a temporary no slot
# of the graph is tied to, so no emitted `new` can shadow it: it gets no
# claim, and Drops.lean says why.
EB="$TMP/progs/while_loop_summing/while_loop_summing.cert"; EW="$TMP/embed"; rm -rf "$EW"; mkdir -p "$EW"
if grep -q "embedded: 1/1 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/while_loop_summing/certify.out" \
    && grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$EB/Drops.lean" \
    && grep -q "^import Program$" "$EB/Drops.lean" && grep -q "^import D.EmbCert$" "$EB/Drops.lean" \
    && grep -q "^private theorem emb0_ok : emb0.ok P dropCFGs dropMaps 0 fn0 = true := by$" "$EB/Drops.lean" \
    && grep -q "^theorem drops_embedded :$" "$EB/Drops.lean" \
    && ( cd "$ROOT/formal" && lake env lean --root="$EB" -o "$EW/Program.olean" "$EB/Program.lean" > "$EW/p.log" 2>&1 \
        && LEAN_PATH="$EW" lake env lean "$EB/Drops.lean" > "$EW/d.log" 2>&1 ) \
    && grep -q "'Cert.drops_embedded' depends on axioms: \[propext, Quot.sound\]\|'Cert.drops_embedded' depends on axioms: \[propext, Classical.choice, Quot.sound\]" "$EW/d.log"; then
    ok "Phase D: while_loop_summing's main placed in its graph, Cert.drops_embedded on standard axioms (AGORA-1127)"
else bad "Phase D: while_loop_summing's embedding"; head -8 "$EW/d.log" 2>/dev/null; fi
# (a tamper proves it ran: the record says what it was changed from)
emb_tamper() {  # NAME FROM TO
    sed "s/$2/$3/" "$EB/Drops.lean" > "$EW/$1.lean"
    if grep -q "$2" "$EB/Drops.lean" && ! grep -q "$2" "$EW/$1.lean" \
        && ! ( cd "$ROOT/formal" && LEAN_PATH="$EW" lake env lean "$EW/$1.lean" > "$EW/$1.log" 2>&1 ) \
        && grep -q "error: Tactic \`decide\` proved that the proposition" "$EW/$1.log" \
        && grep -q "emb0.ok P dropCFGs dropMaps 0 fn0 = true" "$EW/$1.log" \
        && [ "$(grep -c 'error' "$EW/$1.log")" = 1 ]; then
        ok "Phase D tamper: an embedding's $1 moved is refused by the kernel (AGORA-1127)"
    else bad "Phase D tamper: an embedding's $1 moved"; head -8 "$EW/$1.log"; fi
}
emb_tamper end "C := (3, 0)" "C := (1, 0)"
emb_tamper loop_head ".while (1, 0)" ".while (3, 0)"
# (AGORA-1251) raw_strings_held_in_a_vec's main releases its scope's owners
# last bound first across kinds, as A2 does (the `Vec` of raw texts before
# the raw texts bound before it), and vec_at's raw text, which nurlc gates on
# the bit its callee publishes, is no owner: its body is placed in its graph
RS="$TMP/progs/raw_strings_held_in_a_vec/raw_strings_held_in_a_vec.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$RS" && ! grep -q "not embedded" "$RS" \
    && grep -q "^theorem drops_embedded :$" "$RS" \
    && grep -q "embedded: 1/1 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/raw_strings_held_in_a_vec/certify.out"; then
    ok "Phase D: raw_strings_held_in_a_vec's main, its owners released last bound first across kinds, is placed in its graph (AGORA-1251)"
else bad "Phase D: raw_strings_held_in_a_vec's main is placed in its graph (AGORA-1251)"; grep -h "embedded" "$RS" "$TMP/progs/raw_strings_held_in_a_vec/certify.out" 2>/dev/null | sed 's/^/        /'; fi
# (a function no record fits gets no embedding claim, and Drops.lean says
# why: vec_cleared_then_pushed's main, whose read of its Vec handed to a sink
# no emitted operation shadows)
RF="$TMP/progs/vec_cleared_then_pushed/vec_cleared_then_pushed.cert/Drops.lean"
if grep -q "^-- not embedded: _nurl_main: no positions: no emitted operations shadow " "$RF" \
    && ! grep -q "drops_embedded :" "$RF" \
    && grep -q "^import D.Rename$" "$RF" \
    && grep -q "embedded: 0/1 validated LLVM graphs have their function's body placed in them$" "$TMP/progs/vec_cleared_then_pushed/certify.out"; then
    ok "Phase D: a function that cannot embed gets no embedding claim, and Drops.lean says why (AGORA-1127)"
else bad "Phase D: vec_cleared_then_pushed's main has no embedding claim"; grep -h "embedded" "$RF" 2>/dev/null | sed 's/^/        /'; fi
# (AGORA-1280) pick declares its join before its value (`.letv 2 (.undef t)`,
# SK.letUndef: the owner registered, no value made) and hands the join back:
# tv moves a value a variable's slot holds into A2's result variable at the
# `ret` (`copy res v; off v`), so the body is placed in its graph
OD="$TMP/progs/owner_declared_before_its_value/owner_declared_before_its_value.cert/Drops.lean"
if grep -q "^-- embedded: __nurl_fn.pick (fn0, graph 0)$" "$OD" && ! grep -q "not embedded" "$OD" \
    && grep -q "(.undef " "$TMP/progs/owner_declared_before_its_value/owner_declared_before_its_value.cert/Program.lean" \
    && grep -q "embedded: 2/2 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/owner_declared_before_its_value/certify.out"; then
    ok "Phase D: a join declared before its value (SK.letUndef) and handed back is placed in its graph (AGORA-1280)"
else bad "Phase D: owner_declared_before_its_value's pick is placed in its graph (AGORA-1280)"; grep -h "embedded" "$OD" "$TMP/progs/owner_declared_before_its_value/certify.out" 2>/dev/null | sed 's/^/        /'; fi
# (AGORA-1243) A literal's raw text is its static text (`Rhs.slit`), as
# nurlc compiles it: an immutable binding of one is bound to the constant
# and freed by no one, and so is a literal handed to a view parameter.
# SK.ofStmt reads `.slit` as a lent binding (`Lend.slit`, `put x`), so every
# function of these programs is placed in its graph. Bound to a fresh
# buffer A2 frees (`.new .int`), as before, none of their mains was.
for p in raw_strings_literal_and_fresh:1 view_handed_to_a_raw_text_parameter:2 runtime_text_written_out:2 \
    runtime_texts_compared:2 struct_raw_text_field_given_owned_text:1; do
    n="${p%%:*}"; k="${p##*:}"; LD="$TMP/progs/$n/$n.cert/Drops.lean"
    if grep -q "^-- embedded: _nurl_main " "$LD" && grep -q "drops_embedded :" "$LD" && ! grep -q "not embedded" "$LD" \
        && grep -q "embedded: $k/$k validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/$n/certify.out" \
        && grep -q "(.slit \[\])" "$TMP/progs/$n/$n.cert/Program.lean"; then
        ok "Phase D: $n's literal raw text is its static text (.slit); every function is placed in its graph (AGORA-1243)"
    else bad "Phase D: $n's functions are placed in their graphs (AGORA-1243)"; grep -h "embedded" "$LD" "$TMP/progs/$n/certify.out" 2>/dev/null | sed 's/^/        /'; fi
done
# (AGORA-1242) chan_new's 4-letv desugaring (.new / .lit 0 / .pair / .lockNew)
# plus .chanSend / .chanRecv / .chanClose are read by SK.ofStmt (letChanNew,
# letChanSend, letChanRecv, letChanClose), so chan_int_sent_and_received's
# main is placed in its graph.
CI="$TMP/progs/chan_int_sent_and_received/chan_int_sent_and_received.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$CI" && grep -q "drops_embedded :" "$CI" \
    && grep -q "embedded: 1/1 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/chan_int_sent_and_received/certify.out"; then
    ok "Phase D: chan_int_sent_and_received's main (chan_new/send/recv/close) is placed in its graph (AGORA-1242)"
else bad "Phase D: chan_int_sent_and_received's main is placed in its graph"; grep -h "embedded" "$CI" 2>/dev/null | sed 's/^/        /'; fi
# (AGORA-1248) A call through a closure package (.callc x c j σ zs s) is read by
# SK.ofStmt (SK.callc), lowered on its interface σ (sig.params.tail over zs):
# each of these closure programs has every validated function placed in its graph.
# (AGORA-1874: the closures' own bodies among them, their captures lent: read by
# name, changed by name, or held by the environment)
for spec in "clo_called_in_a_loop:_nurl_main (fn1, graph 0):2/2" \
            "clo_changes_a_captured_vec:_nurl_main (fn1, graph 0):2/2" \
            "clo_no_captures_two_arguments:_nurl_main (fn1, graph 0):2/2" \
            "clo_number_capture_called:_nurl_main (fn1, graph 0):2/2" \
            "clo_string_captured_and_read_after:_nurl_main (fn1, graph 0):2/2" \
            "clo_two_captures_passed_to_a_function:__nurl_fn.twice (fn0, graph 0):3/3"; do
    cn="${spec%%:*}"; rest="${spec#*:}"; cfn="${rest%:*}"; ccount="${rest##*:}"
    CD="$TMP/progs/$cn/$cn.cert/Drops.lean"
    if grep -qF -- "-- embedded: $cfn" "$CD" && grep -q "drops_embedded :" "$CD" \
        && grep -q "embedded: $ccount validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/$cn/certify.out"; then
        ok "Phase D: $cn's call through a closure (.callc) is placed in its graph (AGORA-1248)"
    else bad "Phase D: $cn's call through a closure is placed in its graph"; grep -h "embedded" "$CD" 2>/dev/null | sed 's/^/        /'; fi
done
# (AGORA-1245) Destructor-bearing bindings (.letd x f r s with .pair/.pack/.inl/.inr/.var)
# are read by SK.ofStmt (letdMake, letdVar, scopeD), so both destructor certify
# programs have every validated function placed in its graph.
DV="$TMP/progs/destructor_reads_a_view_of_a_live_source/destructor_reads_a_view_of_a_live_source.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn1, graph 1)$" "$DV" && grep -q "drops_embedded :" "$DV" \
    && grep -q "embedded: 2/2 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/destructor_reads_a_view_of_a_live_source/certify.out"; then
    ok "Phase D: destructor_reads_a_view_of_a_live_source's main (.letd) is placed in its graph (AGORA-1245)"
else bad "Phase D: destructor_reads_a_view_of_a_live_source's main is placed in its graph"; grep -h "embedded" "$DV" 2>/dev/null | sed 's/^/        /'; fi
DE="$TMP/progs/destructor_frame_left_by_an_early_return/destructor_frame_left_by_an_early_return.cert/Drops.lean"
if grep -q "^-- embedded: __nurl_fn.pick (fn1, graph 1)$" "$DE" && grep -q "drops_embedded :" "$DE" \
    && grep -q "embedded: 3/3 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/destructor_frame_left_by_an_early_return/certify.out"; then
    ok "Phase D: destructor_frame_left_by_an_early_return's pick (.letd + early return) is placed in its graph (AGORA-1245)"
else bad "Phase D: destructor_frame_left_by_an_early_return's pick is placed in its graph"; grep -h "embedded" "$DE" 2>/dev/null | sed 's/^/        /'; fi
# (AGORA-1130) A push of an element that owns nothing (`SK.push`) runs no
# operation of the ideal lowering: vec_push_len's main, its `vec_new` bound
# where its value is made (AGORA-1190), is placed in its graph
VP="$TMP/progs/vec_push_len/vec_push_len.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$VP" && grep -q "drops_embedded :" "$VP" \
    && grep -q "embedded: 1/1 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/vec_push_len/certify.out"; then
    ok "Phase D: vec_push_len's main, its pushes read as SK.push, is placed in its graph (AGORA-1130)"
else bad "Phase D: vec_push_len's main is placed in its graph"; fi
# (AGORA-1196) An owner given another binding's value through a register
# (`= t a  = a b  = b t` in a loop): the graph loads the value into a
# register and copies the register on, the ideal lowering copies the
# binding. The shadow pairs the copies through the alias the load makes
# (`D.Tie.shadowAl`), each statement's chunk takes its own loads, and the
# loop's head promise settles: main is placed in its graph.
OR="$TMP/progs/owners_rotated_in_a_loop/owners_rotated_in_a_loop.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$OR" && grep -q "drops_embedded :" "$OR" \
    && grep -q "embedded: 1/1 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/owners_rotated_in_a_loop/certify.out"; then
    ok "Phase D: owners_rotated_in_a_loop's main, its owners moved through registers, is placed in its graph (AGORA-1196)"
else bad "Phase D: owners_rotated_in_a_loop's main is placed in its graph"; fi
# (AGORA-1196) A branch on a literal (`? T { … } {}`): the compiled code
# runs its first arm alone, with no branch in the graph. nurlc prints the
# condition `if T`, A2 has `.ite (.lit 1)`, and the arm A2 takes is placed
# from where the branch starts (`EmbE.iteL`): main is placed in its graph.
MB="$TMP/progs/moved_on_one_branch_only/moved_on_one_branch_only.cert"
if grep -q "^if T$" "$MB/Program.core" && grep -q "^-- embedded: _nurl_main (fn1, graph 1)$" "$MB/Drops.lean" \
    && grep -q "embedded: 2/2 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$TMP/progs/moved_on_one_branch_only/certify.out"; then
    ok "Phase D: moved_on_one_branch_only's main, its branch on a literal, is placed in its graph (AGORA-1196)"
else bad "Phase D: moved_on_one_branch_only's main is placed in its graph"; fi
# (AGORA-1130) A field read lends what the field holds (`SK.letLend`, as a
# view's binding): struct_fields_read's `sum` reads both fields of `p` and is
# placed in its graph
SF="$TMP/progs/struct_fields_read/struct_fields_read.cert/Drops.lean"
if grep -q "^-- embedded: __nurl_fn.sum (fn0, graph 0)$" "$SF" \
    && grep -q "^-- embedded: _nurl_main (fn1, graph 1)$" "$SF" && grep -q "drops_embedded :" "$SF"; then
    ok "Phase D: struct_fields_read's sum and main (heapless .pair), placed in their graphs (AGORA-1130, AGORA-1194)"
else bad "Phase D: struct_fields_read's sum and main are placed in their graphs"; grep "embedded" "$SF" | head -4; fi
# (AGORA-1194) Heapless compound value bindings (`.pair`, `.pack`, `.inl`,
# `.inr`, `SK.letMake`) with `own = false` on result and operands, and
# heapless owned return slots (`startB`): mk_add (`.pack` returning a closure
# with a number capture), pick (`.inl`/`.inr` returning `?i`), and
# string_grown_by_a_field_byte (`.pair` + `.fst` + `.edit`) are all placed
# in their graphs and checked by Lean's kernel.
MK="$TMP/progs/clo_returned_with_a_number_capture/clo_returned_with_a_number_capture.cert/Drops.lean"
PK="$TMP/progs/option_built_and_matched/option_built_and_matched.cert/Drops.lean"
FB="$TMP/progs/string_grown_by_a_field_byte/string_grown_by_a_field_byte.cert/Drops.lean"
if grep -q "^-- embedded: __nurl_fn.mk_add (fn1, graph 0)$" "$MK" && grep -q "drops_embedded :" "$MK" \
    && grep -q "^-- embedded: __nurl_fn.pick (fn0, graph 0)$" "$PK" && grep -q "drops_embedded :" "$PK" \
    && grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$FB" && grep -q "drops_embedded :" "$FB"; then
    ok "Phase D: heapless .pack (mk_add), .inl/.inr (pick) and .pair (string_grown_by_a_field_byte) placed (AGORA-1194)"
else bad "Phase D: heapless .pack/.inl/.inr/.pair placed (AGORA-1194)"; grep "embedded" "$MK" "$PK" "$FB" | head -8; fi
# (AGORA-1255) A call's owned result of a heapless type (an option or a
# struct of numbers) has no drop flag in the binary: its binding is lowered
# unflagged (`own x = false`, `SK.CallsHl`), and `mid_lowK` gives the value
# it owns at the call's end no block (`mid_end_ids_nil`, AGORA-1274).
# option_built_and_matched's main, which binds pick's `?i`, is placed. A
# record that takes an owned String result unflagged (its `own` without the
# call's result) is refused by the kernel.
if grep -q "^-- embedded: _nurl_main (fn1, graph 1)$" "$PK" && grep -q "drops_embedded :" "$PK"; then
    ok "Phase D: a heapless call result its binding takes unflagged is placed (option_built_and_matched's main, AGORA-1255)"
else bad "Phase D: a heapless call result taken unflagged (AGORA-1255)"; grep "embedded" "$PK" | head -4; fi
HU="$TMP/unflagged"; mkdir -p "$HU/mut"
cat > "$HU/s.nu" <<'EOF'
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from `hello` ) }

@ main → i {
    : String s ( mk 1 )
    ^ ( string_len s )
}
EOF
"$C" certify "$HU/s.nu" "${CA[@]}" > "$HU/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^-- embedded: _nurl_main (fn1, graph 1)$" "$HU/s.cert/Drops.lean" \
    && python3 - "$HU/s.cert/Drops.lean" "$HU/mut/Drops.lean" <<'EOF'
import re, sys
s = open(sys.argv[1]).read()
i = s.index("def emb1 : D.Tie.FnEmb :=")
m = re.compile(r"own := \[1, 2\]").search(s, i)
assert m and m.start() - i < 200
open(sys.argv[2], "w").write(s[:m.start()] + "own := [2]" + s[m.end():])
EOF
then
    ( cd "$ROOT/formal" && lake env lean --root="$HU/s.cert" -o "$HU/mut/Program.olean" "$HU/s.cert/Program.lean" > "$HU/mp.log" 2>&1 )
    if ( cd "$ROOT/formal" && LEAN_PATH="$HU/mut" lake env lean "$HU/mut/Drops.lean" > "$HU/md.log" 2>&1 ); then
        bad "Phase D: an owned String result taken unflagged is accepted"
    elif grep -q "Tactic \`decide\` proved that the proposition" "$HU/md.log"; then
        ok "Phase D: an owned String result taken unflagged is refused by the kernel (SK.CallsHl, AGORA-1255)"
    else bad "Phase D: an owned String result taken unflagged: not refused by the check"; head -5 "$HU/md.log"; fi
else bad "Phase D: the unflagged String mutant could not be made (certify rc $rc)"; grep "embedded" "$HU/out" | head -3; fi
# (AGORA-1130) A change of a `Vec`'s elements through a borrow (`SK.edit`:
# a push, a truncation or a set) revalues the owner's slot in place and runs
# no operation of the ideal lowering: string_grown_by_chars' main is placed
SG="$TMP/progs/string_grown_by_chars/string_grown_by_chars.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$SG" && grep -q "drops_embedded :" "$SG"; then
    ok "Phase D: string_grown_by_chars' main, its edits read as SK.edit, is placed in its graph (AGORA-1130)"
else bad "Phase D: string_grown_by_chars' main is placed in its graph"; grep "embedded" "$SG" | head -4; fi
# (AGORA-1196) A `vec_free` of an owning slot (`SK.free x r`) is the
# hand-over of a `sink` argument through the register the graph loads it
# into (`D.Tie.freeOps`), the register read off the graph (`fregs`). A call
# given the `Vec` after a borrow of it (`vec_len`) is placed too: the chunk
# before it stops short of the hand-over's load.
VF="$TMP/vecfree"; mkdir -p "$VF"
cat > "$VF/vfree.nu" <<'EOF3'
$ `stdlib/core/vec.nu`

@ eat ( Vec i ) v → i {
    : i n ( vec_len [i] v )
    ( vec_free [i] v )
    ^ n
}

@ count i k → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i j 0
    ~ < j k {
        ( vec_push [i] v j )
        = j + j 1
    }
    : i n ( vec_len [i] v )
    ( vec_free [i] v )
    ^ n
}

@ given i k → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i j 0
    ~ < j k {
        ( vec_push [i] v j )
        = j + j 1
    }
    : i n ( vec_len [i] v )
    : i m ( eat v )
    ^ + n m
}

@ main → i {
    ^ - + ( count 7 ) ( given 9 ) 25
}
EOF3
"$C" certify "$VF/vfree.nu" "${CA[@]}" > "$VF/certify.out" 2>&1; rc=$?
"$C" verify "$VF/vfree.cert" --formal "$ROOT/formal" > "$VF/verify.out" 2>&1; vrc=$?
VD="$VF/vfree.cert/Drops.lean"
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe proved" "$VF/certify.out" \
    && grep -q "(.free 3)" "$VF/vfree.cert/Program.lean" \
    && grep -q "^-- embedded: __nurl_fn.count " "$VD" && grep -q "^-- embedded: __nurl_fn.given " "$VD" \
    && grep -q "fregs := \[(3, [0-9]*)\]" "$VD" && grep -q "^theorem drops_embedded :$" "$VD"; then
    ok "Phase D: a vec_free, the hand-over of its block through a register, and a call given a Vec after a borrow of it are placed in their graphs (AGORA-1196)"
else bad "Phase D: vec_free and a call after a borrow placed (certify rc $rc, verify rc $vrc)"; grep "embedded" "$VD" "$VF/certify.out" | head -6; fi
# (AGORA-1130) An element read (`vec_at`: `SK.letLend` of `.at`, out of
# range a panic, which no run that ends normally takes) is lent:
# vec_elements_read_between_pushes' main is placed in its graph
SA="$TMP/progs/vec_elements_read_between_pushes/vec_elements_read_between_pushes.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$SA" && grep -q "drops_embedded :" "$SA"; then
    ok "Phase D: vec_elements_read_between_pushes' main, its element reads lent, is placed in its graph (AGORA-1130)"
else bad "Phase D: vec_elements_read_between_pushes' main is placed in its graph"; grep "embedded" "$SA" | head -4; fi
# An early return: the compiler gives each return its own block, and the
# function's exits land in different ones, each with the same operations
# left and no successor. The body ends at them alike (`D.Tie.AtEq`), so fib
# and main are placed, an exit landing at the other block recorded as
# `.exitAt` (AGORA-1130)
SE="$TMP/progs/int_recursion_early_return/int_recursion_early_return.cert/Drops.lean"
if grep -q "^-- embedded: __nurl_fn.fib (fn0, graph 0)$" "$SE" && grep -q "^-- embedded: _nurl_main (fn1, graph 1)$" "$SE" \
    && grep -q "(.exitAt \[\] (" "$SE" && grep -q "drops_embedded :" "$SE"; then
    ok "Phase D: int_recursion_early_return's fib and main, their exits landing in different return blocks, are placed (AGORA-1130)"
else bad "Phase D: int_recursion_early_return's fib and main are placed"; grep "embedded" "$SE" | head -4; fi
# A bounds check nurlc makes inside a call (`vec_put`'s index, panicking past
# the end) has no branch in the graph: A2's `.ite c a .panic` places its
# first arm from where the branch starts (`EmbE.iteP`, AGORA-1130)
SP="$TMP/progs/vec_numbers_stored_by_index/vec_numbers_stored_by_index.cert/Drops.lean"
if grep -q "^-- embedded: _nurl_main (fn0, graph 0)$" "$SP" && grep -q "(.iteP (" "$SP" && grep -q "drops_embedded :" "$SP"; then
    ok "Phase D: vec_numbers_stored_by_index's main, its index write's bounds check a branch the graph does not make, is placed (AGORA-1130)"
else bad "Phase D: vec_numbers_stored_by_index's main is placed"; grep "embedded" "$SP" | head -4; fi
# A call's argument passed with no copy gets a register no slot of the graph
# is; it is a register all the same (`R`), as `SK.Calls` asks of each call's
# (`SK.callsB` in `FnEmb.ok`): fib's two calls, registers 14 and 15 (AGORA-1100)
if grep -q "regs := \[(10, \[14\]), (7, \[15\])\]" "$SE" && grep -q "R := D.Tie.ofMask (nat_lit 0xc000) }" "$SE"; then
    ok "Phase D: int_recursion_early_return's fib lists its calls' registers among its registers (AGORA-1100)"
else bad "Phase D: fib's calls' registers are registers"; grep "R := " "$SE" | head -4; fi
# A binding to a view (`slice_from_vec`) is read like an expression's
# (`SK.letLend`): vlen's body is read past it, and vlen is placed as a call
# runs it: its `in` parameter's scope (`SK.rbind`) is entered past the
# graph's arrival prelude (`lent 0`, so `k0 := 1`). slice_of_str is a
# proved primitive (AGORA-1187: B.slice_of_str_refines, no stub ahead of the
# program's own): each graph is paired with its own function's term,
# numbered as Program.lean numbers it, and llen's literal, handed to
# slice_of_str, is its static text (`.slit`, a lent binding, AGORA-1243),
# viewed: llen is placed. klen's literal, handed to a `sink`, is a buffer of the call's
# own, which nurlc copies (`__nurl_sinkstr`) into a register: nurlc names it
# (`; nurl.slot %rN ^<arg> <line>`, AGORA-1250), its `new` is the copy's
# slot, read and copied into the argument handed over, and klen is placed.
# Without those notes it is bound to a new value no slot makes, no emitted
# `new` can shadow its ideal one, and the pass before the body is read rules
# it out (the run with a nurlc that drops them). keep, its raw `sink` parameter
# arriving as an owning parameter does (AGORA-1206), is placed. tlen's raw text
# (`nurl_str_int`) is released through `__nurl_rawstr_release`, and tlen is
# placed (AGORA-1206).
# main's `vec_new` is bound where its value is made (AGORA-1190), and main
# is placed in its graph.
EV="$TMP/embview"; rm -rf "$EV"; mkdir -p "$EV"
cat > "$EV/view_len.nu" <<'EOF'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ vlen ( Vec i ) v → i {
    : ( Slice i ) s ( slice_from_vec [i] v )
    ^ ( slice_len [i] s )
}

@ llen → i {
    : ( Slice u ) s ( slice_of_str `abc` )
    ^ ( slice_len [u] s )
}

@ tlen → i {
    : s d ( nurl_str_int 42 )
    ^ ( nurl_str_len d )
}

@ keep sink s x → i { ^ ( nurl_str_len x ) }

@ klen → i { ^ ( keep `abc` ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ^ + + + ( vlen v ) ( llen ) ( tlen ) ( klen )
}
EOF
"$C" certify "$EV/view_len.nu" "${CA[@]}" > "$EV/certify.out" 2>&1; rc=$?
"$C" verify "$EV/view_len.cert" --formal "$ROOT/formal" > "$EV/verify.out" 2>&1; vrc=$?
ED="$EV/view_len.cert/Drops.lean"
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "embedded: 6/6 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$EV/certify.out" \
    && grep -q "(.letv 2 (.view 0) " "$EV/view_len.cert/Program.lean" \
    && grep -q "^-- embedded: __nurl_fn.vlen (fn0, graph 0)$" "$ED" \
    && grep -q "R := \[\], k0 := 1 }" "$ED" \
    && grep -q "^-- embedded: __nurl_fn.llen (fn1, graph 1)$" "$ED" \
    && grep -q "^-- embedded: __nurl_fn.tlen (fn2, graph 2)$" "$ED" \
    && grep -q "^-- embedded: __nurl_fn.keep (fn3, graph 3)$" "$ED" \
    && grep -q "^-- embedded: __nurl_fn.klen (fn4, graph 4)$" "$ED" \
    && grep -q "^-- embedded: _nurl_main (fn5, graph 5)$" "$ED" \
    && ! grep -q "SK.ofStmt does not read" "$ED"; then
    ok "Phase D: vlen, its view binding read and its in parameter entered past the prelude, is placed; llen's literal, its static text, is placed; klen's literal, copied for its sink, is placed; tlen's raw text, released through __nurl_rawstr_release, and main are placed (AGORA-1127, AGORA-1130, AGORA-1187, AGORA-1206, AGORA-1243, AGORA-1250)"
else bad "Phase D: view binding, stub and sink copy (certify rc $rc, verify rc $vrc)"; grep "embedded" "$ED" "$EV/certify.out"; fi
# The same program through a nurlc whose sink copies are not named: klen's
# copy is a new value no slot makes, ruled out before the body is read.
printf '#!/bin/sh\n"%s" "$@" | grep -v %s\n' "$NURLC" "'^  ; nurl.slot %r[0-9]* \\^'" > "$EV/nurlc_unnamed"
chmod +x "$EV/nurlc_unnamed"; mkdir -p "$EV/un"; cp "$EV/view_len.nu" "$EV/un/"
"$C" certify "$EV/un/view_len.nu" --nurlc "$EV/nurlc_unnamed" --formal "$ROOT/formal" > "$EV/un/certify.out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "embedded: 5/6 validated LLVM graphs" "$EV/un/certify.out" \
    && grep -q "^-- not embedded: __nurl_fn.klen: variable 1 is bound to a new value no slot of the graph makes$" "$EV/un/view_len.cert/Drops.lean"; then
    ok "Phase D: a sink copy nurlc does not name is a new value no slot makes, ruled out before the body is read (AGORA-1250)"
else bad "Phase D: unnamed sink copy (certify rc $rc)"; grep "embedded" "$EV/un/certify.out" "$EV/un/view_len.cert/Drops.lean" 2>/dev/null; fi
# The certify programs that bind a closure a function returns: the
# binding's env is an owned value of the graph, made by the call and
# released under the owner slot, and every graph embeds (AGORA-1261).
for n in clo_returned_with_a_number_capture clo_returned_owning_a_vec_capture; do
    if grep -q "embedded: \([0-9]*\)/\1 validated LLVM graphs" "$TMP/progs/$n/certify.out" \
        && ! grep -q "not embedded" "$TMP/progs/$n/$n.cert/Drops.lean" \
        && grep -q "^  ⟨[0-9]*, \[⟨\[.off 0, .new 1, .copy 0 1, .off 1, " "$TMP/progs/$n/$n.cert/Drops.lean"; then
        ok "Phase D: $n, its closure's env released under the owner slot, embeds every graph (AGORA-1261)"
    else bad "Phase D: $n embeds every graph"; grep "embedded" "$TMP/progs/$n/certify.out" "$TMP/progs/$n/$n.cert/Drops.lean" 2>/dev/null; fi
done
# The certify programs whose literal or view is copied for a sink: every
# graph embeds (AGORA-1250).
for n in view_copied_to_a_sink literal_copied_to_a_sink_then_read; do
    if grep -q "embedded: \([0-9]*\)/\1 validated LLVM graphs" "$TMP/progs/$n/certify.out" \
        && ! grep -q "not embedded" "$TMP/progs/$n/$n.cert/Drops.lean"; then
        ok "Phase D: $n, its copy for the sink named by nurlc, embeds every graph (AGORA-1250)"
    else bad "Phase D: $n embeds every graph"; grep "embedded" "$TMP/progs/$n/certify.out" "$TMP/progs/$n/$n.cert/Drops.lean" 2>/dev/null; fi
done
# (AGORA-1259) A function returning an owned value it made: the binary's
# `ret` hands the result over (`sink RES`, then `off`s of it and of a
# register), past where the body ends. tv moves the returned value into
# RES as the assignment does (`copy RES w; off w`), keyed to the term's
# result variable, and tv_embed places that move in the assignment's chunk,
# so the result's slot does not differ where the body ends, then states
# the hand-over (`FnEmb.fin`, `D.Tie.finB`, AGORA-1271). mk is placed; a
# record whose hand-over sinks a register instead of the result is
# refused by the kernel (`handB`). string_push_char's place argument is read
# once, when the call runs (AGORA-1902): one `off` for its register.
HO="$TMP/handover"; mkdir -p "$HO/mut"
cat > "$HO/mk.nu" <<'EOF'
$ `stdlib/core/string.nu`

@ mk i k → String {
    : String w ( string_from `hello` )
    ( string_push_char w 33 )
    ^ w
}

@ main → i {
    : String s ( mk 1 )
    ^ ( string_len s )
}
EOF
"$C" certify "$HO/mk.nu" "${CA[@]}" > "$HO/certify.out" 2>&1; rc=$?
"$C" verify "$HO/mk.cert" --formal "$ROOT/formal" > "$HO/verify.out" 2>&1; vrc=$?
HD="$HO/mk.cert/Drops.lean"
if [ "$rc" = 0 ] && [ "$vrc" = 0 ] && grep -q "embedded: 2/2 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$HO/certify.out" \
    && grep -q "^-- embedded: __nurl_fn.mk (fn0, graph 0)$" "$HD" \
    && grep -q "^    fin := some (\[.sink 1, .off 7, .off 1\], (0, 10)) }$" "$HD"; then
    ok "Phase D: a function returning an owned value it made is placed, its hand-over to the caller stated (FnEmb.fin, AGORA-1259)"
else bad "Phase D: an owned result handed over (certify rc $rc, verify rc $vrc)"; grep "embedded\|fin :=" "$HO/certify.out" "$HD" 2>/dev/null | head -5; fi
if [ -f "$HD" ] && sed 's/^    fin := some (\[.sink 1, .off 7, .off 1\], (0, 10)) }$/    fin := some ([.sink 7, .off 1, .off 7], (0, 10)) }/' "$HD" > "$HO/mut/Drops.lean" \
    && grep -q "fin := some (\[.sink 7" "$HO/mut/Drops.lean"; then
    ( cd "$ROOT/formal" && lake env lean --root="$HO/mk.cert" -o "$HO/mut/Program.olean" "$HO/mk.cert/Program.lean" > "$HO/mp.log" 2>&1 )
    if ( cd "$ROOT/formal" && LEAN_PATH="$HO/mut" lake env lean "$HO/mut/Drops.lean" > "$HO/md.log" 2>&1 ); then
        bad "Phase D: a hand-over that sinks a register instead of the result is accepted"
    elif grep -q "Tactic \`decide\` proved that the proposition" "$HO/md.log"; then
        ok "Phase D: a hand-over that sinks a register instead of the result is refused by the kernel (handB, AGORA-1259)"
    else bad "Phase D: the wrong hand-over: not refused by the check"; head -5 "$HO/md.log"; fi
else bad "Phase D: the wrong hand-over could not be made"; fi
# (AGORA-1259, review of github#2863) The same result in an assumed function
# (`unsafe`, a stub of no variables): its slots are numbered fresh from 0,
# the result's among them, never the term's result variable, which a fresh
# number would meet (`D.Lowers`, maps_ok). Three slots: vec_push's place
# argument is read once, when the call runs (AGORA-1902).
cat > "$HO/umk.nu" <<'EOF'
$ `stdlib/core/vec.nu`

unsafe @ mk → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    ^ v
}

@ main → i {
    : ( Vec i ) v ( mk )
    ^ ( vec_len [i] v )
}
EOF
"$C" certify "$HO/umk.nu" "${CA[@]}" > "$HO/ucertify.out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^  drops: Drops.lean (2/2 own functions proved-path-model)$" "$HO/ucertify.out" \
    && grep -q "^  ⟨0, \[0, 1, 2\]⟩,$" "$HO/umk.cert/Drops.lean"; then
    ok "Phase D: an assumed function's result slot is numbered fresh, its slot map lowers (AGORA-1259)"
else bad "Phase D: an assumed function returning an owned value (certify rc $rc)"; grep "drops\|error" "$HO/ucertify.out" | head -5; fi
# A division's graph branches twice into a block that panics (by zero, and
# the least value by -1), which the body's straight line never takes: the
# search goes on into the one successor a returning block is reachable
# from, so quot embeds. Its end moved into the division-by-zero block, or
# its binding into the overflow block, is refused by the kernel.
cat > "$EV/quot.nu" <<'EOF'
@ quot i a i b → i {
    ^ / a b
}

@ main → i {
    ^ ( quot 7 2 )
}
EOF
"$C" certify "$EV/quot.nu" "${CA[@]}" > "$EV/q_certify.out" 2>&1; rc=$?
EQ="$EV/quot.cert"
if [ "$rc" = 0 ] && grep -q "embedded: 2/2 validated LLVM graphs have their function's body placed in them (Cert.drops_embedded)$" "$EV/q_certify.out" \
    && grep -q "^  ⟨0, \[⟨\[\], \[1, 2\], false⟩, ⟨\[\], \[\], false⟩, ⟨\[\], \[3, 4\], false⟩, ⟨\[\], \[\], false⟩, ⟨\[\], \[\], true⟩\]" "$EQ/Drops.lean" \
    && grep -q "^-- embedded: __nurl_fn.quot (fn0, graph 0)$" "$EQ/Drops.lean" \
    && grep -q "C := (4, 0)" "$EQ/Drops.lean" \
    && ( cd "$ROOT/formal" && lake env lean --root="$EQ" -o "$EV/Program.olean" "$EQ/Program.lean" > "$EV/qp.log" 2>&1 ) \
    && ( cd "$ROOT/formal" && LEAN_PATH="$EV" lake env lean "$EQ/Drops.lean" > "$EV/qd.log" 2>&1 ) \
    && grep -q "'Cert.drops_embedded' depends on axioms: \[propext, Quot.sound\]\|'Cert.drops_embedded' depends on axioms: \[propext, Classical.choice, Quot.sound\]" "$EV/qd.log"; then
    ok "Phase D: a body's straight line goes on past a division's panic branches (AGORA-1127)"
else bad "Phase D: quot's embedding past its panic branches (certify rc $rc)"; grep "embedded" "$EQ/Drops.lean" "$EV/q_certify.out"; head -5 "$EV/qd.log" 2>/dev/null; fi
quot_tamper() {  # NAME FROM TO
    sed "s/$2/$3/" "$EQ/Drops.lean" > "$EV/$1.lean"
    if grep -q "$2" "$EQ/Drops.lean" && ! grep -q "$2" "$EV/$1.lean" \
        && ! ( cd "$ROOT/formal" && LEAN_PATH="$EV" lake env lean "$EV/$1.lean" > "$EV/$1.log" 2>&1 ) \
        && grep -q "error: Tactic \`decide\` proved that the proposition" "$EV/$1.log" \
        && grep -q "emb0.ok P dropCFGs dropMaps 0 fn0 = true" "$EV/$1.log" \
        && [ "$(grep -c 'error' "$EV/$1.log")" = 1 ]; then
        ok "Phase D tamper: quot's $1 is refused by the kernel (AGORA-1127)"
    else bad "Phase D tamper: quot's $1"; head -8 "$EV/$1.log"; fi
}
quot_tamper end_in_the_panic_block "C := (4, 0)" "C := (1, 0)"
quot_tamper binding_in_the_overflow_block ".bind \[\] (4, 0)" ".bind [] (3, 0)"

# (c) Phase D tamper cases on vec_push_len.cert
D_SRC="$TMP/progs/vec_push_len/vec_push_len.cert"
dfresh() { rm -rf "$P/w"; cp -r "$D_SRC" "$P/w"; }
dfresh; rm "$P/w/Drops.lean"
expect_fail "Phase D tamper: Drops.lean deleted" "Drops.lean is there"
dfresh; sed -i 's/D.checkCFGs/D.checkCFGs/' "$P/w/Drops.lean"; printf '\n-- tampered\n' >> "$P/w/Drops.lean"; rehash drops_lean "$P/w/Drops.lean"
expect_fail "Phase D tamper: Drops.lean edited with hash updated" "Drops.lean is what the Phase D extractor makes of Program.ll"
dfresh; rm -f "$TMP/pwned_d"; printf '\n#eval IO.FS.writeFile "%s" "ran"\n' "$TMP/pwned_d" >> "$P/w/Drops.lean"; rehash drops_lean "$P/w/Drops.lean"
expect_fail "Phase D tamper: #eval planted in Drops.lean refused before Lean runs" "Lean proves Cert.drops_safe (Drops.lean): not run"
if [ -e "$TMP/pwned_d" ]; then bad "Phase D tamper: #eval in Drops.lean never ran"; else ok "Phase D tamper: #eval in Drops.lean never ran"; fi
dfresh; sed -i '0,/call void @__dropif_Vec__i64/s//; removed drop/' "$P/w/Program.ll"; rehash llvm_ir "$P/w/Program.ll"
expect_fail "Phase D tamper: drop removed from Program.ll with hash updated" "Drops.lean is what the Phase D extractor makes of Program.ll"
dfresh; sed -i 's/call void @__dropif_Vec__i64.*/&\n  &/' "$P/w/Program.ll"; rehash llvm_ir "$P/w/Program.ll"
expect_fail "Phase D tamper: double drop seeded in Program.ll with hash updated" "Program.ll has no drop mismatches"
dfresh; edit_manifest 'm["coverage"]["functions"][0]["binary"] = "validated"'
expect_fail "Phase D tamper: coverage.functions[0].binary edited" "coverage.functions binary statuses match Phase D extraction"
dfresh; edit_manifest 'm["claims"][0]["binary_status"] = "unsupported"'
expect_fail "Phase D tamper: claims[0].binary_status edited" "M claims binary_status and effective_status match Phase D"
# (AGORA-1127) A binder past the term's variables in an embedded function's
# body, Program.lean's hash updated: a record would write its sets as masks
# of a hex digit per 4 numbers, 2.5e11 of them for 10^12. The extractor
# refuses the body before any set is made (`variable … is past the term's
# nvars`), so Drops.lean is not the bundle's: verify fails there, quickly
# and within 4 GB of address space (it aborted on the allocation before).
rm -rf "$P/w"; cp -r "$TMP/progs/while_loop_summing/while_loop_summing.cert" "$P/w"
sed -i '0,/\.letv 1 (\.expr \.any)/s//.letv 1000000000000 (.expr .any)/' "$P/w/Program.lean"; rehash program_lean "$P/w/Program.lean"
grep -q "letv 1000000000000 " "$P/w/Program.lean" || bad "the huge binder is in while_loop_summing's Program.lean"
hb_s=$(date +%s)
hb_out="$( ulimit -v 4000000; timeout 120 "$C" verify "$P/w" --formal "$ROOT/formal" 2>&1 )"; hb_rc=$?
hb_t=$(( $(date +%s) - hb_s ))
if [ "$hb_rc" = 1 ] && [ "$hb_t" -le 30 ] \
    && printf '%s\n' "$hb_out" | grep -q "FAIL  Drops.lean is what the Phase D extractor makes of Program.ll"; then
    ok "Phase D tamper: a binder of 10^12 in an embedded body is refused before a set is made (${hb_t} s)"
else bad "Phase D tamper: a binder of 10^12 in an embedded body (verify rc $hb_rc, ${hb_t} s)"; printf '%s\n' "$hb_out" | grep -v "^  ok" | head -5 | sed 's/^/        /'; fi
# (c2) AGORA-1082: a long `dropCFGs` literal carries the bound Lean's
# elaborator needs for it, on the definition alone (`set_option … in`:
# 4 × the literal's commas + 512, past 2000 commas); a short one carries
# none. The extractor writes the line, so verify makes it again from
# Program.ll and a bundle with another bound, or without it, is refused
# before Lean runs.
J_SRC="$TMP/progs/joins_each_freeing_a_different_vec/joins_each_freeing_a_different_vec.cert"
jline="$(sed -n 5p "$J_SRC/Drops.lean")"
jcommas="$(sed -n '/^private \(noncomputable \)\?def dropCFGs/,/^]$/p' "$J_SRC/Drops.lean" | sed '1d;$d' | tr -cd ',' | wc -c)"
if [ "$jcommas" -gt 2000 ] && [ "$jline" = "set_option maxRecDepth $((4 * jcommas + 512)) in" ] \
    && ! grep -q 'maxRecDepth' "$D_SRC/Drops.lean"; then
    ok "Phase D: a long dropCFGs literal has its bound on the definition, a short one none"
else bad "Phase D: a long dropCFGs literal's bound (line 5: $jline; commas: $jcommas)"; fi
jfresh() { rm -rf "$P/w"; cp -r "$J_SRC" "$P/w"; }
jfresh; sed -i "5s/.*/set_option maxRecDepth $((4 * jcommas + 513)) in/" "$P/w/Drops.lean"; rehash drops_lean "$P/w/Drops.lean"
expect_fail "Phase D tamper: a long literal's bound changed" "Drops.lean is what the Phase D extractor makes of Program.ll"
jfresh; sed -i "5d" "$P/w/Drops.lean"; rehash drops_lean "$P/w/Drops.lean"
expect_fail "Phase D tamper: a long literal's bound dropped" "Drops.lean is what the Phase D extractor makes of Program.ll"
dfresh; edit_manifest 'm["ledger"] = [r for r in m["ledger"] if r["id"] != "llvm-path-extractor"]'
expect_fail "Phase D tamper: llvm-path-extractor row dropped from ledger" "the trust ledger is the one certify writes"
# a row's status is the status of the function it names: rows' names swapped
dfresh; edit_manifest 'f = m["coverage"]["functions"]
if len(f) > 1: f[0]["name"], f[1]["name"] = f[1]["name"], f[0]["name"]
else: f[0]["name"] = f[0]["name"] + "_other"'
expect_fail "Phase D tamper: coverage.functions rows' names swapped" "coverage.functions binary statuses match Phase D extraction"

# (d) B.bind end-to-end via nurl.sh --certify and verify --binary (Linux/macOS)
BB_MANIFEST=""
# the object is bound by a clang build (the zig backend, a --debug, coverage
# or sanitizer build carry no hashes.object): the cases run with clang
# (a configured $CLANG first, as nurl.sh takes it, then nurl.sh's names)
BB_CLANG=""
for c in ${CLANG:-} clang clang-23 clang-22 clang-21 clang-20 clang-19 clang-18 clang-17 clang-16 clang-15 clang-14; do
    command -v "$c" > /dev/null 2>&1 && { BB_CLANG="$c"; break; }
done
if [ "$WIN" = 1 ]; then
    echo "  SKIP  B.bind via nurl.sh --certify (Unix driver only)"
elif [ -z "$BB_CLANG" ]; then
    echo "  SKIP  B.bind via nurl.sh --certify (no clang: the object is bound by a clang build)"
else
    BB="$TMP/bbind"; mkdir -p "$BB"
    cp tools/ncore/certify/vec_push_len.nu "$BB/vpl.nu"
    if NURL_ZIG=/nonexistent CLANG="$BB_CLANG" NURL_CERT="$C" "$ROOT/nurl.sh" --certify "$BB/vpl.nu" "$BB/vpl" > "$BB/build.log" 2>&1 \
        && "$C" verify "$BB/vpl.cert" --binary "$BB/vpl" --formal "$ROOT/formal" > "$BB/verify.log" 2>&1 \
        && grep -q "ok    B.bind: re-compiling Program.ll reproduces hashes.object byte for byte" "$BB/verify.log" \
        && grep -q '"object":' "$BB/vpl.cert/manifest.json" \
        && grep -q '"build":' "$BB/vpl.cert/manifest.json"; then
        ok "B.bind: nurl.sh --certify + verify --binary reproduces hashes.object byte for byte"
        BB_MANIFEST="$BB/vpl.cert/manifest.json"
    else
        bad "B.bind: nurl.sh --certify + verify --binary"
        cat "$BB/build.log" "$BB/verify.log" 2>/dev/null | tail -15
    fi
    if [ -n "$BB_MANIFEST" ]; then
        rm -rf "$P/w"; cp -r "$BB/vpl.cert" "$P/w"
        edit_manifest 'm["hashes"]["object"] = "0" * 64'
        expect_fail "B.bind tamper: hashes.object altered" "B.bind: re-compiling Program.ll reproduces hashes.object" --binary "$BB/vpl"
        rm -rf "$P/w"; cp -r "$BB/vpl.cert" "$P/w"
        edit_manifest 'm["build"]["cc"] = "/usr/bin/clang"'
        expect_fail "B.bind tamper: non-portable build.cc refused" "the bundle names no machine's paths"
        # The compiler and its switches are the bundle's: verify runs only a
        # clang with the switches nurl.sh records, never another program.
        rm -rf "$P/w"; cp -r "$BB/vpl.cert" "$P/w"; rm -f "$TMP/bind_ran"
        edit_manifest "m['build']['cc'] = 'sh'; m['build']['flags'] = ['-c', 'touch $TMP/bind_ran']"
        expect_fail "B.bind tamper: build.cc another program, not run" "build.cc is not a clang verify replays" --binary "$BB/vpl"
        if [ -e "$TMP/bind_ran" ]; then bad "B.bind tamper: verify ran the bundle's build.cc"; else ok "B.bind tamper: the bundle's build.cc did not run"; fi
        rm -rf "$P/w"; cp -r "$BB/vpl.cert" "$P/w"
        edit_manifest 'm["build"]["flags"] = m["build"]["flags"] + ["-fplugin=x.so"]'
        expect_fail "B.bind tamper: a switch verify does not replay" "build.flags has a switch verify does not replay" --binary "$BB/vpl"
        rm -rf "$P/w"; cp -r "$BB/vpl.cert" "$P/w"
        edit_manifest 'm["build"]["flags"] = m["build"]["flags"] + ["-Xclang", "-load"]'
        expect_fail "B.bind tamper: -Xclang with another switch" "build.flags has a switch verify does not replay" --binary "$BB/vpl"
        # a changed Program.ll is not compiled at all: the replay only runs on
        # a bundle that passed every earlier check
        # a target switch (nurl.sh's on a host that is not x86-64): certify
        # compiles with it, so the IR it binds is the build's on every host
        "$ROOT/build/nurlc" --no-cpu-dispatch --slot-names "$BB/vpl.nu" > "$BB/ncd.ll"
        BFL="$(python3 -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["build"]["flags"]))' "$BB_MANIFEST")"
        BCC="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["build"]["cc"])' "$BB_MANIFEST")"
        # shellcheck disable=SC2086
        "$BCC" $BFL -c -x ir - -o "$BB/ncd.o" < "$BB/ncd.ll"
        if "$C" certify "$BB/vpl.nu" --binary "$BB/ncd.o" --llvm-ir "$BB/ncd.ll" --obj "$BB/ncd.o" --cc "$BCC" --cc-flags "$BFL" \
               --nurlc-target no-cpu-dispatch --out "$BB/ncd.cert" --nurlc "$ROOT/build/nurlc" > "$BB/ncd.log" 2>&1 \
            && grep -q '"--no-cpu-dispatch"' "$BB/ncd.cert/manifest.json" \
            && "$C" verify "$BB/ncd.cert" --binary "$BB/ncd.o" --formal "$ROOT/formal" > "$BB/ncdv.log" 2>&1 \
            && grep -q "ok    B.bind: re-compiling Program.ll reproduces hashes.object byte for byte" "$BB/ncdv.log"; then
            ok "B.bind with a target switch (--nurlc-target no-cpu-dispatch): bound and reproduced"
        else
            bad "B.bind with a target switch (--nurlc-target no-cpu-dispatch)"; tail -8 "$BB/ncd.log" "$BB/ncdv.log" 2>/dev/null
        fi
        # without the switch, certify's IR is not the build's: refused
        if "$C" certify "$BB/vpl.nu" --binary "$BB/ncd.o" --llvm-ir "$BB/ncd.ll" --obj "$BB/ncd.o" --cc "$BCC" --cc-flags "$BFL" \
               --out "$BB/ncd2.cert" --nurlc "$ROOT/build/nurlc" > "$BB/ncd2.log" 2>&1; then
            bad "B.bind: IR built with a target switch bound without it"
        elif grep -q "differs from nurlc's output" "$BB/ncd2.log"; then ok "B.bind: IR built with a target switch is refused without it"
        else bad "B.bind: IR built with a target switch is refused without it"; tail -5 "$BB/ncd2.log"; fi
        rm -rf "$P/w"; cp -r "$BB/vpl.cert" "$P/w"; printf '\n; changed\n' >> "$P/w/Program.ll"
        expect_fail "B.bind tamper: Program.ll changed, not replayed" "B.bind: re-compiling Program.ll reproduces hashes.object byte for byte: not replayed" --binary "$BB/vpl"
    fi
fi

echo "== 3i. code the binary runs that the term's entry does not (AGORA-1068)"
# A global's initialiser runs before `main`, a type's own hook runs where
# codegen copies or shares a value, and an `unsafe` function is raw memory
# the model does not describe: none of them may end as `proved` in a
# certificate that says nothing of them. (AGORA-1639: the first is the
# term's: A3.6's declarations, made in order before `main`.)
RB="$TMP/runs_before"; mkdir -p "$RB"
cat > "$RB/init.nu" <<'EOF3'
$ `stdlib/std/channel.nu`

@ boot → ( Channel i ) {
    ( nurl_println `runs before main` )
    ^ ( chan_new [i] )
}

: ( Channel i ) g_ch ( boot )

@ main → i { ^ 0 }
EOF3
"$C" certify "$RB/init.nu" "${CA[@]}" --out "$RB/init.cert" > "$RB/init.out" 2>&1; irc=$?
"$NURLC" --emit-core "$RB/init.nu" > "$RB/init.core" 2>/dev/null
"$C" verify "$RB/init.cert" --formal "$ROOT/formal" > "$RB/init.vout" 2>&1; vrc=$?
if [ "$irc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe proved" "$RB/init.out" && grep -q "M.leak proved" "$RB/init.out" && grep -q "term: Cert.elab" "$RB/init.out" \
    && grep -q "^init${T}g_ch${T}boot${T}" "$RB/init.core" \
    && grep -q '^def globals : List (Nat × Ty) := \[(0, (.lk (.prod (.vec .int) .int)))\]$' "$RB/init.cert/Program.lean" \
    && grep -q "but what its module globals hold" "$RB/init.cert/manifest.json" \
    && grep -q '"enc-globals"' "$RB/init.cert/manifest.json"; then
    ok "a global set at start by a function: the term declares it with what makes it, the kernel builds that term itself, and the leak claim says what the global keeps (AGORA-1639)"
else bad "a global set at start by a function (AGORA-1639, rc=$irc, verify $vrc)"; head -5 "$RB/init.out" "$RB/init.vout"; fi
# (AGORA-1752) A global that is a number, a `FiberLocal`'s key, owns nothing: a
# function of the term's own calls what makes it and hands back a lock over it.
# Three globals, the one between them a Mutex, made in the binary's order, and
# read by `main`: the number from nowhere.
cat > "$RB/numinit.nu" <<'EOF3'
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/thread.nu`

: Num { i n }

@ key → ( FiberLocal Num ) { ^ ( fiber_local_new [Num] ) }

@ gate → Mutex { ^ ( mutex_new ) }

: ( FiberLocal Num ) g_n ( key )

: Mutex g_lock ( gate )

: ( FiberLocal Num ) g_m ( key )

@ main → i {
    ( mutex_lock g_lock )
    : ?Num _n ( fiber_local_set [Num] g_n @ ?Num { T @ Num { 7 } } )
    : ?Num _m ( fiber_local_set [Num] g_m @ ?Num { F } )
    ( mutex_unlock g_lock )
    ?? ( fiber_local_get [Num] g_n ) { T x → { ( nurl_print ( nurl_str_int . x n ) ) } F → {} }
    ^ 0
}
EOF3
"$C" certify "$RB/numinit.nu" "${CA[@]}" --out "$RB/numinit.cert" > "$RB/numinit.out" 2>&1; irc=$?
"$C" verify "$RB/numinit.cert" --formal "$ROOT/formal" > "$RB/numinit.vout" 2>&1; vrc=$?
if [ "$irc" = 0 ] && [ "$vrc" = 0 ] && grep -q "^accepted" "$RB/numinit.out" && grep -q "term: Cert.elab" "$RB/numinit.out" \
    && python3 - "$RB/numinit.cert/Program.lean" <<'EOF3'
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
g = re.findall(r"\((\d+), \(\.lk \.int\)\)", re.search(r"^def globals .*$", t, re.M).group(0))
# (each maker's own definition alone: up to the next one)
calls = lambda k: re.search(r"\.block \(\.letcall 1 (\d+) \[\] \(\.seq \(\.assign 0 \(\.lockNew \.int 1\)\)", re.search(r"^def fn%s : Fn :=.*?(?=^def |\Z)" % k, t, re.S | re.M).group(0))
a, c = calls(g[0]), calls(g[2])
sys.exit(0 if len(g) == 3 and len(set(g)) == 3 and a and c and a.group(1) == c.group(1) and ".glob 0" not in t and ".glob 2" not in t else 1)
EOF3
then ok "a global that is a number is made behind a lock, in its place among the others, and its use is a number from nowhere (AGORA-1752)"
else bad "a global that is a number (AGORA-1752, rc=$irc, verify $vrc)"; head -5 "$RB/numinit.out" "$RB/numinit.vout"; fi
# The declaration made another function's, or taken out, the manifest's hash
# made to agree: it is no term of the words.
gone=0
for ch in 's/^def globals : .*/def globals : List (Nat × Ty) := [(1, (.lk (.prod (.vec .int) .int)))]/' '/^def globals /d' 's/(.lk (.prod (.vec .int) .int)))\]$/.int)]/'; do
    rm -rf "$RB/noinit.cert"; cp -r "$RB/init.cert" "$RB/noinit.cert"
    sed -i "$ch" "$RB/noinit.cert/Program.lean"
    cmp -s "$RB/init.cert/Program.lean" "$RB/noinit.cert/Program.lean" && { echo "        $ch: changed nothing"; continue; }
    python3 - "$RB/noinit.cert" "$RB/init.cert" <<'EOF3' || { echo "        $ch: the manifest's hash was not made to agree"; continue; }
import hashlib, sys
d = sys.argv[1]; m = open(d + "/manifest.json", encoding="utf-8").read()
old = hashlib.sha256(open(sys.argv[2] + "/Program.lean", "rb").read()).hexdigest()
new = hashlib.sha256(open(d + "/Program.lean", "rb").read()).hexdigest()
assert old in m; open(d + "/manifest.json", "w", encoding="utf-8").write(m.replace(old, new))
EOF3
    "$C" verify "$RB/noinit.cert" --formal "$ROOT/formal" > "$RB/noinit.out" 2>&1 || gone=$((gone + 1))
done
if [ "$gone" = 3 ]; then ok "a global's declaration that names another function, another type, or is taken out is refused by verify (AGORA-1639)"
else bad "a global's declaration changed and verified ($gone of 3 refused)"; tail -3 "$RB/noinit.out"; fi
# An initialiser that reads a value it gave away; the library's, locked by
# two threads; and one that starts a thread, which A3.6's make phase does
# not model.
cat > "$RB/badinit.nu" <<'EOF3'
$ `stdlib/core/string.nu`
$ `stdlib/std/channel.nu`

@ boot → ( Channel i ) {
    : String s ( string_from `gone` )
    ( string_free s )
    ( nurl_println ( string_data s ) )
    ^ ( chan_new [i] )
}

: ( Channel i ) g_ch ( boot )

@ main → i { ^ 0 }
EOF3
cat > "$RB/libinit.nu" <<'EOF3'
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`

: Mutex g_lock ( mutex_new )

: Pair { Mutex m i n }

// (named like what starts a thread, which it does not)
@ my_pthread_create_channel → ( Channel i ) { ^ ( chan_new [i] ) }

: ( Channel i ) g_ch ( my_pthread_create_channel )

@ work → v { ( mutex_lock g_lock ) ( mutex_unlock g_lock ) }

@ held → Pair { ^ @ Pair { g_lock 3 } }

@ whole → Mutex { ^ g_lock }

@ main → i {
    : ( @ v ) body \ → v { ( work ) }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    : i j ?? r { T t → ( thread_join t ) F _ → 1 }
    : Mutex m g_lock
    ( mutex_lock m )
    ( mutex_unlock m )
    : Pair p ( held )
    ( mutex_lock ( whole ) )
    ( mutex_unlock m )
    ^ + j - . p n 3
}
EOF3
cat > "$RB/spinit.nu" <<'EOF3'
$ `stdlib/std/thread.nu`

@ boot → Mutex {
    : Mutex m ( mutex_new )
    : Mutex m2 ( Mutex_share m )
    ?? ( thread_spawn_owned \ → v { ( mutex_lock m2 ) ( mutex_unlock m2 ) } ) {
        T t → { ( thread_join t ) }
        F _ → {}
    }
    ^ m
}

: Mutex g_lock ( boot )

@ main → i { ( mutex_lock g_lock ) ( mutex_unlock g_lock ) ^ 0 }
EOF3
cat > "$RB/rtinit.nu" <<'EOF3'
$ `stdlib/std/thread.nu`
$ `stdlib/std/async.nu`

@ boot → Mutex {
    ( runtime_init 1 )
    ^ ( mutex_new )
}

: Mutex g_lock ( boot )

@ main → i { ( mutex_lock g_lock ) ( mutex_unlock g_lock ) ^ 0 }
EOF3
"$C" certify "$RB/badinit.nu" "${CA[@]}" --out "$RB/badinit.cert" > "$RB/badinit.out" 2>&1; brc=$?
"$C" certify "$RB/libinit.nu" "${CA[@]}" --out "$RB/libinit.cert" > "$RB/libinit.out" 2>&1; lrc=$?
"$C" verify "$RB/libinit.cert" --formal "$ROOT/formal" > "$RB/libinit.vout" 2>&1; lvrc=$?
"$C" certify "$RB/spinit.nu" "${CA[@]}" --out "$RB/spinit.cert" > "$RB/spinit.out" 2>&1; src=$?
if [ "$brc" = 3 ] && grep -Eq "the verified checker refuses boot at [^ ]*badinit\.nu:4 \(C\.certOKGB" "$RB/badinit.out" \
    && [ "$lrc" = 0 ] && [ "$lvrc" = 0 ] && grep -q "term: Cert.elab" "$RB/libinit.out" && grep -q "M.race assumed" "$RB/libinit.out" \
    && grep -q "so it starts no thread" "$RB/libinit.cert/manifest.json" \
    && python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); f={x["name"]: x["status"] for x in m["coverage"]["functions"]}; sys.exit(0 if all(f.get(k) == "conditional" for k in ("work", "held", "whole", "main")) else 1)' "$RB/libinit.cert/manifest.json" \
    && [ "$src" = 2 ] && grep -q "the global g_lock is set at start by boot, which can start a thread" "$RB/spinit.out" \
    && "$C" verify "$RB/spinit.cert" --formal "$ROOT/formal" > "$RB/spinit.vout" 2>&1 \
    && ! "$C" certify "$RB/rtinit.nu" "${CA[@]}" --out "$RB/rtinit.cert" > "$RB/rtinit.out" 2>&1 \
    && grep -q "which can start a thread (nurl_runtime_init)" "$RB/rtinit.out"; then
    ok "a global's initialiser that reads freed text is refused; the library's mutex_new is assumed, its global locked by two threads, given to a binding, a struct and a result; one that starts a thread is not certified (AGORA-1639)"
else bad "a global's initialiser, wrong, the library's or a thread's (AGORA-1639, rc $brc, $lrc, $lvrc, $src)"; head -4 "$RB/badinit.out" "$RB/libinit.out" "$RB/spinit.out"; fi

cat > "$RB/peek.nu" <<'EOF3'
unsafe @ peek i a → i { ^ a }

@ main → i { ^ ( peek 0 ) }
EOF3
"$C" certify "$RB/peek.nu" "${CA[@]}" --out "$RB/peek.cert" > "$RB/peek.out" 2>&1; prc=$?
"$C" verify "$RB/peek.cert" --formal "$ROOT/formal" > "$RB/peek.ver" 2>&1; pvrc=$?
if [ "$prc" = 0 ] && [ "$pvrc" = 0 ] && grep -q "M.safe assumed" "$RB/peek.out" \
    && grep -q "term: Cert.elab" "$RB/peek.out" \
    && python3 - "$RB/peek.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f for f in m["coverage"]["functions"]}
cl = {c["id"]: c for c in m["claims"]}
ok = (st["peek"]["status"] == "unsupported" and "an unsafe function" in st["peek"]["reason"]
      and st["main"]["status"] == "conditional"
      and all(cl[k]["status"] == "assumed" and "unsafe-1" in cl[k]["premises"]
              and "assumed-fn:peek" in cl[k]["premises"] for k in ("M.safe", "M.leak", "N.cap")))
sys.exit(0 if ok else 1)
EOF3
then ok "an unsafe function is assumed, never proved: M.safe, M.leak and N.cap rest on its unsafe row and its stub; verifies"
else bad "an unsafe function is assumed, not proved (prc=$prc pvrc=$pvrc)"; head -20 "$RB/peek.out"; grep FAIL "$RB/peek.ver" | head; fi

# ... and an fn line's flags that are not an integer refuse the core IR:
# read as 0, they would clear peek's unsafe bit and translate its body as
# proved (the translation reads strictly)
awk -F'\t' -v OFS='\t' '$1 == "fn" && $2 == "peek" { $7 = "x" } { print }' \
    "$RB/peek.cert/Program.core" > "$RB/peek_flags.core"
"$C" translate "$RB/peek_flags.core" > "$RB/peek_flags.out" 2>&1; pfrc=$?
if grep -q "^fn${T}peek${T}" "$RB/peek_flags.core" && [ "$pfrc" = 1 ] \
    && grep -q "an fn line's flags" "$RB/peek_flags.out"; then
    ok "an fn line whose flags are not an integer: the core IR is refused, not read as a safe function"
else bad "a non-integer fn flags column is refused (rc=$pfrc)"; head -3 "$RB/peek_flags.out"; fi

# ... and translate, as certify and verify, refuses a core IR of a format
# older than 7: without its init records a start-up initialiser would be
# left out of the term unsaid, and its summaries leave out what a function
# takes over
grep -v "^version${T}" "$RB/peek.cert/Program.core" > "$RB/peek_v1.core"
"$C" translate "$RB/peek_v1.core" > "$RB/peek_v1.out" 2>&1; pvrc1=$?
if [ "$pvrc1" = 1 ] && grep -q "format older than 7" "$RB/peek_v1.out"; then
    ok "translate refuses a core IR of a format older than 7"
else bad "translate refuses a pre-format-5 core IR (rc=$pvrc1)"; head -3 "$RB/peek_v1.out"; fi

# ... and the premise cannot be taken off the claim
cp -r "$RB/peek.cert" "$RB/peek_t.cert"
python3 - "$RB/peek_t.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
for c in m["claims"]:
    if c["id"] == "M.safe": c["premises"].remove("unsafe-1")
json.dump(m, open(sys.argv[1], "w"), indent=1)
EOF3
"$C" verify "$RB/peek_t.cert" --formal "$ROOT/formal" > "$RB/peek_t.ver" 2>&1; ptrc=$?
if [ "$ptrc" != 0 ] && grep -q "FAIL  the claims are the template's" "$RB/peek_t.ver"; then
    ok "M.safe without its unsafe row among the premises does not verify"
else bad "a dropped unsafe premise is caught (rc=$ptrc)"; fi

# ... and neither can the row and its premises be taken off together: the
# ledger and the claims then agree with each other, but the rows and the
# premises are made again from Program.core's `unsafe` records (AGORA-1069
# item 1), not from the ledger.
cp -r "$RB/peek.cert" "$RB/peek_c.cert"
python3 - "$RB/peek_c.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
own = lambda i: i.startswith("unsafe-") and i != "unsafe-report"
m["ledger"] = [r for r in m["ledger"] if not own(r["id"])]
for c in m["claims"]:
    c["premises"] = [x for x in c["premises"] if not own(x)]
json.dump(m, open(sys.argv[1], "w"), indent=1)
EOF3
pcout="$("$C" verify "$RB/peek_c.cert" --formal "$ROOT/formal" 2>&1)"; pcrc=$?
if [ "$pcrc" != 0 ] && printf '%s\n' "$pcout" | grep -q "FAIL  the claims are the template's" \
    && printf '%s\n' "$pcout" | grep -q "FAIL  the trust ledger is the one certify writes" \
    && ! printf '%s\n' "$pcout" | grep -q "FAIL  every unsafe function of Program.core has its unsafe record there"; then
    ok "an unsafe row taken off the ledger and every claim together does not verify: Program.core's unsafe record still names it"
else bad "a consistently dropped unsafe row is caught by Program.core (rc=$pcrc)"; printf '%s\n' "$pcout" | grep FAIL | head -5; fi

# AGORA-1069's case: two unsafe functions, their rows and premises taken
# off and M.unsafe reworded to "no hand-vouched code": its sentence is
# made again from Program.core's records too.
cat > "$RB/pp.nu" <<'EOF3'
unsafe @ peek i a → i { ^ a }

unsafe @ poke i a → i { ^ + a 1 }

@ main → i {
    ^ 0
}
EOF3
"$C" certify "$RB/pp.nu" "${CA[@]}" --out "$RB/pp.cert" > "$RB/pp.out" 2>&1; pprc=$?
cp -r "$RB/pp.cert" "$RB/pp_t.cert"
python3 - "$RB/pp_t.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
own = lambda i: i.startswith("unsafe-") and i != "unsafe-report"
m["ledger"] = [r for r in m["ledger"] if not own(r["id"])]
for c in m["claims"]:
    c["premises"] = [x for x in c["premises"] if not own(x)]
    if c["id"] == "M.unsafe":
        c["sentence"]["en"] = "It contains no hand-vouched (unsafe) code outside the standard library."
        c["sentence"]["fi"] = "Siinä ei ole käsin taattua (unsafe) koodia vakiokirjaston ulkopuolella."
json.dump(m, open(sys.argv[1], "w"), indent=1)
EOF3
ppout="$("$C" verify "$RB/pp_t.cert" --formal "$ROOT/formal" 2>&1)"; pptrc=$?
"$C" verify "$RB/pp.cert" --formal "$ROOT/formal" > "$RB/pp.ver" 2>&1; ppvrc=$?
if [ "$pprc" = 0 ] && [ "$ppvrc" = 0 ] && [ "$pptrc" != 0 ] \
    && printf '%s\n' "$ppout" | grep -q "FAIL  the claims are the template's" \
    && printf '%s\n' "$ppout" | grep -q "FAIL  the trust ledger is the one certify writes" \
    && [ "$(grep -c '^unsafe	' "$RB/pp.cert/Program.core")" = 2 ]; then
    ok "unsafe rows dropped and M.unsafe reworded to 'no hand-vouched code' does not verify (AGORA-1069); the bundle as made does"
else bad "AGORA-1069's tampered bundle is refused (prc=$pprc vrc=$ppvrc trc=$pptrc)"; printf '%s\n' "$ppout" | grep FAIL | head -5; fi

# An `unsafe % Send` assertion and a foreign function's `in` claim are
# `unsafe` records of the core IR too, so their rows cannot be dropped.
cat > "$RB/sendff.nu" <<'EOF3'
: P { i x }

unsafe % Send P { }

& `c` @ strlen in s p → i

@ main → i {
    ^ 0
}
EOF3
"$C" certify "$RB/sendff.nu" "${CA[@]}" --out "$RB/sendff.cert" > "$RB/sendff.out" 2>&1; sfrc=$?
"$C" verify "$RB/sendff.cert" --formal "$ROOT/formal" > "$RB/sendff.ver" 2>&1; sfvrc=$?
cp -r "$RB/sendff.cert" "$RB/sendff_t.cert"
python3 - "$RB/sendff_t.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
drop = {r["id"] for r in m["ledger"] if r["id"].startswith("unsafe-") and r["id"] != "unsafe-report"
        and "% Send" in r["what"]}
m["ledger"] = [r for r in m["ledger"] if r["id"] not in drop]
for c in m["claims"]:
    c["premises"] = [x for x in c["premises"] if x not in drop]
json.dump(m, open(sys.argv[1], "w"), indent=1)
EOF3
sfout="$("$C" verify "$RB/sendff_t.cert" --formal "$ROOT/formal" 2>&1)"; sftrc=$?
if [ "$sfrc" = 0 ] && [ "$sfvrc" = 0 ] && [ "$sftrc" != 0 ] \
    && grep -qE '^unsafe	([^ ]*/)?sendff\.nu:3 % Send P$' "$RB/sendff.cert/Program.core" \
    && grep -qE '^unsafe	([^ ]*/)?sendff\.nu:5 & strlen: in p$' "$RB/sendff.cert/Program.core" \
    && printf '%s\n' "$sfout" | grep -q "FAIL  the trust ledger is the one certify writes"; then
    ok "an unsafe % Send assertion and a foreign in claim are Program.core records: their rows cannot be dropped"
else bad "a dropped % Send row is caught (rc=$sfrc vrc=$sfvrc trc=$sftrc)"; head -5 "$RB/sendff.out"; grep FAIL "$RB/sendff.ver" | head -3; printf '%s\n' "$sfout" | grep FAIL | head -5; fi

# Program.core's records are words of Elab.lean too: one that lost its
# `% Send` record, with the core IR's hash updated, is no longer the
# words Elab.lean holds, and verify refuses it (with Elab.lean made again
# as well, `--rebuild` is what makes Program.core again from the sources).
cp -r "$RB/sendff.cert" "$RB/sendff_c.cert"
grep -v '% Send P$' "$RB/sendff.cert/Program.core" > "$RB/sendff_c.cert/Program.core"
python3 - "$RB/sendff_c.cert/manifest.json" "$RB/sendff_c.cert/Program.core" <<'EOF3'
import hashlib, json, sys
m = json.load(open(sys.argv[1]))
m["hashes"]["core_ir"] = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()
json.dump(m, open(sys.argv[1], "w"), indent=1)
EOF3
rbout="$("$C" verify "$RB/sendff_c.cert" --formal "$ROOT/formal" 2>&1)"; rbrc=$?
if [ "$rbrc" != 0 ] && printf '%s\n' "$rbout" | grep -q "FAIL  Elab.lean is Program.core's words"; then
    ok "a Program.core that lost an unsafe record, its hash updated, is not Elab.lean's words: refused"
else bad "a Program.core without its unsafe record is refused (rc=$rbrc)"; printf '%s\n' "$rbout" | grep FAIL | head -5; fi

# ... and the case a plain verify cannot see, with every file of the bundle
# made again: a bundle certified from the program without its `% Send`
# assertion (a comment on that line, so every other line keeps its number),
# then the assertion put back in the source and its hash in the manifest.
# Program.core, Elab.lean, the rows and the sentence all agree with each
# other, so plain verify passes it; `--rebuild` runs nurlc on the source and
# refuses it. That is what binds Program.core to the sources
# (docs/dev/CERTIFICATE.md §5).
CB="$RB/combo"; mkdir -p "$CB"
printf ': P { i x }\n\n// (no assertion)\n\n& `c` @ strlen in s p → i\n\n@ main → i {\n    ^ 0\n}\n' > "$CB/sendff.nu"
(cd "$CB" && "$C" certify sendff.nu "${CA[@]}" --out b.cert > c.out 2>&1); cbrc=$?
printf ': P { i x }\n\nunsafe %% Send P { }\n\n& `c` @ strlen in s p → i\n\n@ main → i {\n    ^ 0\n}\n' > "$CB/sendff.nu"
python3 - "$CB/b.cert/manifest.json" "$CB/sendff.nu" <<'EOF3'
import hashlib, json, sys
m = json.load(open(sys.argv[1]))
for s in m["hashes"]["sources"]:
    if s["path"] == "sendff.nu":
        s["sha256"] = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()
json.dump(m, open(sys.argv[1], "w"), indent=1)
EOF3
(cd "$CB" && "$C" verify b.cert --formal "$ROOT/formal" > p.ver 2>&1); cbp=$?
(cd "$CB" && "$C" verify b.cert --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" > r.ver 2>&1); cbr=$?
if [ "$cbrc" = 0 ] && [ "$cbp" = 0 ] && [ "$cbr" != 0 ] \
    && grep -q "FAIL  --rebuild: nurlc makes Program.core from the sources again" "$CB/r.ver"; then
    ok "every file made again without the % Send record: plain verify passes it, --rebuild refuses it (the documented boundary)"
else bad "--rebuild refuses a bundle remade without its unsafe record (certify=$cbrc plain=$cbp rebuild=$cbr)"; grep FAIL "$CB/r.ver" | head -3; fi

# A nurlc that writes no `unsafe` records (one from before them) would make
# that program read as having no hand-vouched code: certify compares the
# records with the second compile's --unsafe-report and refuses.
cat > "$RB/oldnurlc.sh" <<'EOF3'
#!/bin/bash
for a in "$@"; do
    if [ "$a" = "--emit-core" ]; then
        "$REAL_NURLC" "$@" | grep -v '^unsafe	'; exit "${PIPESTATUS[0]}"
    fi
done
exec "$REAL_NURLC" "$@"
EOF3
chmod +x "$RB/oldnurlc.sh"
oldout="$(REAL_NURLC="$NURLC" "$C" certify "$RB/sendff.nu" --nurlc "$RB/oldnurlc.sh" --formal "$ROOT/formal" --out "$RB/sendff_old.cert" 2>&1)"; oldrc=$?
if [ "$oldrc" != 0 ] && printf '%s\n' "$oldout" | grep -q "list different unsafe places"; then
    ok "a nurlc whose core IR has no unsafe records is refused, not read as no hand-vouched code"
else bad "a nurlc without unsafe records is refused (rc=$oldrc)"; printf '%s\n' "$oldout" | tail -3; fi

# ... and a nurlc from before the format's version 2 (no `init`, `unsafe`
# or `version` line) is refused by its format, before anything is read of
# it: a start-up initialiser it does not report would otherwise run outside
# the certified term.
cat > "$RB/oldernurlc.sh" <<'EOF3'
#!/bin/bash
for a in "$@"; do
    if [ "$a" = "--emit-core" ]; then
        "$REAL_NURLC" "$@" | grep -Ev '^(init|unsafe|version)	'; exit "${PIPESTATUS[0]}"
    fi
done
exec "$REAL_NURLC" "$@"
EOF3
chmod +x "$RB/oldernurlc.sh"
v1out="$(REAL_NURLC="$NURLC" "$C" certify "$RB/init.nu" --nurlc "$RB/oldernurlc.sh" --formal "$ROOT/formal" --out "$RB/init_old.cert" 2>&1)"; v1rc=$?
if [ "$v1rc" != 0 ] && printf '%s\n' "$v1out" | grep -q "core IR is of a format older than 7"; then
    ok "a nurlc whose core IR has no format version (no init records) is refused, not read as no initialiser"
else bad "a nurlc of an older core IR format is refused (rc=$v1rc)"; printf '%s\n' "$v1out" | tail -3; fi

# A capability table from before a row could carry several classes
# (`# table-version 2`) gives a function that may stop with an error only
# its main class and lets N.cap say "never" of panic: N.cap stays open
# with it.
SLV="$RB/slv"; mkdir -p "$SLV/stdlib"
for e in "$ROOT"/stdlib/*; do [ "$(basename "$e")" = caps.tsv ] || ln -s "$e" "$SLV/stdlib/"; done
sed 's/^# table-version 3$/# table-version 2/' "$ROOT/stdlib/caps.tsv" > "$SLV/stdlib/caps.tsv"
# (from a root with no stdlib/ of its own: the checkout's is not this library)
mkdir -p "$RB/tvroot"; cp "$RB/sendff.nu" "$RB/tvroot/"
( cd "$RB/tvroot" && "$C" certify sendff.nu "${CA[@]}" --stdlib "$SLV" --out "$RB/sendff_tv.cert" ) > "$RB/sendff_tv.out" 2>&1; tvrc=$?
if [ "$tvrc" = 0 ] && grep -q "N.cap not proved: caps.tsv: no \"# table-version 3\" line" "$RB/sendff_tv.out" \
    && grep -q "N.cap proved" "$RB/sendff.out"; then
    ok "a capability table of version 2 leaves N.cap open; the current one proves it"
else bad "a stale capability table leaves N.cap open (rc=$tvrc)"; tail -3 "$RB/sendff_tv.out"; fi

cat > "$RB/hook.nu" <<'EOF3'
$ `stdlib/core/vec.nu`

: X { ( Vec i ) v }

@ X_drop sink X x → v {}

@ X_clone X x → X {
    ( nurl_println `clone hook ran` )
    : ( Vec i ) w ( vec_new [i] )
    ^ @ X { w }
}

@ main → i {
    : ( Vec i ) b ( vec_new [i] )
    : X a @ X { b }
    ^ 0
}
EOF3
"$C" certify "$RB/hook.nu" "${CA[@]}" --out "$RB/hook.cert" > "$RB/hook.out" 2>&1; hrc=$?
"$NURLC" --emit-core "$RB/hook.nu" > "$RB/hook.core" 2>/dev/null
if [ "$hrc" = 2 ] && grep -q "type %X, a handle of the program's own: a hook of it (copy, share, trace or crossing) runs where the core IR shows no call" "$RB/hook.out" \
    && grep -qE "^ty${T}%X${T}[0-9]+${T}1c----k---${T}" "$RB/hook.core" && ! grep -qE "^ty${T}%Vec__i64${T}[0-9]+${T}[^${T}]*k" "$RB/hook.core"; then
    ok "a program's own handle with a copy hook: its ty line says so (k), the library's does not, and a function with a value of it is unsupported"
else bad "an own handle's hook is refused (rc=$hrc)"; head -5 "$RB/hook.out"; fi

# A handle's drop hook that does something runs at every release of a value
# of the type: the type's `ty` line says `d`, and with no destructor of the
# term's (`drop__X`) a function with a value of it is not translated.
cat > "$RB/drophook.nu" <<'EOF3'
$ `stdlib/core/vec.nu`

: X { ( Vec i ) v }

@ X_drop sink X x → v {
    ( nurl_println `drop hook ran` )
}

@ main → i {
    : ( Vec i ) b ( vec_new [i] )
    : X a @ X { b }
    ^ 0
}
EOF3
"$C" certify "$RB/drophook.nu" "${CA[@]}" --out "$RB/drophook.cert" > "$RB/drophook.out" 2>&1; drc=$?
if [ "$drc" = 2 ] && grep -q "type %X, with a destructor A2's translation does not see" "$RB/drophook.out"; then
    ok "a program's own handle whose drop hook does something is unsupported: the hook runs at each release"
else bad "an own handle's drop hook is refused (rc=$drc)"; head -5 "$RB/drophook.out"; fi

# Standard input is a descriptor too: a program that reads it through
# `fdopen ( 0 )` reaches the class `fd.std`, and N.cap does not say it never
# reads standard input.
cat > "$RB/stdin.nu" <<'EOF3'
$ `stdlib/std/bufio.nu`

@ first_len → i {
    : BufReader r ( bufreader_stdin )
    : ?String l ( bufreader_read_line r )
    : i n ?? l { T s → ( string_len s ) F → 0 }
    ( bufreader_close r )
    ^ n
}

@ main → i { ^ ( first_len ) }
EOF3
"$C" certify "$RB/stdin.nu" "${CA[@]}" --out "$RB/stdin.cert" > "$RB/stdin.out" 2>&1; src=$?
if [ "$src" = 0 ] && python3 - "$RB/stdin.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
cl = {c["id"]: c for c in m["claims"]}
en = cl["N.cap"]["sentence"]["en"]
can, never = en.split(" It never: ") if " It never: " in en else (en, "")
classes = [c["class"] for c in m["capabilities"]["classes"]]
ok = ("fd.std" in classes and "a descriptor by its number" in can
      and "standard input" not in never and "standard output" not in never)
sys.exit(0 if ok else 1)
EOF3
then ok "reading standard input by its descriptor is the class fd.std: N.cap does not say the program never reads it"
else bad "N.cap with fd.std (rc=$src)"; head -10 "$RB/stdin.out"; fi

# A runtime function that may stop with an error besides its main effect
# has both classes: nurl_read_file reads a file, and stops the process
# when it cannot open or read it (stdlib/caps.tsv `fs.read+panic`), so the
# claim does not say the program never stops with an error.
cat > "$RB/readfile.nu" <<'EOF3'
@ main → i {
    : s t ( nurl_read_file `config.txt` )
    ( nurl_println t )
    ^ 0
}
EOF3
"$C" certify "$RB/readfile.nu" "${CA[@]}" --out "$RB/readfile.cert" > "$RB/readfile.out" 2>&1; rfrc=$?
if [ "$rfrc" = 0 ] && python3 - "$RB/readfile.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1]))
cl = {c["id"]: c for c in m["claims"]}
en = cl["N.cap"]["sentence"]["en"]
can, never = en.split(" It never: ") if " It never: " in en else (en, "")
ch = {c["class"]: c["chain"] for c in m["capabilities"]["classes"]}
ok = (cl["N.cap"]["status"] == "proved" and "fs.read" in ch and "panic" in ch
      and ch["panic"][-1].startswith("nurl_read_file ")
      and "stop with an error message" in can and "stop with an error" not in never)
sys.exit(0 if ok else 1)
EOF3
then ok "a runtime function with two classes (fs.read+panic) gives the claim both: it does not say the program never stops with an error"
else bad "N.cap with a row of two classes (rc=$rfrc)"; head -10 "$RB/readfile.out"; fi

echo "== 2f, its two long programs (AGORA-1049, AGORA-1053)"
# (waited for here, so that the sections above ran beside them, and before
# 3k, which changes a file of formal/ that they read)
# AGORA-1049/1051/1052: a generated function of 3000 statements certifies,
# its term the kernel's, and verifies. The translator walks it with a stack
# of its own; the checker's context walks skip subtrees that do not name the
# variable and ask a source statement's `src` once, so the kernel's verdict
# grows with the body, not with its square; the term's bound is the one its
# depth asks for (8d + 128). About a minute and 3 GB of Lean, one run
# (started in the background after section 1, with the next one).
wait "$long_pid"
long_pid=""; trap 'rm -rf "$TMP"' EXIT
lrc="$(cat "$L/rc" 2>/dev/null || echo none)"
if [ "$lrc" = 0 ] && grep -q "M.safe proved" "$L/out" && grep -q "term: Cert.elab" "$L/out" \
    && [ "$(cat "$L/vrc" 2>/dev/null)" = 0 ]; then
    ok "a function of 3000 statements: accepted, its term the kernel's (Cert.elab), and it verifies"
else bad "a function of 3000 statements (certify rc $lrc)"; tail -5 "$L/out"; tail -5 "$L/vout" 2> /dev/null; fi
# AGORA-1053: a generated function of 2000 statements with an early return
# every 10 (200 early returns) certifies in the kernel profile, its term the
# kernel's, and verifies. checkXTc runs directly on CtxT with deduplicated
# obligations (OblT), memoized wfSimpleT/freshSimpleT skips, single-pass
# Stmt.src, and tail-recursive seq when the left side has no obligations.
# (run in the background after the one above)
lerc="$(cat "$LE/rc" 2>/dev/null || echo none)"
if [ "$lerc" = 0 ] && grep -q "M.safe proved" "$LE/out" && grep -q "term: Cert.elab" "$LE/out" \
    && [ "$(cat "$LE/vrc" 2>/dev/null)" = 0 ]; then
    ok "a function of 2000 statements with an early return every 10: accepted, its term the kernel's (Cert.elab), and it verifies"
else bad "a function of 2000 statements with early returns (certify rc $lerc)"; tail -5 "$LE/out"; tail -5 "$LE/vout" 2> /dev/null; fi
fi

if part C; then   # (to the next `if part`)
echo "== 3j. a bundle is replaced whole (AGORA-1089)"
# certify writes the new bundle into <out>.new and renames it over <out>
# only when its manifest is there: a certify that stops early leaves the
# previous bundle whole, and a finished one leaves no stray directory and
# no file of the bundle before.
WR="$TMP/whole"; mkdir -p "$WR"
cp packages/nurl-cert/tests/outside_elab.nu "$WR/prog.nu"
cp tools/ncore/certify/moved_on_one_branch_then_read_refused.nu "$WR/refused.nu"
printf '#!/bin/sh\necho "nurlc: stopped" >&2\nexit 1\n' > "$WR/nurlc_fails"; chmod +x "$WR/nurlc_fails"
WB="$WR/prog.cert"
"$C" certify "$WR/prog.nu" "${CA[@]}" > "$WR/c1.out" 2>&1 || bad "certify the program (rc $?)"
sha_before="$(sha256sum "$WB/manifest.json" | cut -c1-64)"
"$C" certify "$WR/prog.nu" --nurlc "$WR/nurlc_fails" --formal "$ROOT/formal" > "$WR/c2.out" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ "$(sha256sum "$WB/manifest.json" | cut -c1-64)" = "$sha_before" ] \
   && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/v2.out" 2>&1; then
    ok "a certify whose nurlc fails leaves the previous bundle, and it verifies"
else bad "a certify whose nurlc fails leaves the previous bundle, and it verifies (rc $rc)"; cat "$WR/c2.out" "$WR/v2.out" 2> /dev/null | sed 's/^/        /'; fi
if [ ! -e "$WB.new" ] && [ ! -e "$WB.old" ]; then ok "the failed certify leaves no stray directory"
else bad "the failed certify leaves no stray directory"; ls -d "$WB".* | sed 's/^/        /'; fi
# a file certify does not write for this program (it is outside C.Elab's
# subset: no Elab.lean) must not survive a re-certify; nor may the old
# Claims.lean survive a refused program's bundle
printf -- '-- stale\n' > "$WB/Elab.lean"
"$C" certify "$WR/prog.nu" "${CA[@]}" > "$WR/c3.out" 2>&1; rc=$?
if [ "$rc" = 0 ] && [ ! -e "$WB.new" ] && [ ! -e "$WB.old" ] && [ ! -e "$WB/Elab.lean" ] \
   && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/v3.out" 2>&1; then
    ok "a re-certify replaces the bundle whole, leaves no stray directory, and verifies"
else bad "a re-certify replaces the bundle whole, leaves no stray directory, and verifies (rc $rc)"; cat "$WR/c3.out" "$WR/v3.out" 2> /dev/null | sed 's/^/        /'; fi
"$C" certify "$WR/refused.nu" "${CA[@]}" --out "$WB" > "$WR/c4.out" 2>&1; rc=$?
if [ "$rc" = 3 ] && [ ! -e "$WB/Claims.lean" ] && grep -q '"refused"' "$WB/manifest.json" \
   && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/v4.out" 2>&1; then
    ok "a refused program's bundle replaces an accepted one whole: no Claims.lean beside its manifest"
else bad "a refused program's bundle replaces an accepted one whole: no Claims.lean beside its manifest (rc $rc)"; cat "$WR/c4.out" "$WR/v4.out" 2> /dev/null | sed 's/^/        /'; fi
# an interrupted swap: the previous bundle at <out>.old and none at <out>
"$C" certify "$WR/prog.nu" "${CA[@]}" > /dev/null 2>&1
mv "$WB" "$WB.old"
"$C" certify "$WR/prog.nu" --nurlc "$WR/nurlc_fails" --formal "$ROOT/formal" > "$WR/c5.out" 2>&1
if [ -e "$WB/manifest.json" ] && [ ! -e "$WB.old" ] && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/v5.out" 2>&1; then
    ok "a bundle an interrupted swap left at <out>.old is put back"
else bad "a bundle an interrupted swap left at <out>.old is put back"; cat "$WR/c5.out" "$WR/v5.out" 2> /dev/null | sed 's/^/        /'; fi
# a directory that is not a bundle is never replaced
mkdir -p "$WR/notabundle"; printf 'keep\n' > "$WR/notabundle/notes.txt"
"$C" certify "$WR/prog.nu" "${CA[@]}" --out "$WR/notabundle" > "$WR/c6.out" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ "$(cat "$WR/notabundle/notes.txt")" = keep ] && [ ! -e "$WR/notabundle/manifest.json" ] \
   && grep -q "holds notes.txt, which a bundle does not have" "$WR/c6.out"; then
    ok "an --out holding files a bundle does not have is left alone"
else bad "an --out holding files a bundle does not have is left alone (rc $rc)"; sed 's/^/        /' "$WR/c6.out"; fi
# a bundle with a manifest is scanned too: a file put beside it stays
printf 'mine\n' > "$WB/notes.txt"
sha_kept="$(sha256sum "$WB/manifest.json" | cut -c1-64)"
"$C" certify "$WR/prog.nu" "${CA[@]}" > "$WR/c7.out" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ "$(cat "$WB/notes.txt")" = mine ] && [ "$(sha256sum "$WB/manifest.json" | cut -c1-64)" = "$sha_kept" ] \
   && grep -q "holds notes.txt" "$WR/c7.out"; then
    ok "a bundle with a file beside it is not replaced: the file and the bundle stay"
else bad "a bundle with a file beside it is not replaced: the file and the bundle stay (rc $rc)"; sed 's/^/        /' "$WR/c7.out"; fi
rm -f "$WB/notes.txt"
# Lean that cannot start is the environment's failure, not the program's:
# the previous bundle stays
sha_lean="$(sha256sum "$WB/manifest.json" | cut -c1-64)"
"$C" certify "$WR/prog.nu" --nurlc "$NURLC" --formal "$ROOT/formal" --lean "$WR/no-such-lean" > "$WR/c10.out" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ "$(sha256sum "$WB/manifest.json" | cut -c1-64)" = "$sha_lean" ] && [ ! -e "$WB.new" ] \
   && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/v10.out" 2>&1; then
    ok "a certify whose Lean cannot start keeps the previous bundle"
else bad "a certify whose Lean cannot start keeps the previous bundle (rc $rc)"; sed 's/^/        /' "$WR/c10.out" | head -5; fi
# two certify runs on one bundle: while one holds <out>.lock (its nurlc
# blocked until released), a second stops at once and the bundle is
# unchanged; the first then finishes, and the bundle verifies. Waits are
# bounded, and the stand-in nurlc is killed on any way out.
NB="$WR/nurlc_block"
printf '#!/usr/bin/env bash\n: > "%s/lk.started"\nfor i in $(seq 1 600); do [ -e "%s/lk.release" ] && break; sleep 0.1; done\nexec "%s" "$@"\n' "$WR" "$WR" "$NURLC" > "$NB"; chmod +x "$NB"
lk_wait() { for i in $(seq 1 600); do [ -e "$WR/lk.started" ] && return 0; sleep 0.1; done; return 1; }
rm -f "$WR/lk.started" "$WR/lk.release"
sha_lk="$(sha256sum "$WB/manifest.json" | cut -c1-64)"
"$C" certify "$WR/prog.nu" --nurlc "$NB" --formal "$ROOT/formal" > "$WR/par_a.out" 2>&1 & pa=$!
if lk_wait; then
    "$C" certify "$WR/prog.nu" "${CA[@]}" > "$WR/par_b.out" 2>&1; rb=$?
    sha_b="$(sha256sum "$WB/manifest.json" | cut -c1-64)"
else rb=none; sha_b=; fi
touch "$WR/lk.release"; wait "$pa"; ra=$?
if [ "$rb" != none ] && [ "$rb" != 0 ] && grep -q 'another certify is writing this bundle' "$WR/par_b.out" \
   && [ "$sha_b" = "$sha_lk" ] && [ "$ra" = 0 ] && [ ! -e "$WB.new" ] && [ ! -e "$WB.old" ] \
   && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/vpar.out" 2>&1; then
    ok "a second certify on a bundle another holds stops at once; the first finishes and the bundle verifies"
else bad "a second certify on a bundle another holds (first rc $ra, second rc $rb)"; cat "$WR"/par_a.out "$WR"/par_b.out | sed 's/^/        /' | head -10; fi
# the lock dies with its certify, not with the children it started: kill a
# certify while its nurlc still runs, and the next certify is not refused
rm -f "$WR/lk.started" "$WR/lk.release"
"$C" certify "$WR/prog.nu" --nurlc "$NB" --formal "$ROOT/formal" > "$WR/kill_a.out" 2>&1 & pk=$!
if lk_wait; then
    kill -9 "$pk"; wait "$pk" 2> /dev/null
    "$C" certify "$WR/prog.nu" "${CA[@]}" > "$WR/kill_b.out" 2>&1; rk=$?
else rk=none; fi
pkill -9 -f "$NB" 2> /dev/null; touch "$WR/lk.release"
if [ "$rk" = 0 ] && "$C" verify "$WB" --formal "$ROOT/formal" > "$WR/vkill.out" 2>&1; then
    ok "a killed certify's lock is not held by the nurlc it started: the next certify runs"
else bad "a killed certify's lock is not held by the nurlc it started (rc $rk)"; sed 's/^/        /' "$WR/kill_b.out" | head -5; fi
# --out's parent directories are made, as before the lock
"$C" certify "$WR/prog.nu" "${CA[@]}" --out "$WR/new/parent/p.cert" > "$WR/c11.out" 2>&1; rc=$?
if [ "$rc" = 0 ] && [ -e "$WR/new/parent/p.cert/manifest.json" ] && [ -e "$WR/new/parent/p.cert.lock" ]; then
    ok "an --out whose parent directories are missing is certified"
else bad "an --out whose parent directories are missing is certified (rc $rc)"; sed 's/^/        /' "$WR/c11.out" | head -5; fi
# a directory named like a bundle file is no bundle file: what it holds stays
mkdir -p "$WR/dir.cert/Claims.lean"; printf 'mine\n' > "$WR/dir.cert/Claims.lean/notes.txt"
"$C" certify "$WR/prog.nu" "${CA[@]}" --out "$WR/dir.cert" > "$WR/c9.out" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ "$(cat "$WR/dir.cert/Claims.lean/notes.txt")" = mine ] \
   && grep -q "holds Claims.lean (not a regular file)" "$WR/c9.out"; then
    ok "a directory named like a bundle file is left alone"
else bad "a directory named like a bundle file is left alone (rc $rc)"; sed 's/^/        /' "$WR/c9.out"; fi
# <out>.new or <out>.old holding something else is never removed
mkdir -p "$WR/other.cert.new"; printf 'keep\n' > "$WR/other.cert.new/keep.txt"
"$C" certify "$WR/prog.nu" "${CA[@]}" --out "$WR/other.cert" > "$WR/c8.out" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ "$(cat "$WR/other.cert.new/keep.txt")" = keep ] && [ ! -e "$WR/other.cert" ] \
   && grep -q "<out>.new holds keep.txt" "$WR/c8.out"; then
    ok "a <out>.new that is not certify's is left alone"
else bad "a <out>.new that is not certify's is left alone (rc $rc)"; sed 's/^/        /' "$WR/c8.out"; fi
fi

if part A; then   # (to the next `if part`)
echo "== 3k. formal/'s build is its sources' (AGORA-1069)"
# A source of formal/ changed after its build is built again before Lean
# reads it: certify against a C/Cert.lean with a theorem that does not hold
# appended, and no rebuild, proves nothing and says why. It used to check
# the claims against the old build and stamp the changed tree's hash. Its
# reasons name no machine's path, and it verifies as the bundle it is. With
# the file put back, the build is the tree's again: a fresh bundle verifies.
CF="$ROOT/formal/C/Cert.lean"; cp "$CF" "$TMP/Cert.lean.orig"
trap 'cp "$TMP/Cert.lean.orig" "$CF"; rm -rf "$TMP"' EXIT
printf '\ntheorem nurlCertStaleProbe : (1 : Nat) = 2 := by decide\n' >> "$CF"
ST="$TMP/stale"; mkdir -p "$ST"; cp tools/ncore/certify/vec_push_len.nu "$ST/p.nu"
"$C" certify "$ST/p.nu" "${CA[@]}" > "$ST/out" 2>&1; src=$?
"$C" verify "$ST/p.cert" --formal "$ROOT/formal" > "$ST/vout" 2>&1; svrc=$?
cp "$TMP/Cert.lean.orig" "$CF"; trap 'rm -rf "$TMP"' EXIT
if [ "$src" != 0 ] && grep -q "formal/'s build of .*C.Cert.* is not its sources' and lake could not make it" "$ST/out" \
    && python3 - "$ST/p.cert/manifest.json" <<'EOF3'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if all(c["status"] not in ("proved", "validated") for c in m["claims"]) else 1)
EOF3
then ok "a formal/ source changed after its build: certify builds it again, and proves nothing on a build lake cannot make"
else bad "a formal/ source changed after its build: certify builds it again (rc $src)"; grep -iE "error|proved|formal/'s" "$ST/out" | head -5; fi
if grep -q "ok    the bundle names no machine's paths" "$ST/vout" && ! grep -rqF "$ROOT" "$ST/p.cert/manifest.json"; then
    ok "that bundle's reasons name no machine's path"
else bad "that bundle's reasons name no machine's path (verify rc $svrc)"; grep -F "$ROOT" "$ST/p.cert/manifest.json" | head -3; grep FAIL "$ST/vout" | head -3; fi
if "$C" verify "$TMP/progs/vec_push_len/vec_push_len.cert" --formal "$ROOT/formal" > "$ST/v2" 2>&1; then
    ok "C/Cert.lean put back: the build is the tree's again, and a fresh bundle verifies"
else bad "C/Cert.lean put back: a fresh bundle verifies"; grep FAIL "$ST/v2" | head -3; fi
# A run that cannot have formal/'s build lock builds nothing (AGORA-1127):
# a formal/ (links to the real tree's files) whose .lake/ takes no new file
# while .lake/build/'s directories stay writable, with no lock file and
# D.EmbCert's build gone. Lake could write the build there, and two runs
# would build it at once: the run does not build it, says why, and checks
# the rest without Drops.lean. With the build there, nothing is stale and
# the run without the lock embeds as before.
LB="$TMP/lockless"; mkdir -p "$LB"; F3="$LB/formal"; cp -rs "$ROOT/formal" "$F3"
rm -f "$F3/.lake/nurl-cert-build.lock"
cp tools/ncore/certify/while_loop_summing.nu "$LB/p.nu"
chmod 555 "$F3/.lake"
if ( : > "$F3/.lake/probe" ) 2> /dev/null; then
    rm -f "$F3/.lake/probe"; chmod 755 "$F3/.lake"
    ok "(skipped: a .lake/ of mode 555 takes new files here, as root's does)"
else
    "$C" certify "$LB/p.nu" --nurlc "$NURLC" --formal "$F3" --out "$LB/fresh.cert" > "$LB/fresh.out" 2>&1; frc=$?
    find "$F3/.lake/build" -path "*/D/EmbCert.*" -exec rm -f {} +
    "$C" certify "$LB/p.nu" --nurlc "$NURLC" --formal "$F3" --out "$LB/stale.cert" > "$LB/stale.out" 2>&1; lrc=$?
    chmod 755 "$F3/.lake"
    if [ "$frc" = 0 ] && grep -q "embedded: 1/1 validated" "$LB/fresh.out"; then
        ok "no build lock, the build the tree's: nothing is built and the function embeds"
    else bad "no build lock, the build the tree's: the function embeds (rc $frc)"; grep -i "cannot lock\|embedded" "$LB/fresh.out" | head -3; fi
    if [ "$lrc" = 0 ] && [ -z "$(find "$F3/.lake/build" -path "*/D/EmbCert.olean")" ] \
        && grep -q "cannot lock formal/.lake/nurl-cert-build.lock, which keeps two builds of formal/ apart (.*), and without it nothing is built: lake build --no-build exited 3" "$LB/stale.out" \
        && grep -q "Cert.drops_safe not proved" "$LB/stale.out" && grep -q "M.safe proved" "$LB/stale.out"; then
        ok "no build lock, a module stale: it is not built unlocked, the run says why and checks the rest"
    else bad "no build lock, a module stale: it is not built unlocked (rc $lrc)"; grep -i "cannot lock\|embedded\|proved" "$LB/stale.out" | head -4; fi
fi
rm -rf "$LB"
fi

if part C; then   # (to the next `if part`)
echo "== 3f. F.model: the functional model in the bundle (AGORA-1022)"
FM="$TMP/fmodel"; mkdir -p "$FM"
cat > "$FM/fm.nu" <<'EOF'
@ step i n → i {
    ? == % n 2 0 { ^ / n 2 } {}
    ^ + * 3 n 1
}

@ main → i {
    : ~ i n 7
    : ~ i k 0
    ~ > n 1 { = n ( step n ) = k + k 1 }
    ( nurl_println_int k )
    ^ 0
}
EOF
( cd "$FM" && "$C" certify fm.nu --out nomodel.cert "${CA[@]}" ) > "$FM/out0" 2>&1
if [ ! -e "$FM/nomodel.cert/Model.lean" ] && grep -q '"reason": "not asked for (certify --model)"' "$FM/nomodel.cert/manifest.json" \
    && "$C" verify "$FM/nomodel.cert" --formal "$ROOT/formal" --root "$FM" > /dev/null 2>&1; then
    ok "without --model, F.model is open (not asked for) and the bundle verifies"
else bad "without --model, F.model is open (not asked for) and the bundle verifies"; sed 's/^/        /' "$FM/out0"; fi
( cd "$FM" && "$C" certify fm.nu --model "${CA[@]}" ) > "$FM/out" 2>&1
if [ -e "$FM/fm.cert/Model.lean" ] && [ -e "$FM/fm.cert/Model.core" ] && python3 - "$FM/fm.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
f = [c for c in m["claims"] if c["id"] == "F.model"]
sys.exit(0 if len(f) == 1 and f[0]["status"] == "proved" and f[0] is m["claims"][-1] else 1)
EOF
then ok "an integer program's bundle states F.model, proved (Model.core, Model.lean)"
else bad "an integer program's bundle states F.model, proved"; sed 's/^/        /' "$FM/out"; fi
if "$C" verify "$FM/fm.cert" --formal "$ROOT/formal" --root "$FM" > "$FM/v" 2>&1 && grep -q "ok    Lean proves pv_cert, vp_erase and Prog.model_main_eq" "$FM/v"; then
    ok "verify proves F.model's theorems again"
else bad "verify proves F.model's theorems again"; grep FAIL "$FM/v" | head -5; fi
# (AGORA-1253) A mutable cursor (`: ~ s c b`) over an immutable alias of an
# owned raw text (`: s b a`, a view of it) is a copy of that view in the
# term: `.borrow` takes a buffer of the binding's own, which a view is not.
# Certified, its term built by the kernel. (Not a corpus program: tv does not
# know the null nurlc stores into the cursor's owner slot through a load.)
mkdir -p "$FM/cursor"; cp packages/nurl-cert/tests/raw_alias_read_through_a_cursor.nu "$FM/cursor/"
( cd "$FM/cursor" && "$C" certify raw_alias_read_through_a_cursor.nu "${CA[@]}" ) > "$FM/cursor/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^accepted" "$FM/cursor/out" && grep -q "term: Cert.elab" "$FM/cursor/out" \
    && "$C" verify "$FM/cursor/raw_alias_read_through_a_cursor.cert" --formal "$ROOT/formal" --root "$FM/cursor" > "$FM/cursor/v" 2>&1; then
    ok "a mutable cursor over a raw alias (a view) is a copy of the view: certified, Cert.elab (AGORA-1253)"
else bad "a mutable cursor over a raw alias certifies (AGORA-1253, rc $rc)"; sed 's/^/        /' "$FM/cursor/out" | head -6; fi
# (AGORA-1263) A call's owned result bound to a core temporary and moved
# into its binding: main is placed in its graph (Cert.drops_embedded).
mkdir -p "$FM/callmove"; cp packages/nurl-cert/tests/call_result_moved_into_its_binding.nu "$FM/callmove/"
( cd "$FM/callmove" && "$C" certify call_result_moved_into_its_binding.nu "${CA[@]}" ) > "$FM/callmove/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^-- embedded: _nurl_main " "$FM/callmove/call_result_moved_into_its_binding.cert/Drops.lean" \
    && "$C" verify "$FM/callmove/call_result_moved_into_its_binding.cert" --formal "$ROOT/formal" --root "$FM/callmove" > "$FM/callmove/v" 2>&1; then
    ok "Phase D: a call's result moved into its binding: main placed in its graph, the bundle verifies (AGORA-1263)"
else bad "Phase D: a call's result moved into its binding embeds (AGORA-1263, rc $rc)"; grep "embedded" "$FM/callmove/out" "$FM/callmove/call_result_moved_into_its_binding.cert/Drops.lean" 2>/dev/null | head -4; fi
# (AGORA-1263) Branches whose arms change only numbers compile to empty
# diamonds: placed in place, both arms from the same point.
mkdir -p "$FM/brs"; cp packages/nurl-cert/tests/branches_with_scalar_arms.nu "$FM/brs/"
( cd "$FM/brs" && "$C" certify branches_with_scalar_arms.nu "${CA[@]}" ) > "$FM/brs/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^-- embedded: __nurl_fn.pick " "$FM/brs/branches_with_scalar_arms.cert/Drops.lean" \
    && "$C" verify "$FM/brs/branches_with_scalar_arms.cert" --formal "$ROOT/formal" --root "$FM/brs" > "$FM/brs/v" 2>&1; then
    ok "Phase D: branches with arms of numbers only, placed in place: pick in its graph, the bundle verifies (AGORA-1263)"
else bad "Phase D: branches with arms of numbers only embed (AGORA-1263, rc $rc)"; grep "embedded" "$FM/brs/out" "$FM/brs/branches_with_scalar_arms.cert/Drops.lean" 2>/dev/null | head -4; fi
# (AGORA-1269) A Vec parameter changed in place (A2's `inout`) is no
# borrow the callee's graph holds: its `.ctl` loop body is placed.
mkdir -p "$FM/inoutpar"; cp packages/nurl-cert/tests/vec_changed_in_place_by_a_loop.nu "$FM/inoutpar/"
( cd "$FM/inoutpar" && "$C" certify vec_changed_in_place_by_a_loop.nu "${CA[@]}" ) > "$FM/inoutpar/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^-- embedded: __nurl_fn.halve_all.ctl " "$FM/inoutpar/vec_changed_in_place_by_a_loop.cert/Drops.lean" \
    && "$C" verify "$FM/inoutpar/vec_changed_in_place_by_a_loop.cert" --formal "$ROOT/formal" --root "$FM/inoutpar" > "$FM/inoutpar/v" 2>&1; then
    ok "Phase D: a Vec parameter changed in place: its .ctl loop body placed in its graph, the bundle verifies (AGORA-1269)"
else bad "Phase D: a Vec parameter changed in place embeds (AGORA-1269, rc $rc)"; grep "embedded" "$FM/inoutpar/out" "$FM/inoutpar/vec_changed_in_place_by_a_loop.cert/Drops.lean" 2>/dev/null | head -4; fi
# (AGORA-1269, review of github#2844) A parameter changed through its handle
# is no value of the callee's: handed to a sink, or handed back as its own,
# in a mutant of the compiled code, tv refuses it (as when it was lent).
mkdir -p "$FM/inoutmut"
cp packages/nurl-cert/tests/inout_param_handed_to_a_sink.nu packages/nurl-cert/tests/inout_param_handed_back.nu \
    packages/nurl-cert/tests/inout_param_stored_then_handed_back.nu "$FM/inoutmut/"
if "$NURLC" "$FM/inoutmut/inout_param_handed_to_a_sink.nu" > "$FM/inoutmut/p.ll" 2> /dev/null \
    && "$NURLC" --emit-core "$FM/inoutmut/inout_param_handed_to_a_sink.nu" > "$FM/inoutmut/p.core" 2> /dev/null \
    && "$NURLC" "$FM/inoutmut/inout_param_handed_back.nu" > "$FM/inoutmut/q.ll" 2> /dev/null \
    && "$NURLC" --emit-core "$FM/inoutmut/inout_param_handed_back.nu" > "$FM/inoutmut/q.core" 2> /dev/null \
    && "$NURLC" "$FM/inoutmut/inout_param_stored_then_handed_back.nu" > "$FM/inoutmut/u.ll" 2> /dev/null \
    && "$NURLC" --emit-core "$FM/inoutmut/inout_param_stored_then_handed_back.nu" > "$FM/inoutmut/u.core" 2> /dev/null \
    && python3 - "$FM/inoutmut" <<'EOF2'
import sys
d = sys.argv[1]
src = open(d + "/p.ll").read()
i = src.index("define void @__nurl_fn.halve_all.ctl("); j = src.index("\n}\n", i)
body = src[i:j]
assert body.count("  ret void") == 1
open(d + "/m_sink.ll", "w").write(src[:i] + body.replace("  ret void", "  %xsink = call i64 @__nurl_fn.eat(%Vec__i64 %.fb)\n  ret void") + src[j:])
src = open(d + "/q.ll").read()
i = src.index("define %Vec__i64 @__nurl_fn.touch("); j = src.index("\n}\n", i)
body = src[i:j]
import re
r = re.search(r"  ret %Vec__i64 (%r\d+)", body)
slot = re.search(r"store %Vec__i64 %\.v, %Vec__i64\* (%r\d+)", body).group(1)
open(d + "/m_back.ll", "w").write(src[:i] + body.replace(r.group(0), "  %rpar = load %Vec__i64, %Vec__i64* " + slot + "\n  ret %Vec__i64 %rpar") + src[j:])
# (review of github#2844) the parameter's value stored into the local's
# flagged slot in its place, the flag set, the slot loaded and returned
src = open(d + "/u.ll").read()
i = src.index("define %Vec__i64 @__nurl_fn.touch("); j = src.index("\n}\n", i)
body = "\n".join(l for l in src[i:j].split("\n") if not l.startswith(";"))
par = re.search(r"(%r\d+) = load %Vec__i64, %Vec__i64\* %r\d+\n  %r\d+ = getelementptr", body).group(1)
st = re.search(r"  store %Vec__i64 (%r\d+), %Vec__i64\* (%r\d+)\n  store i1 true, i1\* (%r\d+)", body)
dr = re.search(r"  (%r\d+) = load i1, i1\* " + re.escape(st.group(3)) + r"\n  call void @__dropif_Vec__i64\(i1 (%r\d+), ptr " + re.escape(st.group(2)) + r"\)\n  ret %Vec__i64 (%r\d+)", body)
b = body.replace(st.group(0), st.group(0).replace("store %Vec__i64 " + st.group(1) + ",", "store %Vec__i64 " + par + ","))
b = b.replace(dr.group(0), "  %rq = load %Vec__i64, %Vec__i64* " + st.group(2) + "\n  store i1 0, i1* " + st.group(3) + "\n" + dr.group(0).replace("ret %Vec__i64 " + dr.group(3), "ret %Vec__i64 %rq"))
assert b != body
# (no sink on the way: the `c` arm's hand-over of the slot to `eat` is taken
# out, so only the return can refuse it - review of github#2844)
ek = re.search(r"  (%r\d+) = load %Vec__i64, %Vec__i64\* " + re.escape(st.group(2)) + r"\n  store i1 0, i1\* " + re.escape(st.group(3)) + r"\n  %r\d+ = call i64 @__nurl_fn\.eat\(%Vec__i64 \1\)\n", b)
b = b.replace(ek.group(0), "")
assert "@__nurl_fn.eat" not in b
open(d + "/m_local.ll", "w").write(src[:i] + b + src[j:])
# (review of github#2844) …and the same with the flag never set: the store
# alone, then the load and the return
b2 = b.replace("\n  store i1 true, i1* " + st.group(3) + "\n", "\n", 1)
assert b2 != b
open(d + "/m_noflag.ll", "w").write(src[:i] + b2 + src[j:])
# …and into touch2's unconditional slot after its release
src = open(d + "/u.ll").read()
i = src.index("define %Vec__i64 @__nurl_fn.touch2("); j = src.index("\n}\n", i)
body = "\n".join(l for l in src[i:j].split("\n") if not l.startswith(";"))
par = re.search(r"(%r\d+) = load %Vec__i64, %Vec__i64\* %r\d+\n  %r\d+ = getelementptr", body).group(1)
dr = re.search(r"  call void @__dropif_Vec__i64\(i1 true, ptr (%r\d+)\)\n  ret %Vec__i64 (%r\d+)", body)
b = body.replace(dr.group(0), dr.group(0).split("\n")[0] + "\n  store %Vec__i64 " + par + ", %Vec__i64* " + dr.group(1) + "\n  %rq = load %Vec__i64, %Vec__i64* " + dr.group(1) + "\n  ret %Vec__i64 %rq")
assert b != body
open(d + "/m_uncond.ll", "w").write(src[:i] + b + src[j:])
# (review of github#2844) a join of the parameter's value with the local's
# unwritten slot, in both orders of its arms: the state the walk keeps at
# the join holds the changed parameter's mark either way
head = body[:body.index("\n", body.index("vec_put_loc__i64"))]
sl = dr.group(1)
for name, (x, y) in (("m_ej1", ("ja", "jb")), ("m_ej2", ("jb", "ja"))):
    b = head + ("\n  %jc = icmp eq i64 1, 1\n  br i1 %jc, label %" + x + ", label %" + y + "\n"
        "ja:\n  store %Vec__i64 " + par + ", %Vec__i64* " + sl + "\n  br label %jj\njb:\n  br label %jj\n"
        "jj:\n  %rq = load %Vec__i64, %Vec__i64* " + sl + "\n  ret %Vec__i64 %rq\n"
        "dead:\n  call void @__dropif_Vec__i64(i1 true, ptr " + sl + ")\n  ret %Vec__i64 %rq")
    open(d + "/" + name + ".ll", "w").write(src[:i] + b + src[j:])
EOF2
then
    o1=$("$C" tv "$FM/inoutmut/m_sink.ll" --sums "$FM/inoutmut/p.core" --verbose 2>&1)
    o2=$("$C" tv "$FM/inoutmut/m_back.ll" --sums "$FM/inoutmut/q.core" --verbose 2>&1)
    o3=$("$C" tv "$FM/inoutmut/m_local.ll" --sums "$FM/inoutmut/u.core" --verbose 2>&1)
    o4=$("$C" tv "$FM/inoutmut/u.ll" --sums "$FM/inoutmut/u.core" --verbose 2>&1)
    o5=$("$C" tv "$FM/inoutmut/m_uncond.ll" --sums "$FM/inoutmut/u.core" --verbose 2>&1)
    o8=$("$C" tv "$FM/inoutmut/m_noflag.ll" --sums "$FM/inoutmut/u.core" --fn __nurl_fn.touch --verbose 2>&1)
    o6=$("$C" tv "$FM/inoutmut/m_ej1.ll" --sums "$FM/inoutmut/u.core" --fn __nurl_fn.touch2 --verbose 2>&1)
    o7=$("$C" tv "$FM/inoutmut/m_ej2.ll" --sums "$FM/inoutmut/u.core" --fn __nurl_fn.touch2 --verbose 2>&1)
    if grep -q "^mismatch: __nurl_fn.halve_all.ctl value handed to sink" <<< "$o1" \
        && grep -q "^mismatch: __nurl_fn.touch returns a parameter it only borrows as its own" <<< "$o2" \
        && grep -q "^mismatch: __nurl_fn.touch " <<< "$o3" && ! grep -q "value handed to sink" <<< "$o3" && ! grep -q "touch" <<< "$o4" \
        && grep -q "^mismatch: __nurl_fn.touch2 returns a parameter it only borrows as its own" <<< "$o5" \
        && grep -q "^mismatch: __nurl_fn.touch2 returns a parameter it only borrows as its own" <<< "$o6" \
        && grep -q "^mismatch: __nurl_fn.touch2 returns a parameter it only borrows as its own" <<< "$o7" \
        && grep -q "^mismatch: __nurl_fn.touch returns a parameter it only borrows as its own" <<< "$o8"; then
        ok "tv: a parameter changed through its handle handed to a sink, back as the callee's own, or back through a local's slot (flagged or not, its flag set or never, or joined with an unwritten one in either order), is refused (AGORA-1269)"
    else bad "tv: a changed parameter handed to a sink or back is refused (AGORA-1269)"; grep -E "halve_all|touch|^validated" <<< "$o1$o2$o3$o4$o5$o6$o7$o8" | head -10; fi
else bad "tv: the changed-parameter mutants are made (AGORA-1269)"; fi
# (AGORA-1258) Slots nurlc gives no drop flag, because it always moves
# their value out (a local returned on one path, an option's and a result's
# join slot, a local moved into one, a match arm's payload slot): tv walks
# a function refused for such a slot again with each one in the graph,
# released by no operation, and keeps that graph where D's checker proves
# every path hands its value on. Before, every such function was
# unsupported. One the model cannot follow stays refused, never a mismatch:
# json_int, whose String goes into its enum through `ptrtoint`.
mkdir -p "$FM/unflagged"; cp packages/nurl-cert/tests/unflagged_slots_moved_out.nu "$FM/unflagged/"
( cd "$FM/unflagged" && "$C" certify unflagged_slots_moved_out.nu "${CA[@]}" ) > "$FM/unflagged/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "drops: Drops.lean (4/4 own functions proved-path-model)" "$FM/unflagged/out" \
    && python3 - "$FM/unflagged/unflagged_slots_moved_out.cert/manifest.json" <<'EOF2'
import json, sys
fs = json.load(open(sys.argv[1]))["coverage"]["functions"]
sys.exit(0 if sorted(f["name"] for f in fs if f.get("binary") == "proved-path-model") == ["greet", "main", "mk", "pick"] else 1)
EOF2
then
    if "$C" verify "$FM/unflagged/unflagged_slots_moved_out.cert" --formal "$ROOT/formal" --root "$FM/unflagged" > "$FM/unflagged/v" 2>&1; then
        ok "tv: slots with no drop flag whose value is always moved out are in the graph: 4/4 functions proved-path-model, the bundle verifies (AGORA-1258)"
    else bad "tv: slots with no drop flag: the bundle verifies (AGORA-1258)"; grep FAIL "$FM/unflagged/v" | head -5; fi
else bad "tv: slots with no drop flag whose value is always moved out are in the graph (AGORA-1258, rc $rc)"; sed 's/^/        /' "$FM/unflagged/out" | tail -4; fi
# (AGORA-1258, review of github#2824) The payload view's slot names its
# owner's block: main's binary with the result released before the view is
# read, or released and given a new value before it (each a use after free,
# made from the certified program's own LLVM), is refused, not validated.
UL="$FM/unflagged/unflagged_slots_moved_out.cert"
if [ -s "$UL/Program.ll" ] && python3 - "$UL/Program.ll" "$FM/unflagged/uaf.ll" "$FM/unflagged/uaf2.ll" <<'EOF2'
import re, sys
src = open(sys.argv[1]).read()
i = src.index("define i64 @_nurl_main()")
j = src.index("arm_2:", i); k = src.index("next_3:", j)
arm = src[j:k]
d = re.search(r"  call void @__dropif___opt\.String\.Fault\(i1 true, ptr %r\d+\)\n", arm).group(0)
arm2 = arm.replace(d, "")
loads = [m.start() for m in re.finditer(r"  %r\d+ = load %String, %String\* %r\d+\n", arm2)]
arm2 = arm2[:loads[1]] + d + arm2[loads[1]:]
open(sys.argv[2], "w").write(src[:j] + arm2 + src[k:])
# (the owner released and given a new value right after the view's store)
own = re.search(r"ptr (%r\d+)\)", d).group(1)
st = re.search(r"  store %String %r\d+, %String\* %r\d+\n", arm).group(0)
ty = "{ i1, %String, %Fault }"
again = d + "  %rre = call " + ty + " @__nurl_fn.greet(i64 3)\n  store " + ty + " %rre, " + ty + "* " + own + "\n"
open(sys.argv[3], "w").write(src[:j] + arm.replace(st, st + again, 1) + src[k:])
EOF2
then
    out=$("$C" tv "$FM/unflagged/uaf.ll" --sums "$UL/Program.core" --verbose 2>&1)
    out2=$("$C" tv "$FM/unflagged/uaf2.ll" --sums "$UL/Program.core" --verbose 2>&1)
    if grep -q "unsupported: _nurl_main: an owning slot %r[0-9]* with no drop flag" <<< "$out" && grep -q "mismatch 0$" <<< "$out" \
        && grep -q "unsupported: _nurl_main: an owning slot %r[0-9]* with no drop flag" <<< "$out2" && grep -q "mismatch 0$" <<< "$out2"; then
        ok "tv: a payload view read after its owner's release, or after the owner is given a new value, is refused, not validated (AGORA-1258)"
    else bad "tv: a payload view read after its owner's release or replacement is refused (AGORA-1258)"; grep -E "_nurl_main|^validated" <<< "$out$out2" | head -4; fi
else bad "tv: the payload-view mutant is made (AGORA-1258)"; fi
mkdir -p "$FM/unflagged_json"
printf '$ `stdlib/ext/json.nu`\n@ main → i {\n    : Json a ( json_int 3 )\n    ^ 0\n}\n' > "$FM/unflagged_json/j.nu"
if "$NURLC" "$FM/unflagged_json/j.nu" > "$FM/unflagged_json/j.ll" 2> /dev/null \
    && "$NURLC" --emit-core "$FM/unflagged_json/j.nu" > "$FM/unflagged_json/j.core" 2> /dev/null; then
    # (AGORA-1990) its String goes into the enum as a word (`ptrtoint`), which the walk
    # follows: validated, and with the String released too, or left out of the enum, not
    JI='/^define .*@__nurl_fn.json_int(/,/^}/'
    js=$(sed -n "$JI p" "$FM/unflagged_json/j.ll" | grep -om1 'store %String %r[0-9]*, %String\* %r[0-9]*' | grep -o '%r[0-9]*$')
    sed "$JI s/^  ret /  call void @__dropif_String(i1 true, ptr $js)\n&/" "$FM/unflagged_json/j.ll" > "$FM/unflagged_json/twice.ll"
    sed "$JI s/^  ret %Json .*/  ret %Json zeroinitializer/" "$FM/unflagged_json/j.ll" > "$FM/unflagged_json/lost.ll"
    jt() { "$C" tv "$FM/unflagged_json/$1.ll" --sums "$FM/unflagged_json/j.core" --fn __nurl_fn.json_int 2>&1 | tail -1; }
    if [ -n "$js" ] && [ "$(jt j)" = "validated 1, unsupported 0, mismatch 0" ] && [[ "$(jt twice)" == "validated 0, "* ]] && [[ "$(jt lost)" == "validated 0, "* ]] \
        && ! cmp -s "$FM/unflagged_json/j.ll" "$FM/unflagged_json/twice.ll" && ! cmp -s "$FM/unflagged_json/j.ll" "$FM/unflagged_json/lost.ll"; then
        ok "tv: a String moved into an enum's word (json_int) is followed; released as well, or lost, it is not validated (AGORA-1258, AGORA-1990)"
    else bad "tv: a String moved into an enum's word (json_int): $(jt j); released too: $(jt twice); lost: $(jt lost) (AGORA-1258, AGORA-1990)"; fi
else bad "tv: the json_int program compiles (AGORA-1258)"; fi
# (AGORA-1256) Result literals with owned payloads, an ok of a String and an
# error of a struct holding one (`.inr`/`.inl` of the payload, `sum E T`):
# certified, every function proved, the term built by the kernel. (A test
# of the translation: its slots with no drop flag are AGORA-1258's,
# unflagged_slots_moved_out below.)
mkdir -p "$FM/result"; cp packages/nurl-cert/tests/result_carrying_owned_text.nu "$FM/result/"
( cd "$FM/result" && "$C" certify result_carrying_owned_text.nu "${CA[@]}" ) > "$FM/result/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "^accepted" "$FM/result/out" && grep -q "M.safe proved" "$FM/result/out" \
    && grep -q "term: Cert.elab" "$FM/result/out" \
    && "$C" verify "$FM/result/result_carrying_owned_text.cert" --formal "$ROOT/formal" --root "$FM/result" > "$FM/result/v" 2>&1; then
    ok "result literals of owned payloads (an ok String, an error struct holding one): M.safe proved, Cert.elab (AGORA-1256)"
else bad "result literals of owned payloads certify (AGORA-1256, rc $rc)"; sed 's/^/        /' "$FM/result/out" | head -6; fi
# (AGORA-1253) A literal aliased twice (`: s b a`, `: s c b`): each alias a
# view of the literal's text, and the copy of a lent view (`c`) runs in F's
# value layer as A2's `EvalR.copy`, so F.model is proved. With F copying only
# a flat lent value, as before, its run got stuck and the model was refuted.
mkdir -p "$FM/alias"; cp tools/ncore/certify/literal_aliased_twice_then_read.nu "$FM/alias/"
( cd "$FM/alias" && "$C" certify literal_aliased_twice_then_read.nu --model "${CA[@]}" ) > "$FM/alias/out" 2>&1
if python3 - "$FM/alias/literal_aliased_twice_then_read.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
f = [c for c in m["claims"] if c["id"] == "F.model"]
sys.exit(0 if len(f) == 1 and f[0]["status"] == "proved" else 1)
EOF
then
    if "$C" verify "$FM/alias/literal_aliased_twice_then_read.cert" --formal "$ROOT/formal" --root "$FM/alias" > "$FM/alias/v" 2>&1 \
        && grep -q "ok    Lean proves pv_cert, vp_erase and Prog.model_main_eq" "$FM/alias/v"; then
        ok "a literal aliased twice: F.model proved, the copy of a lent view run by F (AGORA-1253)"
    else bad "a literal aliased twice: its F.model bundle verifies (AGORA-1253)"; grep FAIL "$FM/alias/v" | head -5; fi
else bad "a literal aliased twice: F.model proved (AGORA-1253)"; sed 's/^/        /' "$FM/alias/out" | head -12; fi
fm_fail() {  # NAME CHECK-TEXT: verify of $FM/w fails and names the check
    out="$("$C" verify "$FM/w" --formal "$ROOT/formal" --root "$FM" 2>&1)"; rc=$?
    if [ "$rc" != 0 ] && printf '%s\n' "$out" | grep -q "FAIL  .*$2"; then ok "$1"
    else bad "$1 (verify rc $rc; expected a FAIL naming: $2)"; printf '%s\n' "$out" | grep FAIL | sed 's/^/        /'; fi
}
rm -rf "$FM/w"; cp -r "$FM/fm.cert" "$FM/w"
sed -i 's/\(let mut v[0-9]*\) : Nat := 7$/\1 : Nat := 8/' "$FM/w/Model.lean"
grep -q ": Nat := 8$" "$FM/w/Model.lean" || bad "the model edit applied"
fm_fail "Model.lean's model edited" "Model.lean is the one fmodel writes of Model.core"
rm -rf "$FM/w"; cp -r "$FM/fm.cert" "$FM/w"
python3 - "$FM/w/manifest.json" <<'EOF'
import json, sys
p = sys.argv[1]; m = json.load(open(p))
m["claims"][-1]["status"] = "open"
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF
fm_fail "F.model's status edited (proved → open)" "F.model is proved, as Lean reports"
rm -rf "$FM/w"; cp -r "$FM/fm.cert" "$FM/w"; rm "$FM/w/Model.lean"
fm_fail "Model.lean removed beside a proved F.model" "Model.lean hashes as recorded"
# A Model.lean that fails its checks is never elaborated: a command
# appended to it would run in Lean (here: write a marker file).
rm -rf "$FM/w"; cp -r "$FM/fm.cert" "$FM/w"; rm -f "$FM/lean_ran"
printf '\n#eval (IO.FS.writeFile "%s" "ran" : IO Unit)\n' "$FM/lean_ran" >> "$FM/w/Model.lean"
fm_fail "a command appended to Model.lean" "Model.lean hashes as recorded"
if [ ! -e "$FM/lean_ran" ] \
    && printf '%s\n' "$out" | grep -q "FAIL  Lean proves pv_cert, vp_erase and Prog.model_main_eq (Model.lean) on the standard axioms: not run: Model.lean or Model.core was rejected above"; then
    ok "a rejected Model.lean never reaches Lean"
else bad "a rejected Model.lean never reaches Lean"; printf '%s\n' "$out" | grep FAIL | sed 's/^/        /'; fi
# --rebuild makes Model.core from the sources again (--emit-core=values)
if "$C" verify "$FM/fm.cert" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" --root "$FM" > "$FM/vr" 2>&1 \
    && grep -q "ok    --rebuild: nurlc makes Model.core from the sources again" "$FM/vr"; then
    ok "--rebuild: a fresh bundle's Model.core is its source's"
else bad "--rebuild: a fresh bundle's Model.core is its source's"; grep FAIL "$FM/vr" | head -5; fi
# A bundle whose Model.core and Model.lean are another program's, their
# hashes made to match: every other check holds (the model is a proved one,
# fmodel's of that Model.core), and only --rebuild ties Model.core to the
# sources.
mkdir -p "$FM/r2"; sed 's/: ~ i n 7/: ~ i n 9/' "$FM/fm.nu" > "$FM/r2/fm.nu"
( cd "$FM/r2" && "$C" certify fm.nu --model "${CA[@]}" ) > "$FM/r2/out" 2>&1
rm -rf "$FM/w"; cp -r "$FM/fm.cert" "$FM/w"; cp "$FM/r2/fm.cert/Model.core" "$FM/r2/fm.cert/Model.lean" "$FM/w/"
python3 - "$FM/w" <<'EOF'
import hashlib, json, sys
d = sys.argv[1]; p = d + "/manifest.json"; m = json.load(open(p))
for f, k in (("Model.core", "model_core"), ("Model.lean", "model_lean")):
    m["hashes"][k] = hashlib.sha256(open(d + "/" + f, "rb").read()).hexdigest()
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF
cmp -s "$FM/w/Model.core" "$FM/fm.cert/Model.core" && bad "the other program's Model.core differs"
out="$("$C" verify "$FM/w" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" --root "$FM" 2>&1)"; rc=$?
if [ "$rc" != 0 ] && printf '%s\n' "$out" | grep -q "FAIL  --rebuild: nurlc makes Model.core from the sources again"; then
    ok "--rebuild: a Model.core that is not the sources' fails"
else bad "--rebuild: a Model.core that is not the sources' fails (verify rc $rc)"; printf '%s\n' "$out" | grep FAIL | sed 's/^/        /'; fi

echo "== 3h. F.defined, step 1: the places a program can stop with an error (AGORA-1023)"
PP="$TMP/panics"; mkdir -p "$PP"
pp_list() {  # SRC -> $PP/<name>.pp, the list with nurlc's answers
    b="$(basename "$1" .nu)"
    NURL_STDLIB="$ROOT" "$NURLC" --emit-core=values "$1" > "$PP/$b.core" 2> /dev/null \
        && names="$("$C" panics "$PP/$b.core" --foreign)" \
        && NURL_STDLIB="$ROOT" "$NURLC" --may-panic="$names" > "$PP/$b.ans" \
        && "$C" panics "$PP/$b.core" "$PP/$b.ans" > "$PP/$b.pp"
}
if ( cd "$ROOT" && pp_list examples/gcd.nu ) \
    && grep -qx 'panic point: examples/gcd.nu:18: a remainder by zero, or of the least value by -1, in main → gcd' "$PP/gcd.pp" \
    && grep -qx 'panic point: examples/gcd.nu:27: a division by zero, or of the least value by -1, in main → lcm' "$PP/gcd.pp" \
    && [ "$(grep -c '^panic point' "$PP/gcd.pp")" = 2 ] && grep -q '^F.defined: It can stop with an error only at the 2 panic points' "$PP/gcd.pp"; then
    ok "gcd.nu: its remainder and its division are listed, each with its chain from main, and nothing else"
else bad "gcd.nu: its remainder and its division are listed"; sed 's/^/        /' "$PP/gcd.pp"; fi
if ( cd "$ROOT" && pp_list examples/greetings.nu ) && ! grep -q '^panic point' "$PP/greetings.pp" \
    && grep -q '^F.defined: It never stops with an error' "$PP/greetings.pp"; then
    ok "greetings.nu: no place is listed, and the claim says it never stops with an error"
else bad "greetings.nu: no place is listed"; sed 's/^/        /' "$PP/greetings.pp"; fi
cat > "$PP/at.nu" <<'EOF'
$ `stdlib/core/vec.nu`

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    ^ ( vec_at [i] v 5 )
}
EOF
cat > "$PP/sh.nu" <<'EOF'
@ f i a i b → i { ^ + << a 3 >> a b }

@ main → i { ^ ( f 1 2 ) }
EOF
if pp_list "$PP/at.nu" && grep -q '^panic point: stdlib/core/vec.nu:[0-9]*: an index past the end (nurl_panic_index), in main → vec_at' "$PP/at.pp"; then
    ok "a vec_at: its index check in the standard library is listed, reached from main"
else bad "a vec_at: its index check is listed"; sed 's/^/        /' "$PP/at.pp"; fi
if pp_list "$PP/sh.nu" && [ "$(grep -c '^panic point' "$PP/sh.pp")" = 1 ] && grep -q ': a shift by the width or more, in main → f$' "$PP/sh.pp"; then
    ok "a shift by a constant below the width is not listed; one by a variable is"
else bad "a shift by a constant below the width is not listed; one by a variable is"; sed 's/^/        /' "$PP/sh.pp"; fi
# (a slice store checked inline beside a division in the same function: the
# division is listed by its statement, and the index check, which no
# statement row shows, is listed at the function all the same - AGORA-1189)
cat > "$PP/sx.nu" <<'EOF'
@ f [i xs i k i d → i {
    : i q / 10 d
    = . xs k q
    ^ q
}

@ main → i { : [i xs [i | 1] ^ ( f xs 1 1 ) }
EOF
if pp_list "$PP/sx.nu" && grep -q ': a division by zero, or of the least value by -1, in main → f$' "$PP/sx.pp" \
    && grep -q ': an index past the end of a slice (a checked read or store), in main → f$' "$PP/sx.pp"; then
    ok "a checked slice store beside a division: both are listed"
else bad "a checked slice store beside a division: both are listed"; sed 's/^/        /' "$PP/sx.pp"; fi
# (an `i8` shift: its constant count is an `i64` literal bound through a
# `conv i8`, as codegen narrows it (AGORA-1152), and is still seen as one)
cat > "$PP/sh8.nu" <<'EOF'
@ g i8 a i8 b → i8 { ^ + << a 3 >> a b }

@ main → i { ^ # i ( g # i8 1 # i8 2 ) }
EOF
if pp_list "$PP/sh8.nu" && grep -q ':: conv i8$' "$PP/sh8.core" && [ "$(grep -c '^panic point' "$PP/sh8.pp")" = 1 ] \
    && grep -q ': a shift by the width or more, in main → g$' "$PP/sh8.pp"; then
    ok "an i8 shift by a constant converted to i8 is not listed; one by a variable is"
else bad "an i8 shift by a constant converted to i8 is not listed; one by a variable is"; sed 's/^/        /' "$PP/sh8.pp"; fi
# (a u8 divided by the literal 200: the literal is an `i64` bound through a
# `conv u8`, and 200 is what a u8 holds of it - no guard, not listed; a
# zero divisor still is, and so is 256 cast to u8, which a u8 holds as 0
# (AGORA-1184))
cat > "$PP/dv8.nu" <<'EOF'
@ q u8 a → u8 { ^ / a 200 }
@ z u8 a → u8 { ^ / a 0 }
@ w u8 a → u8 { ^ / a # u8 256 }

@ main → i { ^ + + # i ( q # u8 250 ) # i ( z # u8 1 ) # i ( w # u8 1 ) }
EOF
if pp_list "$PP/dv8.nu" && grep -q ':: conv u8$' "$PP/dv8.core" && [ "$(grep -c '^panic point' "$PP/dv8.pp")" = 2 ] \
    && grep -q ': a division by zero, in main → z$' "$PP/dv8.pp" && grep -q ': a division by zero, in main → w$' "$PP/dv8.pp"; then
    ok "a u8 division by a literal 200 converted to u8 is not listed; by 0 and by 256 it is"
else bad "a u8 division by a literal 200 converted to u8 is not listed; by 0 and by 256 it is"; sed 's/^/        /' "$PP/dv8.pp" "$PP/dv8.core"; fi
# (the values IR computes as the binary does (AGORA-1152): an operand
# of another width is converted to the operator's type first, so the
# interpreter's `i8` shift of the literal 1 stops at a count of 8 as the
# binary does; a float computation keeps the plain form)
cat > "$PP/shw.nu" <<'EOF'
@ shift i8 count → i8 { ^ << 1 count }
@ fadd f a f b → f { ^ + a b }

@ main → i {
    ( nurl_println_int # i ( shift # i8 1 ) )
    ( nurl_println_int # i ( shift # i8 8 ) )
    ^ 0
}
EOF
if NURL_STDLIB="$ROOT" "$NURLC" --emit-core=values "$PP/shw.nu" > "$PP/shw.core" 2> /dev/null; then
    "$C" interp "$PP/shw.core" > "$PP/shw.out" 2> "$PP/shw.err"; shw_rc=$?
else shw_rc=x; fi
if [ "$shw_rc" != 0 ] && [ "$shw_rc" != x ] && [ "$(cat "$PP/shw.out")" = 2 ] && grep -q 'shift amount out of range' "$PP/shw.err"; then
    ok "the interpreter's i8 shift of the literal 1: 2 at count 1, a panic at count 8, as the binary"
else bad "the interpreter's i8 shift of the literal 1 (exit $shw_rc)"; sed 's/^/        /' "$PP/shw.out" "$PP/shw.err"; fi
if [ "$shw_rc" != x ] && awk '/^fn\tfadd\t/,/^endfn/' "$PP/shw.core" | grep -q ' scalar 2 ' \
    && ! awk '/^fn\tfadd\t/,/^endfn/' "$PP/shw.core" | grep -q '::'; then
    ok "a float addition keeps the plain scalar form, with no annotation"
else bad "a float addition keeps the plain scalar form"; awk '/^fn\tfadd\t/,/^endfn/' "$PP/shw.core" | sed 's/^/        /'; fi
# (an operand that is a field, at any depth, is converted as a whole
# variable is: `== . x a . x b` on an i8 -1 and a u8 255 compares equal
# bytes unsigned in the binary, and in the interpreter, which read the two
# fields at their own types, it compared -1 with 255)
cat > "$PP/fsg.nu" <<'EOF'
: P { i8 a u8 b }
: W { P p i8 c }

@ yes b v → i { ? v { ^ 1 } { ^ 0 } }

@ main → i {
    : P x @ P { # i8 -1 # u8 255 }
    : W w @ W { @ P { # i8 -1 # u8 255 } # i8 3 }
    ( nurl_println_int ( yes == . x a . x b ) )
    ( nurl_println_int ( yes < . x a . x b ) )
    ( nurl_println_int ( yes == . . w p a . . w p b ) )
    ( nurl_println_int # i >> . x a # u8 4 )
    ( nurl_println_int # i / . . w p a . x b )
    ^ 0
}
EOF
if NURL_STDLIB="$ROOT" "$NURLC" --emit-core=values "$PP/fsg.nu" > "$PP/fsg.core" 2> /dev/null; then
    "$C" interp "$PP/fsg.core" > "$PP/fsg.out" 2> "$PP/fsg.err"; fsg_rc=$?
else fsg_rc=x; fi
fsg_bin=x
( cd "$ROOT" && build_prog "$PP/fsg.nu" "$PP/fsg" ) > /dev/null 2>&1 && { "$PP/fsg$EXE" > "$PP/fsg.bin.out" 2>&1; fsg_bin=$?; }
if [ "$fsg_rc" = 0 ] && [ "$fsg_bin" = 0 ] && cmp -s "$PP/fsg.out" "$PP/fsg.bin.out" \
    && [ "$(tr -d '\r' < "$PP/fsg.out" | tr '\n' ' ')" = "1 0 1 15 1 " ] \
    && grep -q 'scalar 1 v[0-9]*/p/a :: conv u8$' "$PP/fsg.core"; then
    ok "fields of an i8 and a u8: the interpreter compares, shifts and divides them unsigned, as the binary"
else bad "fields of an i8 and a u8 compute as the binary (interp exit $fsg_rc, binary exit $fsg_bin)"; sed 's/^/        /' "$PP/fsg.out" "$PP/fsg.err" "$PP/fsg.bin.out" 2> /dev/null; fi
# (an IR whose operator reads operands of two types - the conv taken out of
# a comparison of an i8 and a u8 field, as nurlc wrote it before - is
# refused by the interpreter before main runs, naming the operator, the
# types, the function and the line, and by the functional model's
# translation, which takes the same IR whole: read at the first operand's
# type, it would compute what the binary does not)
cat > "$PP/fst.nu" <<'EOF'
: P { i8 a u8 b }

@ main → i {
    : P x @ P { # i8 -1 # u8 255 }
    : b e == . x a . x b
    : i q # i / . x a . x b
    ? e { ^ q } { ^ 7 }
}
EOF
if NURL_STDLIB="$ROOT" "$NURLC" --emit-core=values "$PP/fst.nu" > "$PP/fst.core" 2> /dev/null; then
    "$C" interp "$PP/fst.core" > /dev/null 2>&1; fst_rc=$?
    "$C" fmodel "$PP/fst.core" > /dev/null 2>&1; fst_frc=$?
    awk '/ scalar 1 v[0-9]+\/a :: conv u8$/ && !done { split($0, w, " "); src = w[5]; tmp = "v" w[2]; done = 1; next }
         done == 1 && index($0, " " tmp " ") { sub(" " tmp " ", " " src " "); done = 2 }
         { print }' "$PP/fst.core" > "$PP/fstx.core"
    "$C" interp "$PP/fstx.core" > "$PP/fstx.out" 2> "$PP/fstx.err"; fstx_rc=$?
    "$C" fmodel "$PP/fstx.core" > /dev/null 2> "$PP/fstx.ferr"; fstx_frc=$?
    # (the operand count read as the run reads it: `scalar 02` is two
    # operands too, and is refused the same (CodeRabbit on github#2680))
    sed -E 's/ scalar 2 (v[0-9]+\/a) / scalar 02 \1 /' "$PP/fstx.core" > "$PP/fsty.core"
    if grep -q ' scalar 02 ' "$PP/fsty.core"; then
        "$C" interp "$PP/fsty.core" > "$PP/fsty.out" 2> "$PP/fsty.err"; fsty_rc=$?
    else fsty_rc=x; fi
else fst_rc=x; fst_frc=x; fstx_rc=x; fstx_frc=x; fsty_rc=x; fi
if [ "$fst_rc" = 1 ] && [ "$fst_frc" = 0 ] && [ "$fstx_rc" = 3 ] && [ ! -s "$PP/fstx.out" ] \
    && grep -qE "^interp-unsupported: operands of another type than the operator's: eq i1 of i8 and u8, in main at .*fst\.nu:5$" "$PP/fstx.err" \
    && [ "$fstx_frc" = 2 ] && grep -q "operands of another type than the operator's: eq i1 of v[0-9]*/a (i8) and v[0-9]*/b (u8)" "$PP/fstx.ferr"; then
    ok "an operator on an i8 and a u8 with no conv: the interpreter and the model's translation refuse it, naming it"
else bad "an operator on an i8 and a u8 with no conv is refused (interp exit $fst_rc then $fstx_rc, fmodel exit $fst_frc then $fstx_frc)"; sed 's/^/        /' "$PP/fstx.out" "$PP/fstx.err" "$PP/fstx.ferr" 2> /dev/null; fi
if [ "$fsty_rc" = 3 ] && [ ! -s "$PP/fsty.out" ] \
    && grep -qE "^interp-unsupported: operands of another type than the operator's: eq i1 of i8 and u8, in main at .*fst\.nu:5$" "$PP/fsty.err"; then
    ok "the same operator with its operand count written 02: the interpreter refuses it too"
else bad "an operator whose count is written 02 is refused (interp exit $fsty_rc)"; sed 's/^/        /' "$PP/fsty.out" "$PP/fsty.err" 2> /dev/null; fi
# (a float cast to an integer beside a listed division (CodeRabbit on
# github#2636): the cast is a `conv i64` statement of its own and is
# listed by it, not only by the function's fallback, which the division's
# listing turns off)
cat > "$PP/fc.nu" <<'EOF'
@ f f x i n → i { ^ + / 10 n # i x }

@ main → i { ^ ( f 2.5 3 ) }
EOF
if pp_list "$PP/fc.nu" && grep -q ':: conv i64$' "$PP/fc.core" \
    && grep -q ': a conversion of a float to an integer, out of range, in main → f$' "$PP/fc.pp" \
    && grep -q ': a division by zero, or of the least value by -1, in main → f$' "$PP/fc.pp"; then
    ok "a float cast to an integer is listed beside a listed division"
else bad "a float cast to an integer is listed beside a listed division"; sed 's/^/        /' "$PP/fc.pp"; fi
# (a struct cast stored into a field, `assign v6/n use v3`, with a listed
# division beside it: the cast's inline check is listed, not lost under it)
cat > "$PP/fd.nu" <<'EOF'
: W { f v }
: D { i n }
@ f i a i b → i {
    : W w @ W { 1.5 }
    : ~ D d @ D { 0 }
    = . d n # i w
    ^ + . d n / a b
}

@ main → i { ^ ( f 6 2 ) }
EOF
if pp_list "$PP/fd.nu" && grep -q ': a conversion of a float to an integer, out of range, in main → f$' "$PP/fd.pp" \
    && grep -q ': a division by zero, or of the least value by -1, in main → f$' "$PP/fd.pp"; then
    ok "a struct of a float first field cast into a field is listed, beside a listed division"
else bad "a struct cast into a field is listed"; sed 's/^/        /' "$PP/fd.pp"; fi
# (a callee nurlc gave no answer for is listed, never taken as safe)
if "$C" panics "$PP/greetings.core" > "$PP/noans.pp" && grep -q "^panic point: .*a call to nurl_println_int, which can start a panic (nurlc gave no answer for it)" "$PP/noans.pp"; then
    ok "with no answers, every runtime call is listed as one that may panic"
else bad "with no answers, every runtime call is listed"; sed 's/^/        /' "$PP/noans.pp"; fi

# (AGORA-1934) a panic in code the compiler calls and no statement shows
cat > "$PP/hk.nu" <<'EOF'
: W { i n }
: Kit [T] { T held i n }

@ at_the_end i n → v { ( nurl_println_int / 100 n ) }

% Drop W { @ drop W w → v { ( at_the_end . w n ) } }

@ of_a_kit i n → v { ( nurl_println_int % 100 n ) }

@ Kit_drop [T] sink ( Kit T ) k → v { ( of_a_kit . k n ) }

@ main → i {
    : W w @ W { 0 }
    : ( Kit i ) kit @ ( Kit i ) { 1 0 }
    ^ 0
}
EOF
if pp_list "$PP/hk.nu" && grep -q ': a division by zero, or of the least value by -1, in drop__W → at_the_end$' "$PP/hk.pp" \
    && grep -q ': a remainder by zero, or of the least value by -1, in Kit_drop__i64 → of_a_kit$' "$PP/hk.pp"; then
    ok "a panic in a % Drop body, and one in a generic handle's hook, are listed"
else bad "a panic in a % Drop body, and one in a generic handle's hook, are listed"; sed 's/^/        /' "$PP/hk.pp"; fi

echo "== 3u. what no run enters is no part of the term (AGORA-1870)"
UR="$TMP/unreached"; mkdir -p "$UR"
cp packages/nurl-cert/tests/unreached_functions_left_out.nu packages/nurl-cert/tests/reached_through_no_call.nu "$UR/"
"$C" certify "$UR/unreached_functions_left_out.nu" "${CA[@]}" > "$UR/out" 2>&1; crc=$?
"$C" verify "$UR/unreached_functions_left_out.cert" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" > "$UR/vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$UR/out" && python3 - "$UR/unreached_functions_left_out.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
assert st == {"raw_of": "unreached", "lonely_too": "unreached", "lonely": "unreached", "twice": "proved", "main": "proved"}, st
assert m["coverage"]["unreached"] == 3 and m["coverage"]["proved"] == 2
assert [r["id"] for r in m["ledger"]].count("unreached-functions") == 1
assert m["claims"][0]["binary_status"] == "proved-path-model", m["claims"][0]
EOF
then ok "functions nothing reaches are named, and cost the program nothing"
else bad "functions nothing reaches are left out (certify rc $crc, verify rc $vrc)"; tail -5 "$UR/out" | sed 's/^/        /'; grep FAIL "$UR/vout" | sed 's/^/        /'; fi
# (a function that is called and marked as one no run enters, and one no run
# enters marked as proved)
urok=1
for e in "twice unreached" "lonely proved"; do
    rm -rf "$UR/w"; cp -r "$UR/unreached_functions_left_out.cert" "$UR/w"
    python3 - "$UR/w/manifest.json" $e <<'EOF'
import json, sys
p, n, to = sys.argv[1:]
m = json.load(open(p)); c = m["coverage"]
for f in c["functions"]:
    if f["name"] == n:
        c[f["status"]] -= 1; c[to] += 1; f["status"] = to
        f["reason"] = next((g["reason"] for g in c["functions"] if g["status"] == to and g["name"] != n), "")
open(p, "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF
    out="$("$C" verify "$UR/w" --formal "$ROOT/formal" 2>&1)" && urok=0
    printf '%s\n' "$out" | grep -q "FAIL  coverage.functions statuses" || urok=0
done
if [ "$urok" = 1 ]; then ok "verify: the functions named unreached are the walk's, no more and no fewer"
else bad "verify: the functions named unreached are the walk's"; fi
# (were the walk to miss a call, the term would not hide it)
sed '/^fn	twice	/,/^endfn$/d' "$UR/unreached_functions_left_out.cert/Program.core" \
    | sed '/^fn	raw_of	/,/^endfn$/d' > "$UR/cut.core"
"$C" translate "$UR/cut.core" > "$UR/cut.out" 2>&1; crc=$?
if [ "$crc" = 2 ] && grep -q "twice" "$UR/cut.out"; then ok "a term whose program calls a function left out is not made"
else bad "a term whose program calls a function left out is not made (rc $crc)"; tail -3 "$UR/cut.out" | sed 's/^/        /'; fi
"$C" certify "$UR/reached_through_no_call.nu" "${CA[@]}" > "$UR/rout" 2>&1
if python3 - "$UR/reached_through_no_call.cert/manifest.json" "$UR/function_with_no_term.cert/manifest.json" "$UR/function_with_no_term_starts_a_thread.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
un = [f["name"] for f in m["coverage"]["functions"] if f["status"] == "unreached"]
assert un == ["never"], un
EOF
then ok "what only a drop, a hook, a dyn impl, a held closure, a global's make or a library generic reaches is kept"
else bad "what no call names but a run enters is kept"; tail -3 "$UR/rout" | sed 's/^/        /'; fi

echo "== 3v. a function with no term costs the program what is above it, not its certificate (AGORA-1644)"
cp packages/nurl-cert/tests/function_with_no_term.nu packages/nurl-cert/tests/function_with_no_term_starts_a_thread.nu "$UR/"
nt="$UR/function_with_no_term"
"$C" certify "$nt.nu" "${CA[@]}" > "$UR/nt.out" 2>&1; crc=$?
"$C" verify "$nt.cert" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" > "$UR/nt.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$UR/nt.out" && grep -q "left out: 3 function" "$UR/nt.out" \
    && grep -q "C.CompletesOpen assumed P P' → C.AssumedOK (C.openA assumed P P') P'" "$nt.cert/Claims.lean" \
    && python3 - "$nt.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f for f in m["coverage"]["functions"]}
assert {n: f["status"] for n, f in st.items()} == {"raw_of": "unsupported", "shown": "unsupported", "total": "conditional",
    "filled": "conditional", "main": "unsupported"}, st
assert "it can not be assumed (type %u8*)" in st["raw_of"]["reason"], st["raw_of"]
assert "as raw_of, which it calls or hands on, is none" in st["shown"]["reason"], st["shown"]
ids = [r["id"] for r in m["ledger"]]
assert "left-out-functions" in ids and "assumed-fn:main" in ids, ids
for c in m["claims"]:
    if c["id"] in ("M.safe", "M.leak", "N.cap"):
        assert "left-out-functions" in c["premises"], c
row = [r for r in m["ledger"] if r["id"] == "left-out-functions"][0]
assert set(row["claims"]) == {c["id"] for c in m["claims"] if "left-out-functions" in c["premises"]}, row
assert "the ones left out keep the language's rules" in m["claims"][0]["sentence"]["en"]
assert "stdio.out" in [c["class"] for c in m["capabilities"]["classes"]], m["capabilities"]
EOF
then ok "a function with no term: main is an open stub, the rest checked, each named with why; its print is in N.cap; verifies"
else bad "a function with no term (certify rc $crc, verify rc $vrc)"; tail -8 "$UR/nt.out" | sed 's/^/        /'; grep FAIL "$UR/nt.vout" | sed 's/^/        /'; fi
nt="$UR/function_with_no_term_starts_a_thread"
"$C" certify "$nt.nu" "${CA[@]}" > "$UR/nth.out" 2>&1; crc=$?
"$C" verify "$nt.cert" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" > "$UR/nth.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$UR/nth.out" && grep -q "M.race assumed" "$UR/nth.out" \
    && grep -q "∀ C, A3.Reach P' (fun f => decide (f ∈ spawns ++ ex))" "$nt.cert/Claims.lean"
then ok "one that starts a thread, beside a global: the claims are A3's, over whatever the code past the term spawns; verifies"
else bad "one that starts a thread (certify rc $crc, verify rc $vrc)"; tail -9 "$UR/nth.out" | sed 's/^/        /'; grep FAIL "$UR/nth.vout" | sed 's/^/        /'; fi
# (a fault in a function that is checked: refused, open main or not)
python3 - "$UR" <<'EOF'
import sys
d = sys.argv[1]; s = open(d + "/function_with_no_term.nu", encoding="utf-8").read()
s = s.replace("@ total ( Vec i ) v → i {", "@ stale → i {\n    : ~ ( Vec i ) v ( filled 3 )\n    : ( Slice i ) w ( slice_from_vec [i] v )\n    ( vec_push [i] v 9 )\n    ^ ( slice_at [i] w 0 )\n}\n\n@ total ( Vec i ) v → i {")
s = s.replace("$ `stdlib/core/vec.nu`", "$ `stdlib/core/vec.nu`\n$ `stdlib/core/slice.nu`").replace("( total v )", "+ ( total v ) ( stale )")
open(d + "/no_term_stale.nu", "wb").write(s.encode())
EOF
"$C" certify "$UR/no_term_stale.nu" "${CA[@]}" > "$UR/st.out" 2>&1; crc=$?
if [ "$crc" = 3 ] && head -1 "$UR/st.out" | grep -q "^refused"; then ok "a view read after its Vec grew, in a function that is checked: refused all the same"
else bad "a fault in a checked function beside one with no term (rc $crc)"; head -3 "$UR/st.out" | sed 's/^/        /'; fi
cp packages/nurl-cert/tests/function_with_no_term_and_a_destructor.nu "$UR/"
nt="$UR/function_with_no_term_and_a_destructor"
"$C" certify "$nt.nu" "${CA[@]}" > "$UR/ntd.out" 2>&1; crc=$?
"$C" verify "$nt.cert" --formal "$ROOT/formal" > "$UR/ntd.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && python3 - "$nt.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
assert "stdio.out" in [c["class"] for c in m["capabilities"]["classes"]], m["capabilities"]
EOF
then ok "a destructor only main's open body runs: what it does is in N.cap; verifies"
else bad "a destructor beside an open main (certify rc $crc, verify rc $vrc)"; tail -9 "$UR/ntd.out" | sed 's/^/        /'; grep FAIL "$UR/ntd.vout" | sed 's/^/        /'; fi
# (a statement the core IR's reader cannot read, in main, beside a function
# with no term: said, and not left out with main's body)
cat > "$UR/nurlc_malformed" <<EOF
#!/usr/bin/env bash
case " \$* " in *" --emit-core "*) "$NURLC" "\$@" | tee "$UR/core_was" | sed \${MALFORM_Z:+-z} "\$MALFORM" | tee "$UR/core_is"; exit "\${PIPESTATUS[0]}" ;; esac
exec "$NURLC" "\$@"
EOF
chmod +x "$UR/nurlc_malformed"
# (total: in main's own body; nurl_print and nurl_eprint: in unsafe functions,
# which are not translated: one whose stub meets it, one with no stub;
# a wrong operand count, and a variable that is none)
cp packages/nurl-cert/tests/function_with_no_term_keeps_raw_text.nu "$UR/"
"$C" certify "$UR/function_with_no_term_keeps_raw_text.nu" "${CA[@]}" > "$UR/kr.out" 2>&1; krc=$?
while read -r fn prog what edit; do
    MALFORM="$edit" "$C" certify "$UR/$prog.nu" --nurlc "$UR/nurlc_malformed" --formal "$ROOT/formal" --out "$UR/mf.cert" > "$UR/mf.out" 2>&1; crc=$?
    if [ "$krc" = 0 ] && [ "$crc" != 0 ] && grep -q "internal: malformed $what: $fn, " "$UR/mf.out" && python3 - "$UR/mf.cert/manifest.json" "$fn" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1])); f = {f["name"]: f for f in m["coverage"]["functions"]}[sys.argv[2]]
assert m["program"]["verdict"] == "unsupported" and f["status"] == "error" and "internal: malformed" in f["reason"], (m["program"], f)
EOF
    then ok "a core IR its reader cannot read in $fn ($what), beside a function with no term: said so"
    else bad "a malformed core IR ($what) in $fn beside a function with no term (rc $crc)"; head -3 "$UR/mf.out" | sed 's/^/        /'; fi
done <<'EOF'
main function_with_no_term operands s/ call total 1 / call total 7 /
shown function_with_no_term operands s/ call nurl_print 1 / call nurl_print 7 /
kept function_with_no_term_keeps_raw_text operands s/ call nurl_eprint 1 / call nurl_eprint 7 /
kept function_with_no_term_keeps_raw_text statement /call nurl_eprint 1/a drop -3
kept function_with_no_term_keeps_raw_text statement /call nurl_eprint 1/a ret
kept function_with_no_term_keeps_raw_text statement /call nurl_eprint 1/a eval use
kept function_with_no_term_keeps_raw_text statement s/ call nurl_eprint 1 c/ call nurl_eprint 1 v77/
kept function_with_no_term_keeps_raw_text statement /call nurl_eprint 1/a eval scalar 1 v2/missing
EOF
# (…not one whose lines end in CRLF, nor a function called v77: both are read)
MALFORM='/^fn/,/^endfn/s/$/\r/; /^prim/!s/call nurl_eprint/call v77/' "$C" certify "$UR/function_with_no_term_keeps_raw_text.nu" --nurlc "$UR/nurlc_malformed" --formal "$ROOT/formal" --out "$UR/mf.cert" > "$UR/mf.out" 2>&1; crc=$?
# (…and the edit is there: a core IR it left as it was would be read as well)
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/mf.out" && ! grep -q "call v77 " "$UR/core_was" && grep -q "call v77 .*$(printf '\r')$" "$UR/core_is"; then ok "a core IR of CRLF lines, and a call of a function named as a variable: read"
else bad "a core IR of CRLF lines, or a function named v77 (rc $crc)"; head -3 "$UR/mf.out" | sed 's/^/        /'; fi
# (…nor one whose lines, to the last function's, end in CR alone, which the
# reader takes as well: the cut that did not see them was made again without
# end)
MALFORM_Z=1 MALFORM='s/\n/\r/g;s/\(.*\rendfn\)\r/\1\n/;:a;s/\(\rendfn\n.*\)\r/\1\n/;ta' timeout 300 "$C" certify "$UR/function_with_no_term.nu" --nurlc "$UR/nurlc_malformed" --formal "$ROOT/formal" --out "$UR/mf.cert" > "$UR/mf.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "left out: 3 function" "$UR/mf.out" && ! grep -q "^fn" "$UR/core_is" && grep -q "$(printf '\r')fn.*$(printf '\r')endfn$" "$UR/core_is"; then ok "a core IR of CR lines: cut as any other"
else bad "a core IR of CR lines (rc $crc)"; head -3 "$UR/mf.out" | sed 's/^/        /'; fi
# (…and its bundle is the one of LF lines: the same core IR, functions, term
# and capabilities, and it verifies)
if [ "$crc" = 0 ] && ( for f in Program.core Program.lean Claims.lean Elab.lean caps.tsv; do cmp -s "$UR/mf.cert/$f" "$UR/function_with_no_term.cert/$f" || { echo "        $f differs"; exit 1; }; done ) &&
   python3 - "$UR/mf.cert" "$UR/function_with_no_term.cert" <<'EOF' && "$C" verify "$UR/mf.cert" --formal "$ROOT/formal" > "$UR/mfv.out" 2>&1
import json, sys
a, b = (json.load(open(d + "/manifest.json", encoding="utf-8")) for d in sys.argv[1:])
sys.exit(0 if a["coverage"] == b["coverage"] and len(a["coverage"]["functions"]) > 3 else 1)
EOF
then ok "a core IR of CR lines: its bundle is that of LF lines, and verifies"
else bad "a core IR of CR lines: its bundle"; grep -m3 FAIL "$UR/mfv.out" | sed 's/^/        /'; fi
# (`open` is nurl-cert's own word, for a `main` without parameters: a
# core IR that says it of one with a parameter is refused, and of another
# function it is a statement as unknown as any: `main` alone is open)
while IFS='|' read -r what rc edit; do
    MALFORM="$edit" "$C" certify "$UR/function_with_no_term.nu" --nurlc "$UR/nurlc_malformed" --formal "$ROOT/formal" --out "$UR/mf.cert" > "$UR/mf.out" 2>&1; crc=$?
    if ! cmp -s "$UR/core_was" "$UR/core_is" && grep -q "^open$" "$UR/core_is" && [ "$crc" = "$rc" ] &&
       { [ "$rc" != 0 ] || { [ "$(grep -c "body := (.seq .panic .panic)" "$UR/mf.cert/Program.lean")" = 1 ] && grep -q "total: statement open" "$UR/mf.cert/manifest.json"; }; }; then ok "a core IR that says \`open\` of $what: no open stub for it"
    else bad "a core IR that says \`open\` of $what (rc $crc)"; head -3 "$UR/mf.out" | sed 's/^/        /'; fi
done <<'EOF'
a main with a parameter|2|/^fn\tmain\t/,/^endfn/{/^fn/{s/^\(fn\tmain\t[^\t]*\t\)0/\11/;b};/^v/b;/^endfn/{s/^/open\n/;b};d}
a function that is not main|0|/^fn\ttotal\t/,/^endfn/{/^fn/b;/^v/b;/^endfn/{s/^/open\n/;b};d}
EOF
# (…but a function called `internal`, or whose name ends so, is one like any
# other: a core IR that can not be read is not told by the reason's text)
for nm in raw_internal internal; do
    sed "s/raw_of/$nm/g" "$UR/function_with_no_term.nu" > "$UR/named_$nm.nu"
    if "$C" certify "$UR/named_$nm.nu" "${CA[@]}" > "$UR/ni.out" 2>&1 && grep -q "left out: 3 function" "$UR/ni.out"; then
        ok "a function with no term named $nm: left out, as any other"
    else bad "a function with no term named $nm"; head -3 "$UR/ni.out" | sed 's/^/        /'; fi
done
# (each tampered with alone, its hash made again, so that verify fails for it)
ntamper() {  # what it is, the check that must fail, then the edit (python: d the bundle, m its manifest, t Program.lean), of which program's bundle
    rm -rf "$UR/w"; cp -r "$UR/${4:-function_with_no_term}.cert" "$UR/w"
    python3 - "$UR/w" "$3" <<'EOF' || { bad "verify: $1: the bundle could not be edited"; return; }
import hashlib, json, sys
d = sys.argv[1]; m = json.load(open(d + "/manifest.json", encoding="utf-8")); t = open(d + "/Program.lean", encoding="utf-8").read()
was = (json.dumps(m), t); ns = {"m": m, "t": t}
exec(sys.argv[2], ns)
assert (json.dumps(ns["m"]), ns["t"]) != was
open(d + "/Program.lean", "wb").write(ns["t"].encode())
ns["m"]["hashes"]["program_lean"] = hashlib.sha256(ns["t"].encode()).hexdigest()
open(d + "/manifest.json", "wb").write((json.dumps(ns["m"], indent=2, ensure_ascii=False) + "\n").encode())
EOF
    if "$C" verify "$UR/w" --formal "$ROOT/formal" > "$UR/w.out" 2>&1; then bad "verify: $1: accepted"
    elif grep -q "FAIL  .*$2" "$UR/w.out" && ! grep -q "FAIL  .*hashes as recorded" "$UR/w.out"; then ok "verify: $1: refused"
    else bad "verify: $1: refused, but not for it"; grep FAIL "$UR/w.out" | head -5 | sed 's/^/        /'; fi
}
ntamper "main's stub closed again in the term" "Claims.lean is the claims' template, byte for byte" 't = t.replace("body := (.seq .panic .panic)", "body := (.seq .skip .panic)")'
ntamper "the row of the functions left out dropped" "the trust ledger is the one certify writes" 'm["ledger"] = [r for r in m["ledger"] if r["id"] != "left-out-functions"]'
ntamper "that row dropped, main's stub written with other spaces" "the trust ledger is the one certify writes" 't = t.replace("body := (.seq .panic .panic)", "body := ( .seq  (.panic)\n      .panic )"); m["ledger"] = [r for r in m["ledger"] if r["id"] != "left-out-functions"]'
ntamper "that row dropped, main's stub written with a type said of a part" "Program.lean only defines the program" 't = t.replace("body := (.seq .panic .panic)", "body := (.seq (.panic : Stmt) .panic)"); m["ledger"] = [r for r in m["ledger"] if r["id"] != "left-out-functions"]'
# (a whole bundle forged: main's stub written as a constructor, which no
# reader of the text looks for, the claims the closed template's, and nothing
# that names the functions left out)
python3 - "$UR/function_with_no_term.cert" "$UR/forged.cert" <<'EOF'
import json,hashlib,sys,shutil
src,dst=sys.argv[1:3]; shutil.rmtree(dst,ignore_errors=True); shutil.copytree(src,dst)
rd=lambda f: open(dst+'/'+f,encoding='utf-8').read()
def wr(f,t): open(dst+'/'+f,'wb').write(t.encode())
t=rd('Program.lean'); a='''  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.seq .panic .panic), nvars := 0 }'''
assert t.count(a)==1; t=t.replace(a,'  .mk [] .int false [] [] [] (.seq .panic .panic) 0 [] false [] []'); wr('Program.lean',t)
c=rd('Claims.lean')
for a,b in (("C.CompletesOpen assumed","C.Completes assumed"),("C.AssumedOK (C.openA assumed P P') P'","C.AssumedOK assumed P'"),("_open verdict","_cond verdict")): c=c.replace(a,b)
E1,E2=" and the ones left out keep the language's rules,",","; F1,F2=" ja pois jätetyt kielen sääntöjä,",","
c=c.replace(E1,E2).replace(F1,F2); wr('Claims.lean',c)
m=json.loads(rd('manifest.json'))
m['ledger']=[r for r in m['ledger'] if r['id']!='left-out-functions']
for q in m['claims']:
    q['premises']=[p for p in q['premises'] if p!='left-out-functions']
    q['sentence']={k:v.replace(E1,E2).replace(F1,F2) for k,v in q['sentence'].items()}
m['hashes']['program_lean']=hashlib.sha256(t.encode()).hexdigest(); m['hashes']['claims_lean']=hashlib.sha256(c.encode()).hexdigest()
wr('manifest.json',json.dumps(m,indent=2,ensure_ascii=False)+'\n')
EOF
if "$C" verify "$UR/forged.cert" --formal "$ROOT/formal" > "$UR/w.out" 2>&1; then bad "verify: a bundle that hides its open main: accepted"
elif grep -q "FAIL  assumed functions in Program.lean match" "$UR/w.out" && ! grep -q "FAIL  .*hashes as recorded" "$UR/w.out"; then ok "verify: a bundle that hides its open main: refused"
else bad "verify: a bundle that hides its open main: refused, but not for it"; grep FAIL "$UR/w.out" | head -5 | sed 's/^/        /'; fi
cp packages/nurl-cert/tests/function_with_no_term_calls_main.nu "$UR/"
if "$C" certify "$UR/function_with_no_term_calls_main.nu" "${CA[@]}" > "$UR/cm.out" 2>&1 && python3 - "$UR/function_with_no_term_calls_main.cert/manifest.json" <<'EOF'
import json, sys
st = {f["name"]: f for f in json.load(open(sys.argv[1]))["coverage"]["functions"]}
assert st["total"]["status"] == "conditional" and st["again"]["status"] == "unsupported", st
assert "as main, which it calls" in st["again"]["reason"], st["again"]
EOF
then ok "a function that calls an open main has no term either: left out, the rest checked"
else bad "a function that calls an open main"; head -4 "$UR/cm.out" | sed 's/^/        /'; fi
ntamper "why main is open, there and in the ledger" "coverage.functions statuses, reasons and counts" 'import json; f = next(f for f in m["coverage"]["functions"] if f["name"] == "main"); m = json.loads(json.dumps(m).replace(json.dumps(f["reason"])[1:-1], "nothing of note"))'
ntamper "a claim that does not name that row" "the claims are the template's" 'm["claims"][0]["premises"].remove("left-out-functions")'
ntamper "a function left out for no reason" "coverage.functions statuses, reasons and counts" 'next(f for f in m["coverage"]["functions"] if f["name"] == "shown")["reason"] = ""'

echo "== 3w. what a function hands back out of something it was lent (AGORA-1644)"
cp packages/nurl-cert/tests/values_read_out_of_what_is_lent.nu "$UR/"
"$C" certify "$UR/values_read_out_of_what_is_lent.nu" "${CA[@]}" > "$UR/vr.out" 2>&1; crc=$?
"$C" verify "$UR/values_read_out_of_what_is_lent.cert" --formal "$ROOT/formal" > "$UR/vr.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && python3 - "$UR/values_read_out_of_what_is_lent.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f["status"] for f in m["coverage"]["functions"]}
assert set(st.values()) == {"conditional"} and len(st) == 7, st
EOF
then ok "numbers, text and an option's payload read out of what is lent and handed on: every function checked; verifies"
else bad "values read out of what is lent (certify rc $crc, verify rc $vrc)"; tail -8 "$UR/vr.out" | sed 's/^/        /'; grep FAIL "$UR/vr.vout" | sed 's/^/        /'; fi

for n in a_reader_handed_on what_a_literal_keeps numbers_of_an_element_pushed_into_another_vec; do
    cp "packages/nurl-cert/tests/$n.nu" "$UR/"
    "$C" certify "$UR/$n.nu" "${CA[@]}" > "$UR/$n.out" 2>&1; crc=$?
    "$C" verify "$UR/$n.cert" --formal "$ROOT/formal" > "$UR/$n.vout" 2>&1; vrc=$?
    if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$UR/$n.out" && python3 - "$UR/$n.cert/manifest.json" <<'EOF'
import json, sys
st = {f["name"]: f["status"] for f in json.load(open(sys.argv[1]))["coverage"]["functions"]}
# (back_to gives an `inout` struct a value whole: assumed)
assert {n for n, s in st.items() if s != "conditional"} == ({"back_to"} if "back_to" in st else set()), st
EOF
    then ok "$n: checked, the term the kernel's; verifies"
    else bad "$n (certify rc $crc, verify rc $vrc)"; tail -8 "$UR/$n.out" | sed 's/^/        /'; grep FAIL "$UR/$n.vout" | sed 's/^/        /'; fi
done

echo "== 3x. a global whose maker has no term is a hole, and costs the program what reads it (AGORA-1644)"
cp packages/nurl-cert/tests/global_with_no_term.nu "$UR/"
nt="$UR/global_with_no_term"
"$C" certify "$nt.nu" "${CA[@]}" > "$UR/gh.out" 2>&1; crc=$?
"$C" verify "$nt.cert" --rebuild --nurlc "$NURLC" --formal "$ROOT/formal" > "$UR/gh.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$UR/gh.out" \
    && grep -q '^def globals : List (Nat × Ty) := \[(0, (.lk .int)), (0, .rv)\]$' "$nt.cert/Program.lean" && grep -q '^def holes : List Nat := \[1\]$' "$nt.cert/Program.lean" \
    && grep -q "C.Fills holes (C.decls globals) D →" "$nt.cert/Claims.lean" && grep -q "C.HolesOK P' (spawns ++ ex) holes M D →" "$nt.cert/Claims.lean" \
    && python3 - "$nt.cert/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
st = {f["name"]: f for f in m["coverage"]["functions"]}
assert st["count_blank"]["status"] == st["total"]["status"] == "conditional", st
assert st["raw_blank"]["status"] == st["raw_n"]["status"] == st["main"]["status"] == "unsupported", st
assert "as raw_blank, whose global it reads, is none" in st["raw_n"]["reason"], st["raw_n"]
row = [r for r in m["ledger"] if r["id"] == "left-out-globals"]
assert len(row) == 1 and "makes at start: g_raw (def holes" in json.dumps(row[0]), row
cited = sorted(c["id"] for c in m["claims"] if "left-out-globals" in c.get("premises", []) and c["id"] != "M.unsafe")
assert all(c in json.dumps(row[0]) for c in cited), (cited, row)
assert all("left-out-globals" in c["premises"] for c in m["claims"] if c["id"].startswith("M.") and c["id"] != "M.unsafe"), m["claims"]
EOF
then ok "a global no term makes: its place is a hole, what reads it is left out, the rest and the other global are checked; verifies"
else bad "a global whose maker has no term (certify rc $crc, verify rc $vrc)"; tail -9 "$UR/gh.out" | sed 's/^/        /'; grep FAIL "$UR/gh.vout" | sed 's/^/        /'; fi
# …but a global made by what can start a thread is no hole: certify says so, as
# verify would.
sed 's/^unsafe @ raw_blank → ( Locked Raw ) {/@ starts → v { ?? ( thread_spawn_owned \\ → v { ( nurl_print `t` ) } ) { T t → ( thread_join t ) F _ → {} } }\n\nunsafe @ raw_blank → ( Locked Raw ) { ( starts )/' \
    packages/nurl-cert/tests/global_with_no_term.nu > "$UR/gt.nu"
"$NURLC" "$UR/gt.nu" > /dev/null 2>&1; nrc=$?
"$C" certify "$UR/gt.nu" "${CA[@]}" > "$UR/gt.out" 2>&1; crc=$?
if [ "$nrc" = 0 ] && [ "$crc" = 2 ] && grep -q "unsupported: the global g_raw is set at start by raw_blank, which can start a thread" "$UR/gt.out"; then
    ok "a global with no term made by what can start a thread: unsupported, no hole"
else bad "a global with no term made by what can start a thread (nurlc $nrc, certify $crc)"; tail -3 "$UR/gt.out" | sed 's/^/        /'; fi
ntamper "the row of the hole naming another global" "the trust ledger is the one certify writes" 'r = [r for r in m["ledger"] if r["id"] == "left-out-globals"][0]; k = [k for k in r if isinstance(r[k], str) and "g_raw" in r[k]][0]; r[k] = r[k].replace("g_raw", "g_count")' global_with_no_term
ntamper "a hole's place given as another global's" "Lean proves Cert.elab .*error: Tactic" 't = t.replace("def holes : List Nat := [1]", "def holes : List Nat := [0]")' global_with_no_term
ntamper "a hole given a maker and a type" "Lean proves Cert.elab .*error: Tactic" 't = t.replace("(0, .rv)]", "(1, .int)]")' global_with_no_term
ntamper "the holes left unsaid" "Claims.lean is the claims' template, byte for byte" 't = t.replace("def holes : List Nat := [1]\n", "")' global_with_no_term
ntamper "a place that no global has" "Lean proves Cert.elab .*error: Tactic" 't = t.replace("def holes : List Nat := [1]", "def holes : List Nat := [1, 7]")' global_with_no_term

echo "== 3y. a function of many bindings, however shallow (AGORA-1644)"
# (Lean's code of a definition recurses once a binding: 1,600 of them, in
# blocks side by side, are past the bound that the nesting alone asks for)
python3 - "$UR/many_bindings.nu" <<'EOF'
import sys
o = ["@ next i n → i { ^ + n 1 }", "", "@ many i n → i {", "    : ~ i got 0"]
for b in range(40):
    o.append(f"    ? > n {b} {{")
    for k in range(40):
        o.append(f"        : i a{k} ( next {'n' if k == 0 else f'a{k - 1}'} )")
    o.append("        = got + got a39")
    o.append("    } {}")
o += ["    ^ got", "}", "", "@ main → i { ^ ( many 3 ) }"]
open(sys.argv[1], "w").write("\n".join(o) + "\n")
EOF
"$C" certify "$UR/many_bindings.nu" "${CA[@]}" > "$UR/mb.out" 2>&1; crc=$?
"$C" verify "$UR/many_bindings.cert" --formal "$ROOT/formal" > "$UR/mb.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe proved" "$UR/mb.out"; then ok "a function of 1,600 bindings side by side: proved, verifies"
else bad "a function of many bindings (certify rc $crc, verify rc $vrc)"; tail -3 "$UR/mb.out" | sed 's/^/        /'; grep FAIL "$UR/mb.vout" | sed 's/^/        /'; fi

echo "== 3z. an answer that lends, read after what it lends was released (AGORA-1644)"
# (nurlc refuses such a program itself; here its core IR is made to say so:
# `last` reads what `some` lent it, then `eat` takes the Vec; the edit puts the
# call of `eat` first)
cp tools/ncore/certify/a_literal_that_lends.nu "$UR/"
cat > "$UR/nurlc_early" <<EOF
#!/usr/bin/env bash
case " \$* " in *" --emit-core "*) "$NURLC" "\$@" | python3 -c '
import sys
t = sys.stdin.buffer.read(); i = t.index(b"\\nfn\\tlast\\t"); j = t.index(b"\\nendfn", i); b = t[i:j]
eat, m = b"\\neval call eat 1 v1", b"\\nmatch v3"
assert b.count(eat) == 1 and b.count(m) == 1
sys.stdout.buffer.write(t[:i] + b.replace(eat, b"").replace(m, eat + m) + t[j:])'
    exit "\${PIPESTATUS[0]}" ;; esac
exec "$NURLC" "\$@"
EOF
chmod +x "$UR/nurlc_early"
"$C" certify "$UR/a_literal_that_lends.nu" --nurlc "$UR/nurlc_early" --formal "$ROOT/formal" --out "$UR/early.cert" > "$UR/early.out" 2>&1; crc=$?
if [ "$crc" = 3 ] && grep -q "^refused" "$UR/early.out"; then ok "an answer read after what it lends was released: refused"
else bad "an answer read after what it lends was released (certify rc $crc)"; tail -3 "$UR/early.out" | sed 's/^/        /'; fi

# A lent literal around another brings what it lends once, not once for each
# time its syntax names it: at 16 deep the checker's state was 2^16 long (64 s
# and gigabytes).
python3 - "$UR/deep.nu" <<'EOF'
import sys
t, l = "( Vec i )", "a"
for _ in range(16): t = "? " + t; l = f"@ {t} {{ T {l} }}"
open(sys.argv[1], "w").write("$ `stdlib/core/vec.nu`\n@ w ( Vec i ) a → %s { ^ %s }\n@ main → i { : ( Vec i ) v ( vec_new [i] ) : %s r ( w v ) ^ ?? r { T x → 0 F → 1 } }\n" % (t, l, t))
EOF
"$C" certify "$UR/deep.nu" "${CA[@]}" > "$UR/deep.out" 2>&1; crc=$?
cat > "$UR/deep.lean" <<'EOF'
import C.Cert
open A2
def e0 : Entry := ⟨.vec .int, .bor, true, [⟨0, .view⟩], [], false, false, false, false⟩
def up : Nat → Entry | 0 => e0 | n + 1 => lentE (.inr .int) (up n) (up n)
#eval (up 12).path.length
EOF
deps=$(cd formal && lake env lean "$UR/deep.lean" 2>&1)
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/deep.out" && [ "$deps" = 1 ]; then ok "a lent literal 16 deep: proved, its dependencies not doubled at each level"
else bad "a lent literal 16 deep (certify rc $crc, dependencies $deps)"; tail -3 "$UR/deep.out" | sed 's/^/        /'; fi

echo "== 3z2. a slice of numbers that a function was lent (AGORA-1625)"
# (nurlc refuses the first and the third itself; the certificate is of the core
# IR, which says the same without its borrow walk)
printf '%s\n' '@ id [i a → [i { ^ a }' '@ eat sink [i a → i { ^ . a 0 }' \
    '@ main → i { : [i x [ i | 1 2 3 ] : [i y ( id x ) : i k ( eat x ) ^ - + k . y 2 4 }' > "$UR/sl_after.nu"
"$C" certify "$UR/sl_after.nu" "${CA[@]}" > "$UR/sl_after.out" 2>&1; crc=$?
if [ "$crc" = 3 ] && grep -q "^refused" "$UR/sl_after.out"; then ok "a lent slice read after its owner was taken over: refused"
else bad "a lent slice read after its owner was taken over (certify rc $crc)"; tail -3 "$UR/sl_after.out" | sed 's/^/        /'; fi
# a struct of the function's own holds a copy, good after its source went…
printf '%s\n' ': Own { [ i items i n }' '@ eat sink [i a → i { ^ . a 0 }' \
    '@ main → i { : [i x [ i | 1 2 3 ] : Own o @ Own { x 1 } : i k ( eat x ) ^ - + k . . o items 2 4 }' > "$UR/sl_copy.nu"
"$C" certify "$UR/sl_copy.nu" --core-only "${CA[@]}" > "$UR/sl_copy.out" 2>&1; crc=$?
# …and one handed back as it is holds the lender's slice itself (nurlc copies
# nothing there): never proved
printf '%s\n' ': Own { [ i items i n }' '@ keep [i a → Own { ^ @ Own { a 1 } }' '@ eat sink [i a → i { ^ . a 0 }' \
    '@ main → i { : [i x [ i | 1 2 3 ] : Own o ( keep x ) : i k ( eat x ) ^ - + k . . o items 2 4 }' > "$UR/sl_held.nu"
"$C" certify "$UR/sl_held.nu" --core-only "${CA[@]}" > "$UR/sl_held.out" 2>&1; hrc=$?
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/sl_copy.out" && ! grep -q "M.safe proved" "$UR/sl_held.out" \
    && { [ "$hrc" = 0 ] || [ "$hrc" = 2 ] || [ "$hrc" = 3 ]; } \
    && python3 -c 'import json, sys
st = {f["name"]: f["status"] for f in json.load(open(sys.argv[1]))["coverage"]["functions"]}
sys.exit(0 if st.get("main") in ("unsupported", "refused") else 1)' "$UR/sl_held.cert/manifest.json"; then
    ok "a slice copied into a struct outlives its source; one a returned struct borrows is not taken for a copy"
else bad "a slice copied into a struct (certify rc $crc), and one a returned struct borrows ($hrc)"; tail -3 "$UR/sl_copy.out" "$UR/sl_held.out" | sed 's/^/        /'; fi

# the value layer: a slice in a struct has a model; what reads a view, or a
# number out of a slice of the function's, is refused by name, never a term that
# Lean does not take
printf '%s\n' ': Own { [ i items i n }' '@ made i n → Own { ^ @ Own { [ i | n n 1 ] n } }' '@ at Own o i k → i { ^ . . o items k }' \
    '@ main → i { : Own o ( made 2 ) ^ - ( at o 1 ) 2 }' > "$UR/vs1.nu"
printf '%s\n' '@ id [i a → [i { ^ a }' '@ main → i { : [i x [ i | 1 2 3 ] : [i y ( id x ) ^ - . y 2 3 }' > "$UR/vs2.nu"
printf '%s\n' ': Own { [ i items i n }' '@ last [i a → i { : Own o @ Own { a 1 } ^ . . o items 2 }' \
    '@ main → i { : [i x [ i | 1 2 3 ] ^ - ( last x ) 3 }' > "$UR/vs3.nu"
vs=""
for k in 1 2 3; do
    "$NURLC" --emit-core=values "$UR/vs$k.nu" > "$UR/vs$k.core" 2> /dev/null
    "$C" vterm "$UR/vs$k.core" > "$UR/vs$k.lean" 2>&1; vs="$vs $?"
done
(cd formal && lake env lean "$UR/vs1.lean") > "$UR/vs1.out" 2>&1; lrc=$?
if [ "$vs" = " 0 2 2" ] && [ "$lrc" = 0 ] && grep -qx "true" "$UR/vs1.out" && grep -q "(values)" "$UR/vs2.lean" && grep -q "(values)" "$UR/vs3.lean"; then
    ok "slices of numbers in the value layer: a struct's has a model, a view is refused by name"
else bad "slices of numbers in the value layer (vterm$vs, Lean $lrc)"; head -2 "$UR/vs2.lean" "$UR/vs3.lean" | cut -c1-200 | sed 's/^/        /'; fi

echo "== 3z3. a slice of numbers in an option (AGORA-1625)"
# read after its option was taken over: refused (nurlc refuses it too; the
# certificate is of the core IR, which says the same without its borrow walk)
printf '%s\n' '@ some i n → ? [i { ^ @ ? [i { T [i | n 7] } }' '@ eat sink ? [i o → i { ^ 1 }' \
    '@ main → i { : ? [i o ( some 4 ) ?? o { T s → { : i a ( eat o ) ^ - + a . s 0 5 } F → { ^ 1 } } }' > "$UR/so_after.nu"
"$C" certify "$UR/so_after.nu" "${CA[@]}" > "$UR/so_after.out" 2>&1; crc=$?
if [ "$crc" = 3 ] && grep -q "^refused" "$UR/so_after.out"; then ok "a payload read after its option was taken over: refused"
else bad "a payload read after its option was taken over (certify rc $crc)"; tail -3 "$UR/so_after.out" | sed 's/^/        /'; fi
# a payload given to a name that outlives its option, which nurlc copies, and a
# caller's slice put into an option, which nurlc lends: neither is taken for a move
printf '%s\n' '@ some i n → ? [i { ^ @ ? [i { T [i | n 7] } }' \
    '@ main → i { : ~ [i k [i | 0 0] { : ? [i o ( some 4 ) ?? o { T s → { = k s } F → {} } } ^ - . k 1 7 }' > "$UR/so_kept.nu"
"$C" certify "$UR/so_kept.nu" "${CA[@]}" > "$UR/so_kept.out" 2>&1; crc=$?
printf '%s\n' '@ opt [i a → ? [i { ^ @ ? [i { T a } }' \
    '@ main → i { : [i x [i | 5 6] ?? ( opt x ) { T s → { ^ - . s 1 6 } F → { ^ 1 } } }' > "$UR/so_lent.nu"
"$C" certify "$UR/so_lent.nu" "${CA[@]}" > "$UR/so_lent.out" 2>&1; lrc=$?
if [ "$crc" = 0 ] && ! grep -q "M.safe proved" "$UR/so_kept.out" && [ "$lrc" = 2 ] && grep -q "^unsupported: opt:" "$UR/so_lent.out"; then
    ok "a payload that is copied out, and a caller's slice in an option: not taken for a move"
else bad "a payload copied out (certify rc $crc), a caller's slice in an option ($lrc)"; tail -3 "$UR/so_kept.out" "$UR/so_lent.out"; fi

echo "== 3z4. a second name handed to a function that takes it over (AGORA-2016)"
# nurlc lends such a name and refuses the hand-over, but the core IR's line does
# not say so: the term gave the owner away, and proved the program. A name that
# takes the value over, and a second name given a value of its own, still do.
second_name() { # NAME WANT MAIN
    printf '%s\n' '$ `stdlib/core/string.nu`' '@ eat sink String x → i { ^ ( string_len x ) }' \
        '@ mk → String { ^ ( string_from `abc` ) }' "$3" > "$UR/$1.nu"
    "$C" certify "$UR/$1.nu" "${CA[@]}" > "$UR/$1.out" 2>&1; crc=$?
    got=no; [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/$1.out" && got=yes
    if [ "$got" = "$2" ]; then ok "a second name handed to a sink, $1: proved $2"
    else bad "a second name handed to a sink, $1: proved $got, not $2 (certify rc $crc)"; fi
}
second_name sn_mutable no '@ main → i { : ~ String s ( mk ) : ~ String t s ^ - ( eat t ) 3 }'
second_name sn_join no '@ main → i { : String a ( mk ) : ~ String t ? T a a ^ - ( eat t ) 3 }'
second_name sn_param no '@ f String s → i { : String t s ^ ( eat t ) }
@ main → i { ^ - ( f ( mk ) ) 3 }'
second_name sn_moved yes '@ main → i { : String s ( mk ) : String t s ^ - ( eat t ) 3 }'
second_name sn_given yes '@ main → i { : ~ String s ( mk ) : ~ String t s = t ( mk ) ^ - ( eat t ) 3 }'

echo "== 3z5. an answer per call that the engine alone knows, and an owner made in an arm (AGORA-2030)"
cp packages/nurl-cert/tests/lent_payload_or_fresh_per_call.nu "$UR/lp.nu"
"$C" certify "$UR/lp.nu" "${CA[@]}" > "$UR/lp.out" 2>&1; crc=$?
# (its lender given away before the answer is read: refused, as nurlc refuses it)
{ grep -v '^@ main\|^    \|^}' "$UR/lp.nu"
  printf '%s\n' '@ eat sink ( Vec J ) v → i { ^ ( vec_len [J] v ) }' \
    '@ main → i { : ( Vec J ) v ( vec_new [J] ) ( vec_push [J] v @ J { Str ( string_from `abc` ) } ) : J a ( at v 0 ) : i k ( eat v ) ^ - + k ( len a ) 4 }'
} > "$UR/lpb.nu"
"$C" certify "$UR/lpb.nu" "${CA[@]}" > "$UR/lpb.out" 2>&1; brc=$?
if [ "$crc" = 0 ] && grep -q "^sum	at	.*retdyn=1" "$UR/lp.cert/Program.core" && python3 -c 'import json, sys
st = {f["name"]: f["status"] for f in json.load(open(sys.argv[1]))["coverage"]["functions"]}
sys.exit(0 if all(st.get(n) in ("proved", "conditional") for n in ("at", "main")) else 1)' "$UR/lp.cert/manifest.json" \
    && [ "$brc" = 3 ] && grep -q "^refused" "$UR/lpb.out"; then
    ok "a lent payload or a fresh value, per call: translated; read after its lender was given away: refused"
else bad "a lent payload or a fresh value, per call (certify rc $crc, the faulty one $brc)"; tail -3 "$UR/lp.out" "$UR/lpb.out"; fi
printf '%s\n' '$ `stdlib/core/string.nu`' '@ nm i n → String { : String s ( string_new ) ( string_push_int s n ) ^ s }' \
    '@ main → i { : s v ? > ( nurl_argc ) 0 ( string_data ( nm 12 ) ) `x` ( nurl_println `mid` ) ^ - ( nurl_str_len v ) 2 }' > "$UR/ar.nu"
"$C" certify "$UR/ar.nu" "${CA[@]}" > "$UR/ar.out" 2>&1; crc=$?
if [ "$crc" != 1 ] && ! grep -q "M.safe proved" "$UR/ar.out"; then ok "a join's view read after the owner made in its arm is gone: not proved"
else bad "a join's view read after the owner made in its arm is gone (certify rc $crc)"; fi
# correct programs around such a function: what the terms cannot show is
# assumed, never refused, and the kernel makes the assumed function's stub
nref=""
for n in bare_s_view_returned_through_a_join_read_before_its_vec_is_cleared_runs_clean \
    binding_of_a_per_call_result_handed_back_in_a_literal_keeps_the_callers_argument_runs_clean \
    dyn_option_payload_handed_out fresh_slice_handed_back_through_a_lending_call_in_a_return_runs_clean \
    payload_of_an_option_a_call_lent_on_some_runs_stored_in_a_literal_runs_clean; do
    "$C" certify "tools/fuzz/holes/$n.nu" --out "$UR/pc.cert" "${CA[@]}" > "$UR/pc.out" 2>&1 || nref="$nref $n"
    rm -rf "$UR/pc.cert"
done
if [ -z "$nref" ]; then ok "correct programs around an answer per call: none refused"
else bad "correct programs around an answer per call, refused:$nref"; fi
"$C" certify tools/fuzz/holes/dyn_option_result_bound.nu --out "$UR/pc.cert" "${CA[@]}" > "$UR/pc.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "term: Cert.elab" "$UR/pc.out"; then ok "an assumed function that answers per call: its stub the kernel's"
else bad "an assumed function that answers per call: its stub the kernel's (certify rc $crc)"; fi

echo "== 3z6. a closure that gives a capture a new value, called more than once (AGORA-2038)"
# the function only calls it: each call runs its code on the environment and the
# captured binding, and none ends the closure's hold on it
cp tools/ncore/elab/closure_that_replaces_a_capture_called_again.nu "$UR/cr.nu"
"$C" certify "$UR/cr.nu" "${CA[@]}" > "$UR/cr.out" 2>&1; crc=$?
"$C" certify tools/fuzz/holes/view_of_a_capture_read_after_a_second_call_of_the_closure_that_replaces_it.nu --out "$UR/crv.cert" "${CA[@]}" > "$UR/crv.out" 2>&1; vrc=$?
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/cr.out" && grep -q "M.leak proved" "$UR/cr.out" && grep -q "term: Cert.elab" "$UR/cr.out" \
    && [ "$vrc" = 3 ] && grep -q "^refused" "$UR/crv.out"; then
    ok "a closure that replaces a capture, called again: proved; a view of what a call released: refused"
else bad "a closure that replaces a capture, called again (certify rc $crc, the faulty one $vrc)"; tail -3 "$UR/cr.out" "$UR/crv.out"; fi
# (a function assumed that calls one: its stub names the code, as its term
# would, so a real body completes it; C.Completes)
cat > "$UR/crs.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: M { ( Vec ( Vec i ) ) rows i n }

@ twice inout M m → i {
    : ~ String out ( string_new )
    : ( @ v ) f \ → v { = out ( string_from `ab` ) }
    ( f )
    ( f )
    ( vec_update [( Vec i )] . m rows 0 \ inout ( Vec i ) st → v { ( vec_push [i] st 1 ) } )
    ^ ( string_len out )
}

@ main → i {
    : ~ M m @ M { ( vec_new [( Vec i )] ) 0 }
    ( vec_push [( Vec i )] . m rows ( vec_new [i] ) )
    ^ - ( twice m ) 2
}
NU
"$C" certify "$UR/crs.nu" "${CA[@]}" > "$UR/crs.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "term: Cert.elab" "$UR/crs.out" && grep -q "callees \[__closure_1, vec_update__Vec__i64\]" "$UR/crs.cert/manifest.json"; then
    ok "an assumed function that calls a closure that replaces a capture: its stub names the closure's code"
else bad "an assumed function that calls a closure that replaces a capture (certify rc $crc)"; tail -3 "$UR/crs.out"; fi

echo "== 3z7. a parameter handed on to one that asks more of it than the summary says (AGORA-2103)"
# `step` has no term: its stub takes `v` `inout .drop`, and so do `add` and
# `twice`, which hand it on, though their summaries say `ireallocs` alone
cat > "$UR/rz.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: M { ( Vec ( Vec i ) ) rows i n }

@ step ( Vec String ) v inout M m → v {
    ( string_push_str ( vec_at [String] v 0 ) `abc` )
    ( vec_update [( Vec i )] . m rows 0 \ inout ( Vec i ) st → v { ( vec_push [i] st 1 ) } )
}

@ add ( Vec String ) v inout M m → v { ( step v m ) }

@ twice i n ( Vec String ) v inout M m → v { ? > n 0 { ( add v m ) ( twice - n 1 v m ) } {} }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `x` ) )
    : ~ M m @ M { ( vec_new [( Vec i )] ) 0 }
    ( vec_push [( Vec i )] . m rows ( vec_new [i] ) )
    ( twice 2 v m )
    ^ 0
}
NU
"$C" certify "$UR/rz.nu" "${CA[@]}" > "$UR/rz.out" 2>&1; crc=$?
"$C" certify tools/ncore/elab/param_handed_on_to_one_that_grows_it.nu --out "$UR/rzg.cert" "${CA[@]}" > "$UR/rzg.out" 2>&1; grc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/rz.out" && grep -q "term: Cert.elab" "$UR/rz.out" \
    && [ "$grc" = 0 ] && grep -q "M.safe proved" "$UR/rzg.out" && grep -q "M.leak proved" "$UR/rzg.out" && grep -q "term: Cert.elab" "$UR/rzg.out"; then
    ok "a parameter handed on to an assumed function and to one that grows it under another name"
else bad "a parameter handed on to one that asks more of it (certify rc $crc, $grc)"; tail -n 3 "$UR/rz.out" "$UR/rzg.out"; fi

echo "== 3z8. a number written into a Vec while a slice over it is in use (AGORA-2105)"
# the write moves no buffer and releases nothing: the slice reads on. (What the
# rule must not carry over to: C.NumSetWitness, in formal/check.sh.)
"$C" certify tools/ncore/elab/number_written_under_a_slice.nu --out "$UR/nws.cert" "${CA[@]}" > "$UR/nws.out" 2>&1; crc=$?
# (and the slice read by its elements, `slice_at` assumed)
cat > "$UR/nwr.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Row { ( Vec i ) xs i n }

@ first ( Slice i ) s → i { ^ ( slice_at [i] s 0 ) }

@ shift ( Vec i ) d i n → i {
    : ( Slice i ) s ( slice_from_vec [i] d )
    : ~ i k 0
    ~ < k n {
        ( vec_put [i] d k + ( first s ) k )
        = k + k 1
    }
    ^ ( first s )
}

@ field inout Row r → i {
    : ( Slice i ) s ( slice_from_vec [i] . r xs )
    ( vec_put [i] . r xs 0 7 )
    ^ ( first s )
}

@ main → i {
    : ( Vec i ) d ( vec_new [i] )
    ( vec_push [i] d 3 )
    ( vec_push [i] d 4 )
    ( nurl_println_int ( shift d 2 ) )
    : ~ Row r @ Row { d 2 }
    ( nurl_println_int ( field r ) )
    ^ 0
}
NU
"$C" certify "$UR/nwr.nu" "${CA[@]}" > "$UR/nwr.out" 2>&1; rrc=$?
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/nws.out" && grep -q "M.leak proved" "$UR/nws.out" && grep -q "term: Cert.elab" "$UR/nws.out" \
    && [ "$rrc" = 0 ] && grep -q "^accepted" "$UR/nwr.out" && grep -q "term: Cert.elab" "$UR/nwr.out"; then
    ok "a number written into a Vec under a slice: proved, and accepted where the elements are read"
else bad "a number written into a Vec under a slice (certify rc $crc, $rrc)"; tail -n 3 "$UR/nws.out" "$UR/nwr.out"; fi

echo "== 3z9. a part of a parameter handed to one that changes it (AGORA-2101)"
# an element that vec_get lends lies inside the Vec's elements; a function that
# hands one on to be changed takes the Vec `inout .drop`, and so do its callers
cat > "$UR/pth.nu" <<'NU'
$ `stdlib/core/vec.nu`

@ grow ( Vec i ) v i n → v { ( vec_push [i] v n ) }

@ f ( Vec ( Vec i ) ) v → v {
    ?? ( vec_get [( Vec i )] v 0 ) { T x → { ( grow x 7 ) } F _ → {} }
}

@ g i n ( Vec ( Vec i ) ) v → v { ? > n 0 { ( f v ) ( g - n 1 v ) } {} }

@ h ( Vec ( Vec i ) ) v → i {
    ?? ( vec_get [( Vec i )] v 0 ) { T x → { ( vec_push [i] x 8 ) ^ ( vec_len [i] x ) } F _ → { ^ 0 } }
}

@ main → i {
    : ( Vec ( Vec i ) ) v ( vec_new [( Vec i )] )
    ( vec_push [( Vec i )] v ( vec_new [i] ) )
    ( g 2 v )
    ^ - ( h v ) 3
}
NU
"$C" certify "$UR/pth.nu" "${CA[@]}" > "$UR/pth.out" 2>&1; crc=$?
# (a slice of the element, taken before it is grown and read after: refused)
cat > "$UR/pthb.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ grow ( Vec i ) v i n → v { ( vec_push [i] v n ) }

@ f ( Vec ( Vec i ) ) v → i {
    ?? ( vec_get [( Vec i )] v 0 ) {
        T x → {
            : ( Slice i ) s ( slice_from_vec [i] x )
            ( grow x 7 )
            ^ ( slice_at [i] s 0 )
        }
        F _ → { ^ 0 }
    }
}

@ main → i {
    : ( Vec ( Vec i ) ) v ( vec_new [( Vec i )] )
    ( vec_push [( Vec i )] v ( vec_new [i] ) )
    ^ ( f v )
}
NU
"$C" certify "$UR/pthb.nu" "${CA[@]}" > "$UR/pthb.out" 2>&1; brc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/pth.out" && grep -q "term: Cert.elab" "$UR/pth.out" \
    && [ "$brc" = 3 ] && grep -q "^refused" "$UR/pthb.out"; then
    ok "a part of a parameter handed to one that changes it: accepted, the term the kernel's; a slice of it read after: refused"
else bad "a part of a parameter handed to one that changes it (certify rc $crc, the faulty one $brc)"; tail -n 3 "$UR/pth.out" "$UR/pthb.out"; fi

echo "== 3z10. a value that holds a slice beside a call that writes numbers through another (AGORA-2136)"
# `slice_put` over numbers writes a number over a number: its stub says no
# change through a borrow (hasThru false), and `put` may be handed `b`
hasthru() { grep -o 'function slice_put[^(]*([^;]*;[^;]*; hasThru [a-z]*' "$1" | grep -o 'hasThru [a-z]*' | sort -u; }
cat > "$UR/spu.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Bits { ( Slice u ) data i pos }

@ put Bits b ( Slice i ) out i k → i {
    ( slice_put [i] out k # i ( slice_at [u] . b data . b pos ) )
    ^ + . b pos 1
}

@ main → i {
    : ( Vec u ) src ( vec_new [u] )
    ( vec_push [u] src # u 7 )
    : ( Vec i ) dst ( vec_new [i] )
    ( vec_push [i] dst 0 )
    : Bits b @ Bits { ( slice_from_vec [u] src ) 0 }
    : i n ( put b ( slice_from_vec [i] dst ) 0 )
    ^ - + n ( vec_at [i] dst 0 ) 8
}
NU
"$C" certify "$UR/spu.nu" "${CA[@]}" > "$UR/spu.out" 2>&1; crc=$?
# (a loop's element is any number then: the term does not show the write)
cat > "$UR/spf.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Bits { ( Slice u ) data i pos }

@ sum [i a → i { : ~ i t 0 ~ x a { ? == x 3 { = t + t x } {} } ^ t }

@ put Bits b ( Slice i ) out i k → i {
    ( slice_put [i] out k # i ( slice_at [u] . b data . b pos ) )
    ^ + . b pos 1
}

@ main → i {
    : ( Vec u ) src ( vec_new [u] )
    ( vec_push [u] src # u 7 )
    : ( Vec i ) dst ( vec_new [i] )
    ( vec_push [i] dst 0 )
    : Bits b @ Bits { ( slice_from_vec [u] src ) 0 }
    : i n ( put b ( slice_from_vec [i] dst ) 0 )
    : [i lit [i | 1 2 3 ]
    ^ + ( sum lit ) - + n ( vec_at [i] dst 0 ) 11
}
NU
"$C" certify "$UR/spf.nu" "${CA[@]}" > "$UR/spf.out" 2>&1; frc=$?
# (an element of a slice `[T` read as the model holds it: the stub says the
# change. One of a slice of owners releases what it puts over, which no signature
# of a view says: it is not assumed, or an element kept across it would be
# accepted, which nurlc refuses (AGORA-2264))
cat > "$UR/spe.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Bits { ( Slice u ) data i pos }

@ sum [i a → i { ^ + . a 0 . a length }

@ put Bits b ( Slice i ) out i k → i {
    ( slice_put [i] out k # i ( slice_at [u] . b data . b pos ) )
    ^ + . b pos 1
}

@ main → i {
    : ( Vec u ) src ( vec_new [u] )
    ( vec_push [u] src # u 7 )
    : ( Vec i ) dst ( vec_new [i] )
    ( vec_push [i] dst 0 )
    : Bits b @ Bits { ( slice_from_vec [u] src ) 0 }
    : i n ( put b ( slice_from_vec [i] dst ) 0 )
    : [i lit [i | 1 2 3 ]
    ^ + ( sum lit ) - + n ( vec_at [i] dst 0 ) 12
}
NU
"$C" certify "$UR/spe.nu" "${CA[@]}" > "$UR/spe.out" 2>&1; erc=$?
cat > "$UR/spo.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

@ put ( Slice String ) out → v { ( slice_put [String] out 0 ( string_from `b` ) ) }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a` ) )
    ( put ( slice_from_vec [String] v ) )
    ^ - ( string_len ( vec_at [String] v 0 ) ) 1
}
NU
"$C" certify "$UR/spo.nu" "${CA[@]}" > "$UR/spo.out" 2>&1; orc=$?
sed 's/^    ( put ( slice_from_vec/    : String e ( vec_at [String] v 0 )\n&/; s/( string_len ( vec_at \[String\] v 0 ) )/( string_len e )/' "$UR/spo.nu" > "$UR/spk.nu"
"$C" certify "$UR/spk.nu" --core-only "${CA[@]}" > "$UR/spk.out" 2>&1; krc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/spu.out" && grep -q "term: Cert.elab" "$UR/spu.out" && [ "$(hasthru "$UR/spu.cert/manifest.json")" = "hasThru false" ] \
    && [ "$frc" = 0 ] && grep -q "term: Cert.elab" "$UR/spf.out" && grep -qE '\(\.sat [0-9]+ \(\.var [0-9]+\)\) \(\.seq \(\.seq \(\.assign [0-9]+ \(\.expr \.any\)\)' "$UR/spf.cert/Program.lean" \
    && [ "$erc" = 3 ] && [ "$(hasthru "$UR/spe.cert/manifest.json")" = "hasThru true" ] \
    && [ "$orc" = 2 ] && grep -q "what a slice it is handed views, changed" "$UR/spo.out" \
    && grep -q "string_len e" "$UR/spk.nu" && [ "$krc" = 2 ]; then
    ok "a value that holds a slice beside slice_put: accepted, a loop's element any number; one read by its elements refused; a slice of owners not assumed"
else bad "a value that holds a slice beside slice_put (certify rc $crc, loop $frc, element $erc, owners $orc, kept $krc)"; tail -n 3 "$UR/spu.out" "$UR/spf.out" "$UR/spe.out" "$UR/spo.out" "$UR/spk.out"; fi

echo "== 3z11. a Vec of numbers handed twice to a function that only writes numbers in it (AGORA-2151)"
cat > "$UR/two.nu" <<'NU'
$ `stdlib/core/vec.nu`

@ copy ( Vec u ) to i k ( Vec u ) from i j → v {
    : ~ i x 0
    ~ < x 4 { ( vec_put [u] to + k x ( vec_at [u] from + j x ) ) = x + x 1 }
}

@ shift ( Vec u ) v → v { ( copy v 4 v 0 ) }

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 7 )
    ~ < ( vec_len [u] v ) 8 { ( vec_push [u] v # u 1 ) }
    ( shift v )
    : ~ i t 0
    ~ x v { ? == # i x 7 { = t + t 1 } {} }
    ^ - t 2
}
NU
"$C" certify "$UR/two.nu" "${CA[@]}" > "$UR/two.out" 2>&1; crc=$?
# (the buffer may move under the second name, or be cut: refused as before)
sed 's/( vec_put \[u\] to + k x \(.*\) ) = x + x 1/( vec_push [u] to \1 ) = x + x 1/' "$UR/two.nu" > "$UR/twp.nu"
sed 's/~ < x 4 {/( vec_truncate [u] to 1 ) ~ < x 4 {/' "$UR/two.nu" > "$UR/twc.nu"
"$C" certify "$UR/twp.nu" "${CA[@]}" > "$UR/twp.out" 2>&1; prc=$?
"$C" certify "$UR/twc.nu" "${CA[@]}" > "$UR/twc.out" 2>&1; trc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/two.out" && grep -q "term: Cert.elab" "$UR/two.out" && ! grep -q "assumed:" "$UR/two.out" \
    && grep -q "vec_push \[u\] to" "$UR/twp.nu" && [ "$prc" = 3 ] && grep -q "vec_truncate" "$UR/twc.nu" && [ "$trc" = 3 ]; then
    ok "a Vec of numbers handed twice to a function that writes numbers in it: proved; grown or cut there: refused"
else bad "a Vec of numbers handed twice (certify rc $crc, grown $prc, cut $trc)"; tail -n 3 "$UR/two.out" "$UR/twp.out" "$UR/twc.out"; fi

echo "== 3z12. an element of a Vec in a field, handed back (AGORA-2154)"
cat > "$UR/fel.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Seg { ( Vec u ) data i at }

: Tab { i n ( Vec Seg ) segs ( Vec i ) seen }

@ seg_of Tab t i k → ?Seg { ^ ( vec_get [Seg] . t segs k ) }

@ size Tab t i k → i { ?? ( seg_of t k ) { T s → { ^ + . s at ( vec_len [u] . s data ) } F → { ^ 0 } } }

@ main → i {
    : ( Vec u ) d ( vec_new [u] )
    ( vec_push [u] d # u 7 )
    : ~ Tab t @ Tab { 1 ( vec_new [Seg] ) ( vec_new [i] ) }
    ( vec_push [Seg] . t segs @ Seg { d 3 } )
    ^ - ( size t 0 ) 4
}
NU
"$C" certify "$UR/fel.nu" "${CA[@]}" > "$UR/fel.out" 2>&1; crc=$?
# (a field of the element's own type beside it: which one is lent is not said;
# vec_get's own stub says it in both)
sed 's/( Vec i ) seen }/Seg last }/; s/( vec_new \[i\] ) }/@ Seg { ( vec_new [u] ) 0 } }/' "$UR/fel.nu" > "$UR/fe2.nu"
"$C" certify "$UR/fe2.nu" "${CA[@]}" > "$UR/fe2.out" 2>&1; brc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/fel.out" && grep -q "term: Cert.elab" "$UR/fel.out" && [ "$(grep -cF 'lends := [(0, .inner)]' "$UR/fel.cert/Program.lean")" = 2 ] \
    && grep -q "Seg last" "$UR/fe2.nu" && [ "$brc" = 3 ] && [ "$(grep -cF 'lends := [(0, .inner)]' "$UR/fe2.cert/Program.lean")" = 1 ]; then
    ok "an element of a Vec in a field, handed back: lent from inside the elements; beside a field of its type: as before"
else bad "an element of a Vec in a field, handed back (certify rc $crc, beside its type $brc)"; tail -n 3 "$UR/fel.out" "$UR/fe2.out"; fi

echo "== 3z13. a closure parameter handed to recover (AGORA-2171)"
# recover runs its closure at once and keeps nothing of it, nurlc's declared
# summary says: no closure that a thread could take is asked for, so one that
# views the caller's Vec will do. One whose Vec has ended stays refused.
cat > "$UR/rcv.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ guard i n ( @ v ) work → i {
    ?? ( recover work ) { T u → { ^ n } F e → { ^ 0 } }
}

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 3 )
    : i r ( guard 1 \ → v { : i z ( vec_len [i] a ) } )
    ?? ( recover \ → v { : i z ( vec_len [i] a ) } ) { T u → {} F e → {} }
    ^ - + r ( vec_len [i] a ) 2
}
NU
cat > "$UR/rcm.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ taken sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ guard i n ( @ v ) work → i {
    ?? ( recover work ) { T u → { ^ n } F e → { ^ 0 } }
}

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 3 )
    : ( @ v ) f \ → v { : i z ( vec_len [i] a ) }
    : i t ( taken a )
    ^ - + t ( guard 1 f ) 2
}
NU
"$C" certify "$UR/rcv.nu" "${CA[@]}" > "$UR/rcv.out" 2>&1; crc=$?
"$C" certify "$UR/rcm.nu" "${CA[@]}" > "$UR/rcm.out" 2>&1; brc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/rcv.out" && grep -q "term: Cert.elab" "$UR/rcv.out" && [ "$brc" = 3 ] && grep -q "^refused" "$UR/rcm.out"; then
    ok "a closure parameter handed to recover, one over the caller's Vec: accepted; run after its Vec ended: refused"
else bad "a closure parameter handed to recover (certify rc $crc, after its Vec ended $brc)"; tail -n 3 "$UR/rcv.out" "$UR/rcm.out"; fi

echo "== 3z14. a name that is a borrow on one path and an owner on another (AGORA-2102, AGORA-2104)"
# One binding of A2's is one or the other, so the name has an owner beside it
# (AGORA-2201), and the function is checked. (jo: json_obj_get's
# answer is lent, or nothing; its payload, or a value made there. jb: two lent
# payloads. cb: a cursor given an owner in a branch.)
cat > "$UR/jo.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/json.nu`

@ f Json p → String {
    ^ ( string_from ( json_as_str ?? ( json_obj_get p `name` ) { T v → v F _ → @ Json { JNull } } ) )
}

@ main → i {
    : Json o ( json_obj_new )
    ( json_obj_set o `name` ( json_str_lit `x` ) )
    : String r ( f o )
    ^ - ( string_len r ) 1
}
NU
cat > "$UR/jb.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/json.nu`

@ named Json ts → i {
    ?? ( json_arr_get ts 0 ) {
        T t → {
            : Json f ?? ( json_obj_get t `function` ) { T x → x F → t }
            ^ ?? ( json_obj_get f `name` ) { T v → ( nurl_str_len ( json_str_data v ) ) F → 0 }
        }
        F → {}
    }
    ^ 0
}

@ main → i {
    ^ ?? ( json_parse `[{"name":"abc"}]` ) { T j → - ( named j ) 3 F e → 1 }
}
NU
cat > "$UR/cb.nu" <<'NU'
$ `stdlib/core/string.nu`

@ clean String t → i {
    : String trimmed ( string_trim t )
    : ~ String body trimmed
    ? > ( string_len trimmed ) 2 {
        : String inner ( string_from `ab` )
        = body inner
    } {}
    ^ ( string_len body )
}

@ main → i {
    : String s ( string_from `abc` )
    ^ - ( clean s ) 2
}
NU
# (vg: an element of a Vec or a value made in its place, once and in a loop; an
# element or a parameter.)
cat > "$UR/vg.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ name_at ( Vec String ) v i n → i {
    : String r ?? ( vec_get [String] v n ) { T x → x F → ( string_from `none` ) }
    ^ + ( string_len r ) ( string_len r )
}

@ total ( Vec String ) v i n → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k n {
        : String r ?? ( vec_get [String] v k ) { T x → x F → ( string_from `none` ) }
        = s + s ( string_len r )
        = k + k 1
    }
    ^ s
}

@ name_or ( Vec String ) v String d i n → i {
    : String r ?? ( vec_get [String] v n ) { T x → x F → d }
    ^ ( string_len r )
}

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `abc` ) )
    : String d ( string_from `zz` )
    ^ - + + ( name_at v 0 ) ( name_at v 5 ) + ( total v 3 ) + ( name_or v d 0 ) ( name_or v d 5 ) 30
}
NU
# (ho: the name handed back. lo: given a value of its own in a loop.)
sed 's/→ i {$/→ String {/; s/^    ^ ( string_len body )/    ^ body/; s/^@ main → String/@ main → i/; s/( clean s ) 2/( string_len ( clean s ) ) 2/' "$UR/cb.nu" > "$UR/ho.nu"
cat > "$UR/lo.nu" <<'NU'
$ `stdlib/core/string.nu`

@ clean String t → i {
    : String trimmed ( string_trim t )
    : ~ String body trimmed
    : ~ i k 0
    ~ < k 3 { = body ( string_from `abcd` ) = k + k 1 }
    ^ ( string_len body )
}

@ main → i {
    : String s ( string_from `abc` )
    ^ - ( clean s ) 4
}
NU
# (AGORA-2233: what nurlc takes and the term has no step for. The function is
# assumed, by name, and the rest of the program checked. ch: the value is changed
# through the name. ol: a second name of a value, read after the first got its
# next one. pu: read after it went into a Vec.)
cat > "$UR/ch.nu" <<'NU'
$ `stdlib/core/string.nu`

@ clean ?String o → i {
    : String r ?? o { T x → x F → ( string_from `none` ) }
    ( string_push_str r `abc` )
    ^ ( string_len r )
}

@ main → i {
    : ?String o @ ?String { F }
    ^ - ( clean o ) 7
}
NU
cat > "$UR/ol.nu" <<'NU'
$ `stdlib/core/string.nu`

@ clean String t → i {
    : String d ( string_trim t )
    : ~ String body d
    : ~ i k 0
    : ~ i s 0
    ~ < k 2 {
        : String old body
        = body ( string_from `abcd` )
        = s + s ( string_len old )
        = k + k 1
    }
    ^ s
}

@ main → i {
    : String d ( string_from `abc` )
    ^ - ( clean d ) 7
}
NU
cat > "$UR/pu.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ clean ?String o → i {
    : ( Vec String ) w ( vec_new [String] )
    : String r ?? o { T x → x F → ( string_from `none` ) }
    ( vec_push [String] w r )
    ^ ( string_len r )
}

@ main → i {
    : ?String o @ ?String { F }
    ^ - ( clean o ) 4
}
NU
bo=""
for x in "jo f conditional" "jb named conditional" "cb clean proved" "vg name_at conditional" "vg total conditional" "vg name_or conditional" "ho clean proved" "lo clean proved" "ch clean unsupported" "ol clean unsupported" "pu clean unsupported"; do
    set -- $x
    "$C" certify "$UR/$1.nu" "${CA[@]}" > "$UR/$1.out" 2>&1 || bo="$bo $1:exit"
    grep -q "^accepted" "$UR/$1.out" || bo="$bo $1:verdict"
    python3 - "$UR/$1.cert/manifest.json" "$2" "$3" <<'EOF2' || bo="$bo $1:status"
import json, sys
f = {f["name"]: f for f in json.load(open(sys.argv[1], encoding="utf-8"))["coverage"]["functions"]}
sys.exit(0 if f[sys.argv[2]]["status"] == sys.argv[3] and f["main"]["status"] == ("proved" if sys.argv[3] == "proved" else "conditional") else 1)
EOF2
done
if [ -z "$bo" ]; then ok "a name that is a borrow on one path and an owner on another: checked where it is read, handed on or given in a loop (6 programs), its function assumed, by name, where the term has no step for what is done with it (3)"
else bad "a name that is a borrow on one path and an owner on another:$bo"; fi

echo "== 3z15. text of its own or a literal, and a parameter's beside them (AGORA-2170)"
# nurlc says ret_text=1 of a function whose every answer is its own or a
# literal (certify text_of_its_own_or_a_literal). One path that hands back a
# parameter's text, and it does not: the answer is somebody else's there, and
# nurlc says that each call tells (retdyn=1; AGORA-2267).
cat > "$UR/rtx.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ h s x b f i k → s {
    ? f { ^ ( nurl_str_cat x `b` ) } {}
    ? > k 0 { ^ x } {}
    ^ ``
}

@ main → i { ^ - ( nurl_str_len ( h `a` F 1 ) ) 1 }
NU
"$NURLC" --emit-core tools/ncore/certify/text_of_its_own_or_a_literal.nu 2> /dev/null | grep -P "^sum\t" > "$UR/rta.sum"
"$NURLC" --emit-core "$UR/rtx.nu" 2> /dev/null | grep -P "^sum\t" > "$UR/rtx.sum"
"$C" certify "$UR/rtx.nu" "${CA[@]}" > "$UR/rtx.out" 2>&1; crc=$?
if [ "$(grep -c "ret_text=1" "$UR/rta.sum")" = 2 ] && grep -qP "^sum\th\t" "$UR/rtx.sum" && ! grep -q "ret_text" "$UR/rtx.sum" && grep -P "^sum\th\t" "$UR/rtx.sum" | grep -q "retdyn=1" \
    && [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/rtx.out" && grep -q "M.leak proved" "$UR/rtx.out"; then
    ok "text of its own or a literal is said (ret_text), and not where a parameter's text is handed back beside them: that one answers per call, proved"
else bad "text of its own or a literal (ret_text), a parameter's beside them (certify rc $crc)"; cut -c1-200 "$UR/rta.sum" "$UR/rtx.sum"; tail -n 3 "$UR/rtx.out"; fi

echo "== 3z16. a closure's code whose literal is in a function with no term (AGORA-2169)"
# The code is checked, and what it does to its parameter read off its own
# summary: it pushes into the Vec it is run on. One that reads a view of it
# after the push stays refused.
cat > "$UR/cnt.nu" <<'NU'
// A closure's code whose literal is in a function with no term (AGORA-2169):
// `either` can be neither translated nor assumed (text of its own, or one that
// its parameter only views), so `shown`, which calls it, and main's body have
// none.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

@ either ( Vec s ) x b f → s {
    ? f { ^ ( nurl_str_int 4 ) } {}
    ^ ( vec_at [s] x 0 )
}

@ shown s t ( Locked ( Vec i ) ) a i n → i {
    : ( Vec s ) ts ( vec_new [s] )
    ( vec_push [s] ts t )
    : s u ( either ts F )
    ( locked_with [( Vec i )] a \ ( Vec i ) w → v { ( vec_push [i] w n ) } )
    ^ ( nurl_str_len u )
}

@ filled i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v k ) = k + k 1 }
    ^ v
}

@ main → i {
    : ( Locked ( Vec i ) ) a ( locked_new [( Vec i )] ( filled 2 ) )
    ^ - ( shown `x` a 3 ) 1
}
NU
cat > "$UR/cnb.nu" <<'NU'
// A closure's code whose literal is in a function with no term (AGORA-2169):
// `either` can be neither translated nor assumed (text of its own, or one that
// its parameter only views), so `shown`, which calls it, and main's body have
// none.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

@ either ( Vec s ) x b f → s {
    ? f { ^ ( nurl_str_int 4 ) } {}
    ^ ( vec_at [s] x 0 )
}

@ shown s t ( Locked ( Vec i ) ) a i n → i {
    : ( Vec s ) ts ( vec_new [s] )
    ( vec_push [s] ts t )
    : s u ( either ts F )
    ( locked_with [( Vec i )] a \ ( Vec i ) w → v { : ( Slice i ) z ( slice_from_vec [i] w ) ( vec_push [i] w n ) : i q ( slice_len [i] z ) } )
    ^ ( nurl_str_len u )
}

@ filled i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v k ) = k + k 1 }
    ^ v
}

@ main → i {
    : ( Locked ( Vec i ) ) a ( locked_new [( Vec i )] ( filled 2 ) )
    ^ - ( shown `x` a 3 ) 1
}
NU
"$C" certify "$UR/cnt.nu" "${CA[@]}" > "$UR/cnt.out" 2>&1; crc=$?
"$C" certify "$UR/cnb.nu" "${CA[@]}" > "$UR/cnb.out" 2>&1; brc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/cnt.out" && grep -q "term: Cert.elab" "$UR/cnt.out" && grep -q "left out: 3 function(s) with no term" "$UR/cnt.out" \
    && grep -A2 "^def fn0 " "$UR/cnt.cert/Program.lean" | tr -d '\n' | grep -qF '((.inout .drop), (.vec .int))' && [ "$brc" = 3 ] && grep -q "^refused" "$UR/cnb.out"; then
    ok "a closure's code whose literal is in a function with no term: its changed parameter taken so, accepted; a view read after the push: refused"
else bad "a closure's code whose literal is in a function with no term (certify rc $crc, a view read after the push $brc)"; tail -n 3 "$UR/cnt.out" "$UR/cnb.out"; fi
echo "== 3z17. a text written through a slice of it (AGORA-2212)"
# slice_put's stub says that a number written over a number harms nothing: so
# of a buffer's, and not of a literal's text, which may not be written. nurlc
# refuses the write (textw=1 of the function that hands the text on), so there
# is no term and no stub of that function; the same writer over a Vec's
# numbers is checked.
cat > "$UR/txw.nu" <<'NU'
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ put ( Slice u ) x → v { ( slice_put [u] x 0 # u 65 ) }

@ main → i {
    : ( Vec ( Slice u ) ) w ( vec_new [( Slice u )] )
    ( vec_push [( Slice u )] w ( slice_of_str `abc` ) )
    ( put ( vec_at [( Slice u )] w 0 ) )
    ^ 0
}
NU
sed 's/( slice_of_str `abc` )/( slice_from_vec [u] b )/; s/^    : ( Vec ( Slice u ) ) w /    : ( Vec u ) b ( vec_new [u] ) ( vec_push [u] b # u 1 )\n&/' "$UR/txw.nu" > "$UR/txb.nu"
bt=""
for x in tools/fuzz/holes/slice_of_a_text_*_refused.nu "$UR/txw.nu"; do
    "$NURLC" --emit-core "$x" 2> /dev/null | grep -qP "^sum\tmain\t.*\ttextw=1(\t|$)" || bt="$bt $(basename "$x" .nu):textw"
done
"$C" certify "$UR/txw.nu" "${CA[@]}" > "$UR/txw.out" 2>&1; crc=$?
"$C" certify "$UR/txb.nu" "${CA[@]}" > "$UR/txb.out" 2>&1; brc=$?
if [ -z "$bt" ] && [ "$crc" = 2 ] && grep -q "a write into a text" "$UR/txw.out" && [ "$brc" = 0 ] && grep -q "^accepted" "$UR/txb.out" && grep -q 'slice_from_vec \[u\] b' "$UR/txb.nu" \
    && ! "$NURLC" --emit-core "$UR/txb.nu" 2> /dev/null | grep -q "textw"; then
    ok "a text written through a slice of it: said (textw), no certificate; the same writer over a Vec's numbers: accepted"
else bad "a text written through a slice of it:$bt (certify rc $crc, over a Vec's numbers $brc)"; tail -n 3 "$UR/txw.out" "$UR/txb.out"; fi

echo "== 3z18. a row of pixels by vectors (AGORA-2234)"
# __png_up's loop (packages/image): windows of three slices, two vectors read
# of each, added and stored. Checked, with the library's loads and stores
# (slice_v128, slice_put_v128) assumed by name.
cat > "$UR/sv.nu" <<'NU'
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

@ up ( Slice u ) row ( Slice u ) src ( Slice u ) above → i {
    : i last - ( slice_len [u] row ) 32
    : ~ i x 0
    ~ <= x last {
        : ( Slice u ) s ( slice_window [u] src x 32 )
        : ( Slice u ) u2 ( slice_window [u] above x 32 )
        : v128 a ( nurl_v128_add8 ( slice_v128 s 0 ) ( slice_v128 u2 0 ) )
        : v128 b2 ( nurl_v128_add8 ( slice_v128 s 16 ) ( slice_v128 u2 16 ) )
        : ( Slice u ) r ( slice_window [u] row x 32 )
        ( slice_put_v128 r 0 a )
        ( slice_put_v128 r 16 b2 )
        = x + x 32
    }
    ^ x
}

@ bytes i n u v → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] b v ) = k + k 1 }
    ^ b
}

@ main → i {
    : ( Vec u ) a ( bytes 64 # u 1 )
    : ( Vec u ) b ( bytes 64 # u 2 )
    : ( Vec u ) c ( bytes 64 # u 0 )
    : i n ( up ( slice_from_vec [u] c ) ( slice_from_vec [u] a ) ( slice_from_vec [u] b ) )
    ^ - + n # i ( vec_at [u] c 40 ) 67
}
NU
"$C" certify "$UR/sv.nu" "${CA[@]}" > "$UR/sv.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "^accepted" "$UR/sv.out" && grep -q "term: Cert.elab" "$UR/sv.out" && python3 - "$UR/sv.cert/manifest.json" <<'EOF2'
import json, sys
f = {f["name"]: f["status"] for f in json.load(open(sys.argv[1], encoding="utf-8"))["coverage"]["functions"]}
sys.exit(0 if f == {"up": "conditional", "bytes": "conditional", "main": "conditional"} else 1)
EOF2
then ok "a row of pixels by vectors: checked, the library's loads and stores assumed"
else bad "a row of pixels by vectors (certify rc $crc)"; tail -n 4 "$UR/sv.out"; fi

# (A foreign function a program declares under such a name is none of the
# compiler's: what its `&` line says it writes, it writes.)
for n in nurl_v128_custom other_custom; do
    printf '$ `stdlib/core/vec.nu`\n& `c` @ %s *u p i n → i\nunsafe @ w ( Vec u ) v → i { ^ ( %s ( vec_data [u] v ) 1 ) }\n@ main → i { : ( Vec u ) v ( vec_new [u] ) ( vec_push [u] v # u 1 ) ^ ( w v ) }\n' $n $n > "$UR/$n.nu"
    "$C" certify "$UR/$n.nu" --core-only --out "$UR/$n.cert" "${CA[@]}" > "$UR/$n.out" 2>&1
    grep -q "term: Cert.elab" "$UR/$n.out" && grep "body := (.seq .* .panic)" "$UR/$n.cert/Program.lean" > "$UR/$n.stub"
done
if [ -s "$UR/nurl_v128_custom.stub" ] && grep -q "\.edit true 0" "$UR/nurl_v128_custom.stub" && cmp -s "$UR/nurl_v128_custom.stub" "$UR/other_custom.stub"; then
    ok "a foreign function named as a vector operation is: its stub writes what its declaration says"
else bad "a foreign function named as a vector operation is"; cat "$UR/nurl_v128_custom.stub" "$UR/other_custom.stub"; tail -n 2 "$UR/nurl_v128_custom.out"; fi

echo "== 3z18b. a number written where an Arc shares it (AGORA-2245)"
# slice_put's stub changes nothing through a borrow. Another thread may read
# what an Arc shares: nurlc refuses the write (sharew=1 of the function that
# hands the view on, through any calls), so there is no term and no stub of that
# function, with --core-only too; the same writer over a Vec is checked.
cat > "$UR/shw.nu" <<'NU'
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

@ fill ( Slice u ) s → v { ( slice_put [u] s 0 # u 7 ) }

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 1 )
    : ( Arc ( Vec u ) ) a ( arc_new [( Vec u )] v )
    ( fill ( slice_from_vec [u] ( arc_get [( Vec u )] a ) ) )
    ^ 0
}
NU
sed 's/^    : ( Arc .*$//; s/( arc_get \[( Vec u )\] a )/v/' "$UR/shw.nu" > "$UR/shb.nu"
bt=""
for x in tools/fuzz/holes/arc_payload_changed_by_a_word_store_refused.nu "$UR/shw.nu"; do
    [ "$("$NURLC" --emit-core "$x" 2> /dev/null | awk -F'\t' '$1 == "sum" && /\tsharew=1/ { print $2 }')" = main ] || bt="$bt $(basename "$x" .nu):sharew"
    "$C" certify "$x" --core-only --out "$UR/shw.cert" "${CA[@]}" > "$UR/shw.out" 2>&1; crc=$?
    [ "$crc" = 2 ] && grep -q "a write into what an Arc shares" "$UR/shw.out" || bt="$bt $(basename "$x" .nu):$crc"
done
"$C" certify "$UR/shb.nu" "${CA[@]}" > "$UR/shb.out" 2>&1; brc=$?
if [ -z "$bt" ] && [ "$brc" = 0 ] && grep -q "^accepted" "$UR/shb.out" && grep -q 'slice_from_vec \[u\] v' "$UR/shb.nu" \
    && ! "$NURLC" --emit-core "$UR/shb.nu" 2> /dev/null | grep -q "sharew"; then
    ok "a number written where an Arc shares it: said (sharew), no certificate; the same writer over a Vec's numbers: accepted"
else bad "a number written where an Arc shares it:$bt (over a Vec's numbers $brc)"; tail -n 3 "$UR/shw.out" "$UR/shb.out"; fi

echo "== 3z19. a program that nurlc refuses is not accepted (AGORA-1983)"
# The checker accepts the term of this one, the closure being assumed. nurlc
# refuses it: the second run of the closure would panic.
NP=tools/fuzz/holes/closure_local_hands_a_captured_payload_to_a_sink_twice.nu
"$C" certify "$NP" --out "$UR/np.cert" "${CA[@]}" > "$UR/np.out" 2>&1; crc=$?
"$C" verify "$UR/np.cert" --formal "$ROOT/formal" > "$UR/np.ver" 2>&1; vrc=$?
"$C" certify "$NP" --core-only --out "$UR/nq.cert" "${CA[@]}" > "$UR/nq.out" 2>&1; qrc=$?
"$C" verify "$UR/nq.cert" --formal "$ROOT/formal" > "$UR/nq.ver" 2>&1; qv=$?
"$C" verify "$UR/nq.cert" --core-only --formal "$ROOT/formal" > "$UR/nr.ver" 2>&1; qw=$?
# (nurlc prints the sources, too: a comment that reads like an error is none.)
{ echo '// see x.nu:1:1: error: /tmp/nothing'; cat "$NP"; } > "$UR/ne.nu"
"$C" certify "$UR/ne.nu" --out "$UR/ne.cert" "${CA[@]}" > "$UR/ne.out" 2>&1; nrc=$?
"$C" verify "$UR/ne.cert" --formal "$ROOT/formal" > /dev/null 2>&1; nv=$?
"$C" report "$UR/nq.cert" > "$UR/nq.rep" 2>&1
if [ "$crc" = 2 ] && [ "$nrc" = 2 ] && [ "$nv" = 0 ] && grep -q "^unsupported: nurlc refuses the program: .*ne.nu:14:5: error: 'c' holds 'x'" "$UR/ne.out" && grep -rqs -e "nurl verify <bundle> --core-only" "$UR/nq.rep" "$UR/nq.cert" && grep -q "^unsupported: nurlc refuses the program: $NP:13:5: error: 'c' holds 'x'" "$UR/np.out" && [ "$vrc" = 0 ] \
    && [ ! -e "$UR/np.cert/Claims.lean" ] && [ "$qrc" = 0 ] && grep -q "^accepted" "$UR/nq.out" && [ "$qv" = 1 ] \
    && grep -q "FAIL.*nurlc compiles the accepted program" "$UR/nq.ver" && [ "$qw" = 0 ]; then
    ok "a program that nurlc refuses: unsupported, with nurlc's error; with --core-only its core IR is judged, and verify takes that bundle only when asked to"
else bad "a program that nurlc refuses (certify $crc, verify $vrc; --core-only: $qrc, verify $qv, $qw)"; head -2 "$UR/np.out" "$UR/nq.out"; grep FAIL "$UR/np.ver" "$UR/nq.ver" "$UR/nr.ver" | head -4; fi

echo "== 3z21. text out of a struct with a share in it, or the text handed in (AGORA-2258)"
# The function's result views \`d\` on one path and the struct on the other. A
# type with a share in it (a HashMap) was left out of what the result views, so
# the checker refused a correct function. The body is checked against it, so a
# caller that reads the text after the struct's end is still refused.
cat > "$UR/tx.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`

: Md { ( Vec String ) names ( HashMap String i ) of }

@ name Md m i k s d → s {
    ? < k 0 { ^ d } {}
    ^ ( string_data ( vec_at [String] . m names k ) )
}

@ end sink Md m → i { ^ 0 }

@ main → i {
    : Md m @ Md { ( vec_new [String] ) ( map_new [String i] ) }
    ( vec_push [String] . m names ( string_from `n` ) )
    : s t ( name m 0 `d` )
    : i n ( nurl_str_len t )
    ^ + ( end m ) - n 1
}
NU
sed 's/^    : i n ( nurl_str_len t )$//; s/- n 1/- ( nurl_str_len t ) 1/' "$UR/tx.nu" > "$UR/ty.nu"
"$C" certify "$UR/tx.nu" "${CA[@]}" > "$UR/tx.out" 2>&1; crc=$?
"$C" certify "$UR/ty.nu" --core-only "${CA[@]}" > "$UR/ty.out" 2>&1; brc=$?
if [ "$crc" = 0 ] && grep -q "term: Cert.elab" "$UR/tx.out" && [ "$brc" = 3 ] && grep -q "^refused: the verified checker refuses main" "$UR/ty.out"; then
    ok "text out of a struct with a share in it: checked, Cert.elab proved; read after the struct's end: refused"
else bad "text out of a struct with a share in it (certify $crc, read after the end $brc)"; tail -n 3 "$UR/tx.out" "$UR/ty.out"; fi

echo "== 3z22. lent text handed on by functions that stand above its maker (AGORA-2266)"
# At once, by a name, or through one another: none of it is theirs to release,
# and nurlc says so (ret_unowned=1) whatever the order of the functions. Of a
# maker that answers a text of its own it says no such thing, nor of a name that
# is given another text later.
cat > "$UR/lo.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names { ( Vec String ) v i n }

@ outer Names m i k → s { ^ ( inner m k ) }

@ inner Names m i k → s {
    ? < k 0 { ^ `none` } {}
    : s t ( at m k )
    ^ t
}

@ even Names m i k → s { ? > k 1 { ^ ( odd m - k 1 ) } {} ^ ( at m 0 ) }

@ odd Names m i k → s { ? > k 1 { ^ ( even m - k 1 ) } {} ^ ( at m 0 ) }

@ at Names m i k → s { ^ ( string_data ( vec_at [String] . m v k ) ) }

@ main → i {
    : Names m @ Names { ( vec_new [String] ) 0 }
    ( vec_push [String] . m v ( string_from `n` ) )
    ^ - + ( nurl_str_len ( outer m 0 ) ) ( nurl_str_len ( even m 3 ) ) 2
}
NU
cat > "$UR/lf.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names { ( Vec String ) v i n }

@ fresh Names m i k → s { ^ ( made k ) }

@ later Names m i k → s {
    : ~ s t ( at m k )
    ? > k 3 { = t ( nurl_str_int k ) } {}
    ^ t
}

@ made i k → s { ^ ( nurl_str_int k ) }

@ at Names m i k → s { ^ ( string_data ( vec_at [String] . m v k ) ) }

@ main → i {
    : Names m @ Names { ( vec_new [String] ) 0 }
    ^ - ( nurl_str_len ( fresh m 7 ) ) 1
}
NU
"$C" certify "$UR/lo.nu" "${CA[@]}" > "$UR/lo.out" 2>&1; crc=$?
"$C" certify "$UR/lf.nu" "${CA[@]}" > "$UR/lf.out" 2>&1; frc=$?
lu=$("$NURLC" --emit-core "$UR/lo.nu" 2> /dev/null | awk -F'\t' '$1 == "sum" && /\tret_unowned=1/ { print $2 }' | grep -x "outer\|inner\|even\|odd\|at" | sort | tr '\n' ' ')
lw=$("$NURLC" --emit-core "$UR/lf.nu" 2> /dev/null | awk -F'\t' '$1 == "sum" && /\tret_unowned=1/ { print $2 }' | grep -x "fresh\|later\|made\|at" | tr '\n' ' ')
if [ "$crc" = 0 ] && [ "$frc" = 0 ] && grep -q "M.safe proved" "$UR/lo.out" && grep -q "M.leak proved" "$UR/lf.out" && [ "$lu" = "at even inner odd outer " ] && [ "$lw" = "at " ]; then
    ok "lent text handed on above its maker: said (ret_unowned), proved; not said of a maker's own text, nor of a name given another"
else bad "lent text handed on above its maker (certify $crc, a text of its own $frc, said of: $lu; of the others: $lw)"; tail -n 3 "$UR/lo.out"; fi

echo "== 3z23. raw text of a function's own on some calls, a parameter's on others (AGORA-2267)"
# nurlc says it answers per call (retdyn=1, retost=1, lkind), and the caller
# hands it an owner cell: by a name, in a loop, and kept as a copy.
cat > "$UR/td.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names { ( Vec String ) v i n }

@ name_of Names m i k → s {
    ? > k 9 { ^ ( nurl_str_int k ) } {}
    ^ ( string_data ( vec_at [String] . m v k ) )
}

@ main → i {
    : Names m @ Names { ( vec_new [String] ) 0 }
    ( vec_push [String] . m v ( string_from `n` ) )
    : s t ( name_of m 0 )
    : ~ i n ( nurl_str_len t )
    : ~ i k 0
    ~ < k 2 { : s u ( name_of m * k 12 ) = n + n ( nurl_str_len u ) = k + k 1 }
    : String kept ( string_from ( name_of m 0 ) )
    ( vec_clear [String] . m v )
    ^ - + n ( string_len kept ) 5
}
NU
"$C" certify "$UR/td.nu" "${CA[@]}" > "$UR/td.out" 2>&1; crc=$?
tw=$("$NURLC" --emit-core "$UR/td.nu" 2> /dev/null | awk -F'\t' '$1 == "sum" && $2 == "name_of"' | grep -o "retdyn=1\|retost=1\|lkind=20" | tr '\n' ' ')
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$UR/td.out" && grep -q "M.leak proved" "$UR/td.out" && grep -q "term: Cert.elab" "$UR/td.out" && [ "$tw" = "retdyn=1 retost=1 lkind=20 " ]; then
    ok "raw text owned or lent per call: read through an owner cell, proved, the term the kernel's"
else bad "raw text owned or lent per call (certify $crc, nurlc says: $tw)"; tail -n 4 "$UR/td.out"; fi

# …and a temporary that the answer may be out of is released before the answer
# is read: nurlc does not write that, and a core IR that says it is refused
# (CodeRabbit on github#4531). The name of a `String` answered so takes the
# temporary over, and its `drop` stands before the read: proved.
cat > "$UR/te.nu" <<'NU'
$ `stdlib/core/string.nu`
@ g String x i k → s { ? > k 3 { ^ ( nurl_str_int k ) } {} ^ ( string_data x ) }
@ main → i { ^ - ( nurl_str_len ( g ( string_from `ab` ) 0 ) ) 2 }
NU
"$NURLC" --emit-core "$UR/te.nu" > "$UR/te.core" 2> /dev/null
python3 - "$UR/te.core" "$UR/te2.core" <<'EOF2'
import re, sys
s = open(sys.argv[1], encoding="utf-8").read()
i = s.index("\nfn\tmain\t"); j = s.index("\nendfn", i); m = s[i:j]
t = re.search(r"\nlet (\d+) call string_from .*", m)[1]
g = re.search(r"\nlet \d+ call g .*", m)
assert m.count("\ndrop %s\n" % t) == 1 and m.index("\ndrop %s\n" % t) > g.end()
m = m.replace("\ndrop %s\n" % t, "\n", 1); m = m[:g.end()] + "\ndrop %s" % t + m[g.end():]
open(sys.argv[2], "w", encoding="utf-8").write(s[:i] + m + s[j:])
EOF2
"$C" translate "$UR/te.core" > "$UR/te.out" 2>&1; erc=$?
"$C" translate "$UR/te2.core" > "$UR/te2.out" 2>&1; e2rc=$?
"$C" certify tools/fuzz/holes/string_of_a_call_or_the_temporary_it_was_handed_runs_clean.nu "${CA[@]}" --out "$UR/ts.cert" > "$UR/ts.out" 2>&1; src=$?
if [ "$erc" = 0 ] && [ "$e2rc" = 2 ] && grep -q "read after its drop" "$UR/te2.out" && [ "$src" = 0 ] && grep -q "M.safe proved" "$UR/ts.out"; then
    ok "a temporary released before the text that may be out of it is read: refused; a String's, which the name takes over: proved"
else bad "a temporary released before the text that may be out of it is read ($erc, $e2rc; a String's $src)"; head -3 "$UR/te2.out" "$UR/ts.out" | cut -c1-200; fi

echo "== 3z20. a share whose end runs a destructor of the program's own (AGORA-2235)"
# An Arc of a struct with a % Drop: a library handle whose state the term does
# not show (`p` on its `ty` line), made and read by library functions that are
# assumed. The destructor runs where the last share ends, at no step of the
# term: a row of its own says so, and it is among what a run can enter.
cat > "$UR/hd.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: Res { i h String name }
% Drop Res { @ drop Res r → v { ( nurl_println ( string_data . r name ) ) } }

@ open i h → ( Arc Res ) { ^ ( arc_new [Res] @ Res { h ( string_from `res` ) } ) }

@ use ( Arc Res ) a → i { : ( Arc Res ) b ( arc_clone [Res] a ) ^ . ( arc_get [Res] b ) h }

@ again ( Arc Res ) a → i { : ( Arc Res ) b ( arc_clone [Res] a ) : ( Arc Res ) c ( arc_clone [Res] b ) ^ 0 }

@ main → i { : ( Arc Res ) a ( open 7 ) ^ + ( again a ) - ( use a ) 7 }
NU
# (a closure in it: nurlc says nothing of what its end runs, so no type)
sed 's/: Res { i h String name }/: Res { i h String name ( @ v ) f }/; s/( string_from `res` ) }/( string_from `res` ) \\ → v { } }/' "$UR/hd.nu" > "$UR/hc.nu"
"$C" certify "$UR/hd.nu" "${CA[@]}" > "$UR/hd.out" 2>&1; crc=$?
"$C" verify "$UR/hd.cert" --formal "$ROOT/formal" > "$UR/hd.ver" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$UR/hd.out" \
    && [ "$("$NURLC" --emit-core "$UR/hd.nu" 2> /dev/null | awk -F'\t' '$1 == "ty" && $2 == "%Arc__Res" { print $4 }')" = "1c-ht--l-p" ] \
    && [ "$("$NURLC" --emit-core "$UR/hc.nu" 2> /dev/null | awk -F'\t' '$1 == "ty" && $2 == "%Arc__Res" { print $4 }')" = "1cdht--l--" ] \
    && python3 - "$UR/hd.cert/manifest.json" <<'EOF2'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
f = {x["name"]: x["status"] for x in m["coverage"]["functions"]}
# (`again`: a new share is one count more of a state the term does not show)
assert f["main"] == f["drop__Res"] == f["again"] == "conditional", f
assert open(sys.argv[1].replace("manifest.json", "Program.lean"), encoding="utf-8").read().count(".lockClone ") == 2
row = [r for r in m["ledger"] if r["id"] == "hidden-destructors"]
assert len(row) == 1 and row[0]["what"].endswith(": drop__Res"), row
assert all("hidden-destructors" in c["premises"] for c in m["claims"] if c["id"] in ("M.safe", "M.leak", "N.cap")), m["claims"]
assert "drop__Res" in [x["name"] for x in m["capabilities"]["functions"]], m["capabilities"]
EOF2
then ok "a share whose end runs a destructor of the program's own: the row names it, N.cap counts it, Cert.elab proved, verifies; with a closure beside it, no such type"
else bad "a share whose end runs a destructor of the program's own (certify $crc, verify $vrc)"; tail -n 4 "$UR/hd.out"; grep FAIL "$UR/hd.ver" | head -3; fi
# (the row taken out of the ledger, and the premises with it)
cp -r "$UR/hd.cert" "$UR/he.cert"
python3 - "$UR/he.cert/manifest.json" <<'EOF2'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
m["ledger"] = [r for r in m["ledger"] if r["id"] != "hidden-destructors"]
for c in m["claims"]: c["premises"] = [p for p in c["premises"] if p != "hidden-destructors"]
json.dump(m, open(sys.argv[1], "w", encoding="utf-8"))
EOF2
"$C" verify "$UR/he.cert" --formal "$ROOT/formal" > "$UR/he.ver" 2>&1; vrc=$?
if [ "$vrc" = 1 ] && grep -q "FAIL.*ledger" "$UR/he.ver"; then ok "...and the bundle without that row does not verify"
else bad "a bundle without the row of its hidden destructors (verify $vrc)"; fi
fi

echo "== 4. every manifest against docs/dev/certificate.schema.json"
if python3 -c "import jsonschema" 2> /dev/null; then
    manifests=()
    part A && manifests+=("$TMP"/progs/*/*.cert/manifest.json "$B/manifest.json" "$E/manifest.json" "$P/fast.cert/manifest.json" "$TMP/cov/two_gaps.cert/manifest.json" "$CC/cond.cert/manifest.json" "$CC/cond_refused.cert/manifest.json" "$CC/tcond.cert/manifest.json" "$CC/tcond_refused.cert/manifest.json" "$TMP/pkg/main.cert/manifest.json" ${BB_MANIFEST:+"$BB_MANIFEST"})
    part B && manifests+=("$TMP"/ncap/*.cert/manifest.json)
    part C && manifests+=("$FM/fm.cert/manifest.json" "$FM/nomodel.cert/manifest.json" "$UR/unreached_functions_left_out.cert/manifest.json" "$UR/reached_through_no_call.cert/manifest.json" "$UR/function_with_no_term.cert/manifest.json" "$UR/function_with_no_term_starts_a_thread.cert/manifest.json" "$UR/global_with_no_term.cert/manifest.json" "$WB/manifest.json")
    if python3 - "$ROOT/docs/dev/certificate.schema.json" "${manifests[@]}" <<'EOF2'
import json, sys, jsonschema
schema = json.load(open(sys.argv[1]))
bad = 0
for p in sys.argv[2:]:
    try:
        jsonschema.validate(json.load(open(p)), schema)
    except jsonschema.ValidationError as e:
        bad += 1
        print(f"        {p}: {e.message}")
sys.exit(1 if bad else 0)
EOF2
    then ok "every manifest is a nurl-cert/3 manifest"; else bad "every manifest is a nurl-cert/3 manifest"; fi
else
    echo "  SKIP  the schema check: python3 has no jsonschema module"
fi

echo "== 5. the review document (AGORA-1012)"
R="$TMP/report"; mkdir -p "$R"
if part A; then   # (to the next `if part`)
# an accepted bundle: deterministic, both languages, the three blocks, the ledger, how to check
if "$C" report "$B" > "$R/a.md" 2> "$R/a.err" && "$C" report "$B" > "$R/b.md" && cmp -s "$R/a.md" "$R/b.md" \
    && grep -q '^# Certificate review: ' "$R/a.md" \
    && grep -q '^## Memory safety$' "$R/a.md" && grep -q '^## What it does$' "$R/a.md" && grep -q '^## What it does not do$' "$R/a.md" \
    && grep -q '^# Sertifikaatin katselmointi: ' "$R/a.md" \
    && grep -q '^## Muistiturvallisuus$' "$R/a.md" && grep -q '^## Mitä se tekee$' "$R/a.md" && grep -q '^## Mitä se ei tee$' "$R/a.md" \
    && grep -q '^## Trust ledger$' "$R/a.md" && grep -q '^## Luottamusloki$' "$R/a.md" \
    && grep -q '^## How to check this yourself$' "$R/a.md" && grep -q 'nurl verify ' "$R/a.md" \
    && grep -q '^\*\*Weakest status: ' "$R/a.md"; then
    ok "the review document: deterministic, both languages, the three blocks, the ledger, how to check"
else bad "the review document"; sed 's/^/        /' "$R/a.err"; fi
# --out writes the same bytes as stdout
if "$C" report "$B" --out "$R/out.md" > /dev/null 2>&1 && cmp -s "$R/a.md" "$R/out.md"; then
    ok "report --out writes the same bytes as stdout"
else bad "report --out writes the same bytes as stdout"; fi
# every claim line names a claim id of the manifest (R2, the md form of the DOM walk)
if python3 - "$B/manifest.json" "$R/a.md" <<'EOF3'
import json, re, sys
m = json.load(open(sys.argv[1]))
ids = {c["id"] for c in m["claims"]}
bad = 0
seen = 0
for line in open(sys.argv[2]):
    mm = re.match(r"^- \*\*(.+?)\*\* \(", line)
    if mm:
        seen += 1
        if mm.group(1) not in ids:
            bad += 1; print("        claim line names no claim of the manifest:", line.strip())
if seen == 0:
    print("        no claim lines found in the report at all — the check would pass vacuously")
sys.exit(1 if bad or seen == 0 else 0)
EOF3
then ok "every claim line of the report names a claim of the manifest"
else bad "every claim line of the report names a claim of the manifest"; fi
# a refused bundle: nothing above open, and the never block says not claimed
if "$C" report "$CC/cond_refused.cert" > "$R/ref.md" 2> /dev/null \
    && grep -q '^\*\*Weakest status: open' "$R/ref.md" \
    && grep -qF 'Not claimed: what it never does' "$R/ref.md" \
    && ! grep -qF '** (proved' "$R/ref.md" && ! grep -qF '** (validated' "$R/ref.md" && ! grep -qF '** (assumed' "$R/ref.md"; then
    ok "a refused bundle's report claims nothing above open"
else bad "a refused bundle's report claims nothing above open"; sed 's/^/        /' "$R/ref.md"; fi
fi

if part C; then   # (to the next `if part`)
# a bundle with --model: F.model proved appears in What it does
if "$C" report "$FM/fm.cert" > "$R/fm.md" 2> /dev/null && grep -qF -- '- **F.model** (proved' "$R/fm.md"; then
    ok "a bundle with --model reports F.model proved"
else bad "a bundle with --model reports F.model proved"; fi
fi

if part A; then   # (to the next `if part`)
echo "== 5y. the verdict and Cert.elab in parts (AGORA-1632)"
# A large program's checks are several theorems, each about a range of its
# functions. tests/parts_unit.nu states small bundles so, a part every 200
# bytes: one thread, functions assumed, threads, both, globals set at start.
# Lean proves the same claims, and the same term. And a term that is not the
# words' is not proved, whichever of its functions it differs in: in a part,
# in a function that spawns (left to the last theorem), in an interface.
PT="$TMP/parts"; mkdir -p "$PT"
if ( cd packages/nurl-cert && build_prog tests/parts_unit.nu "$PT/parts_unit" -O0 ) > "$PT/build" 2>&1; then
    bad5=""; npt=0
    for b in "$TMP/progs/struct_fields_read/struct_fields_read.cert" \
             "$TMP/progs/thread_spawned_with_a_number_capture/thread_spawned_with_a_number_capture.cert" \
             "$TMP/progs/thread_sends_on_a_channel_main_receives/thread_sends_on_a_channel_main_receives.cert" \
             "$TMP/progs/thread_sends_on_a_global_channel/thread_sends_on_a_global_channel.cert" \
             "$CC/cond.cert" "$CC/tcond.cert" "$RB/init.cert"; do
        n="$(basename "$b" .cert)"; rm -rf "$PT/$n"; cp -r "$b" "$PT/$n"
        "$PT/parts_unit$EXE" lean "$ROOT/formal" "$PT/$n" 200 > "$PT/$n.out" 2>&1
        if grep -Eq '^verdict ([2-9]|[1-9][0-9]+) parts, M.safe proved, M.leak proved; Cert.elab ([2-9]|[1-9][0-9]+) parts, proved$' "$PT/$n.out"; then npt=$((npt + 1))
        else bad5="$bad5 $n: $(tail -1 "$PT/$n.out")"; fi
    done
    if [ -z "$bad5" ]; then ok "in parts, $npt bundles prove what they prove whole (one thread, assumed functions, threads, both, globals)"
    else bad "in parts, a bundle proves what it proves whole:$bad5"; fi
    bad5=""; npt=0
    for n in struct_fields_read thread_spawned_with_a_number_capture; do
        nf="$(grep -c '^def fn' "$TMP/progs/$n/$n.cert/Program.lean")"
        k=0
        while [ "$k" -lt "$nf" ]; do
            rm -rf "$PT/x"; cp -r "$TMP/progs/$n/$n.cert" "$PT/x"
            # (one variable slot more than the words give function k: the
            # checker takes it, the elaboration must not)
            python3 - "$PT/x/Program.lean" "$k" <<'EOFP' || bad5="$bad5 $n fn$k: no nvars"
import re, sys
p, k = sys.argv[1], int(sys.argv[2])
t = open(p).read()
i = t.index("def fn%d : Fn :=" % k)
j = t.find("\ndef ", i + 1)
s, c = re.subn(r"nvars := (\d+)", lambda m: "nvars := %d" % (int(m[1]) + 1), t[i:j], count=1)
open(p, "w").write(t[:i] + s + t[j:])
sys.exit(0 if c == 1 else 1)
EOFP
            "$PT/parts_unit$EXE" lean "$ROOT/formal" "$PT/x" 200 > "$PT/x.out" 2>&1
            if grep -Eq '; Cert.elab ([2-9]|[1-9][0-9]+) parts, open$' "$PT/x.out"; then npt=$((npt + 1))
            else bad5="$bad5 $n fn$k: $(tail -1 "$PT/x.out")"; fi
            k=$((k + 1))
        done
    done
    if [ -z "$bad5" ] && [ "$npt" -gt 5 ]; then ok "in parts, a term one function of which is not the words' is not proved, whichever function ($npt terms)"
    else bad "in parts, a term one function of which is not the words' is not proved:$bad5"; fi
    # A refusal is proved of the functions of the part that failed, and of no
    # more (AGORA-2106): of the whole program it took 9 GB for a large one. One
    # thread, functions assumed, threads, a global set at start.
    bad5=""; npt=0
    for n in raw_string_read_after_its_sink_refused clo_pushes_under_a_view_of_its_capture_refused \
             thread_body_reads_a_vec_after_its_move_refused text_read_after_it_went_into_a_global_channel_refused; do
        rm -rf "$PT/x"; cp -r "$TMP/progs/$n/$n.cert" "$PT/x"
        "$PT/parts_unit$EXE" lean "$ROOT/formal" "$PT/x" 200 > "$PT/x.out" 2>&1
        # (Lean's compiled code finds which: the kernel is asked about the first)
        f="$(sed -n 's/^finds \([0-9]*\).*/\1/p' "$PT/x.out")"
        if [ -n "$f" ] && grep -qx "refused, proved of functions $f to $f" "$PT/x.out" \
            && grep -q 'M.safe open' "$PT/x.out"; then npt=$((npt + 1))
        else bad5="$bad5 $n: $(tail -1 "$PT/x.out")"; fi
    done
    [ -z "$bad5" ] && ok "in parts, $npt refusals are proved of the function that is refused" || bad "in parts, a refusal is proved of the function that is refused:$bad5"
    # Each function accepted, and the entry not: it calls one that takes something.
    n=struct_fields_read; rm -rf "$PT/x"; cp -r "$TMP/progs/$n/$n.cert" "$PT/x"
    python3 - "$PT/x/Program.lean" <<'EOFP' || bad "no function of $n takes a parameter"
import re, sys
p = sys.argv[1]
t = open(p).read()
f = re.search(r"def fn(\d+) : Fn :=\n  \{ params := \[\(", t)
s, c = re.subn(r"(def entry : Stmt := \.letcall 0 )\d+", lambda m: m[1] + f[1], t)
open(p, "w").write(s)
sys.exit(0 if c == 1 else 1)
EOFP
    "$PT/parts_unit$EXE" lean "$ROOT/formal" "$PT/x" 200 > "$PT/x.out" 2>&1
    if grep -q '^verdict [2-9] parts, M.safe open' "$PT/x.out" && grep -qx 'refused, proved of the whole program' "$PT/x.out" && grep -qx 'finds none' "$PT/x.out"; then
        ok "in parts, an entry that the checker refuses is refused after its functions"
    else bad "in parts, an entry that the checker refuses is refused after its functions: $(tail -2 "$PT/x.out")"; fi
    # …and a program that is accepted is not proved to be refused.
    n=struct_fields_read; rm -rf "$PT/x"; cp -r "$TMP/progs/$n/$n.cert" "$PT/x"
    # (a lean that says so of the second part; `lied` is there when it did)
    if [ "$WIN" = 1 ]; then
        LI="$PT/liar.cmd"; cat > "$LI" <<'EOF2'
@echo off
for %%a in (%*) do (
  if /I "%%~nxa"=="All.lean" (
    for /f "delims=:" %%n in ('findstr /N /B /C:"theorem fns2 " "%%~fa"') do (
      echo {"fileName":"All.lean","severity":"error","data":"x","pos":{"line":%%n,"column":0}}
      echo lied> "%~dp0lied"
      exit /b 1
    )
  )
)
lean %*
EOF2
    else
        LI="$PT/liar"; cat > "$LI" <<'EOF2'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in */All.lean)
    n=$(grep -n '^theorem fns2 ' "$a" | cut -d: -f1)
    echo "{\"fileName\":\"All.lean\",\"severity\":\"error\",\"data\":\"x\",\"pos\":{\"line\":$n,\"column\":0}}"
    echo lied > "${0%/*}/lied"
    exit 1;;
esac; done
exec lean "$@"
EOF2
        chmod +x "$LI"
    fi
    rm -f "$PT/lied"; "$PT/parts_unit$EXE" "$LI" "$ROOT/formal" "$PT/x" 200 > "$PT/x.out" 2>&1
    if [ -e "$PT/lied" ] && grep -qx 'not proved to be refused' "$PT/x.out"; then ok "an error that is no refusal is none"
    else bad "an error that is no refusal is none: $(tail -2 "$PT/x.out")"; fi
else bad "parts_unit.nu does not build"; tail -3 "$PT/build"; fi
fi

if part C; then   # (to the next `if part`)
echo "== 5z. a lent parameter changed in place (AGORA-1316)"
MK="$TMP/marks"; mkdir -p "$MK"
# A payload handed to a function that pushes into it: its parameter is
# marked, so is the one it hands its own on to, and Cert.elab is about the
# marked term. `fill`'s own, which only owners are handed to, stays inout.
"$C" certify tools/ncore/elab/payload_changed_by_a_function_it_is_handed_to.nu "${CA[@]}" --out "$MK/p.cert" > "$MK/cert.out" 2>&1; crc=$?
"$C" verify "$MK/p.cert" --formal "$ROOT/formal" --rebuild --nurlc "$NURLC" --stdlib "$ROOT" > "$MK/ver.out" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe proved" "$MK/cert.out" && grep -q "M.leak proved" "$MK/cert.out" \
    && [ "$(grep -c 'thru := \[0\], thruPart := \[0\]' "$MK/p.cert/Program.lean")" = 2 ] \
    && grep -q '(.inout .drop), (.sum .int (.vec .int))' "$MK/p.cert/Program.lean" \
    && grep -q "C.Elab.elabIRMarked ir \[\] false (C.Elab.marksOf P)" "$MK/p.cert/Elab.lean"; then
    ok "a part handed to a function that changes it: accepted, its parameter marked, Cert.elab proved"
else bad "a part handed to a function that changes it (certify $crc, verify $vrc)"; tail -5 "$MK/cert.out" "$MK/ver.out" | sed 's/^/        /'; fi
# (AGORA-1639) The same program with a module global set at start: Cert.elab
# is about elabIRG, which marks the parameters too, and the ledger says so.
{ echo '$ `stdlib/std/channel.nu`'; cat tools/ncore/elab/payload_changed_by_a_function_it_is_handed_to.nu
    printf '\n@ boot → ( Channel i ) { ^ ( chan_new [i] ) }\n\n: ( Channel i ) g_ch ( boot )\n'; } > "$MK/pg.nu"
"$C" certify "$MK/pg.nu" "${CA[@]}" --out "$MK/pg.cert" > "$MK/pg.out" 2>&1; crc=$?
"$C" verify "$MK/pg.cert" --formal "$ROOT/formal" > "$MK/pg.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "M.safe proved" "$MK/pg.out" && grep -q "term: Cert.elab" "$MK/pg.out" \
    && [ "$(grep -c 'thru := \[0\], thruPart := \[0\]' "$MK/pg.cert/Program.lean")" = 2 ] \
    && grep -q "C.Elab.elabIRG builds P (with stubs at assumed, if any, and the parameters it changes through a borrow marked" "$MK/pg.cert/manifest.json" \
    && ! grep -q "C.Elab.elabIRMarked builds" "$MK/pg.cert/manifest.json"; then
    ok "marked parameters beside a module global set at start: elabIRG, in Cert.elab and in the ledger (AGORA-1639)"
else bad "marked parameters beside a module global (AGORA-1639, certify $crc, verify $vrc)"; tail -4 "$MK/pg.out" "$MK/pg.vout"; fi
# (AGORA-1528) The part handed on twice, and an owner handed to the same
# function, lent for the call in a binding of its own.
"$C" certify tools/ncore/elab/part_handed_on_twice_and_an_owner.nu "${CA[@]}" --out "$MK/two.cert" > "$MK/two.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "M.safe proved" "$MK/two.out" && grep -q "M.leak proved" "$MK/two.out" && grep -q "term: Cert.elab" "$MK/two.out" \
    && [ "$(grep -oE '\(\.letv [0-9]+ \(\.borrow [0-9]+\) \(\.letcall' "$MK/two.cert/Program.lean" | wc -l)" = 3 ]; then
    ok "a part handed on twice, and an owner lent to the same function: accepted, Cert.elab proved"
else bad "a part handed on twice, and an owner lent to the same function (certify $crc)"; tail -5 "$MK/two.out" | sed 's/^/        /'; fi
# (AGORA-1351) A function the translation leaves out that pushes into a
# payload a match lends: its stub changes elements through a borrow, as its
# body does (C.Completes asks the two the same).
"$C" certify tools/fuzz/holes/option_field_payload_view_kept_past_a_growing_callee.nu --core-only "${CA[@]}" --out "$MK/stub.cert" > "$MK/stub.out" 2>&1; crc=$?
if [ "$crc" = 0 ] && grep -q "term: Cert.elab" "$MK/stub.out" && grep -q '^def assumed : List Nat := \[1, 2\]' "$MK/stub.cert/Program.lean" \
    && grep -A2 '^def fn1 ' "$MK/stub.cert/Program.lean" | grep -q '(.edit true 0 (.trunc (.lit 0)))'; then
    ok "a left-out function that pushes into a payload: its stub says so, Cert.elab proved (AGORA-1351)"
else bad "a left-out function that pushes into a payload (AGORA-1351, certify $crc)"; tail -5 "$MK/stub.out" | sed 's/^/        /'; fi
# (AGORA-1644) …and one that changes a field, of a struct of its own (no change
# through a borrow, as its body has none) or of one lent to it (one).
cat > "$MK/sf.nu" <<'EOF'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// Functions the translation leaves out (each gives raw text from another
// binding), which change a field of a struct: of their own, or one lent them.
: Log { ( Vec i ) at String text }

@ own_push s q i n → i {
    : Log l @ Log { ( vec_new [i] ) ( string_new ) }
    ( vec_push [i] . l at n )
    : ~ s r `a`
    = r q
    ^ + ( vec_len [i] . l at ) ( nurl_str_len r )
}

@ own_text s q → i {
    : Log l @ Log { ( vec_new [i] ) ( string_new ) }
    ( string_push_int . l text 7 )
    : ~ s r `a`
    = r q
    ^ + ( string_len . l text ) ( nurl_str_len r )
}

@ lent_push s q Log l i n → i {
    ( vec_push [i] . l at n )
    : ~ s r `a`
    = r q
    ^ + ( vec_len [i] . l at ) ( nurl_str_len r )
}

@ main → i {
    : Log l @ Log { ( vec_new [i] ) ( string_new ) }
    : i a ( own_push `xy` 4 )
    : i b ( own_text `xy` )
    : i c ( lent_push `xy` l 5 )
    ^ - + + a b c 9
}
EOF
"$C" certify "$MK/sf.nu" "${CA[@]}" --out "$MK/sf.cert" > "$MK/sf.out" 2>&1; crc=$?
"$C" verify "$MK/sf.cert" --formal "$ROOT/formal" > "$MK/sf.vout" 2>&1; vrc=$?
if [ "$crc" = 0 ] && [ "$vrc" = 0 ] && grep -q "term: Cert.elab" "$MK/sf.out" && grep -q '^def assumed : List Nat := \[0, 1, 2\]' "$MK/sf.cert/Program.lean" \
    && [ "$(grep -c '(.edit true 0 (.trunc (.lit 0)))' "$MK/sf.cert/Program.lean")" = 1 ] \
    && grep -A2 '^def fn2 ' "$MK/sf.cert/Program.lean" | grep -q '(.edit true 0 (.trunc (.lit 0)))'; then
    ok "left-out functions that change a field: the stub says so of a lent struct's alone, Cert.elab proved, verifies (AGORA-1644)"
else bad "left-out functions that change a field (AGORA-1644, certify $crc, verify $vrc)"; tail -5 "$MK/sf.out" | sed 's/^/        /'; grep FAIL "$MK/sf.vout" | sed 's/^/        /'; fi
# …and the value layer, which has no change through a borrow, refuses one by
# name, as it does whatever else it has no term for.
"$NURLC" --emit-core=values tools/ncore/certify/payload_pushed_into_where_it_is_matched.nu > "$MK/pv.core" 2> /dev/null; erc=$?
"$C" vterm "$MK/pv.core" > "$MK/pv.out" 2>&1; vrc=$?
if [ "$erc" = 0 ] && [ "$vrc" = 2 ] && grep -q "a push through a borrow (values)" "$MK/pv.out"; then
    ok "a push through a borrow is no term of the value layer: vterm says so (AGORA-1351)"
else bad "a push through a borrow in values mode (emit $erc, vterm $vrc)"; head -3 "$MK/pv.out" | cut -c1-200 | sed 's/^/        /'; fi
# (each form it lacks: a share made, a closure, a free)
vx=""
for x in "chan_int_sent_and_received lockNew" "arc_payload_read arcNew" "clo_called_in_a_loop pack" "joins_each_freeing_a_different_vec free"; do
    "$NURLC" --emit-core=values "tools/ncore/certify/${x% *}.nu" > "$MK/px.core" 2> /dev/null
    "$C" vterm "$MK/px.core" > "$MK/px.out" 2>&1; vrc=$?
    [ "$vrc" = 2 ] && grep -q "a construct the value layer does not run: .${x#* }" "$MK/px.out" || vx="$vx ${x% *}:$vrc"
done
if [ -z "$vx" ]; then ok "a share, a closure and a free are no terms of the value layer: vterm names each"
else bad "forms the value layer lacks, in vterm:$vx"; fi
# (…and the list of them is A2's constructors less F's, read off the Lean)
if python3 - "$ROOT" <<'EOF2'
import glob, re, sys
root = sys.argv[1]
def read(p): return open(p, encoding="utf-8").read()
def ctors(text, name):
    m = re.search(r"^inductive " + name + r"\b.*?where\n(.*?)(?=^\S)", text, re.S | re.M)
    return set(re.findall(r"^\s+\|\s*(\w+)", m[1], re.M))
a2 = read(root + "/formal/A2/Syntax.lean")
f = "\n".join(read(p) for p in sorted(glob.glob(root + "/formal/F/*.lean")))
want = (ctors(a2, "Rhs") | ctors(a2, "Stmt")) - (ctors(f, "VRhs") | ctors(f, "VStmt"))
have = set(re.search(r"slice_of_str `(borrow [^`]*)`", read(root + "/packages/nurl-cert/src/fmodel.nu"))[1].split())
if len(want) < 30 or want != have: sys.exit("lacks %s, has beside them %s" % (sorted(want - have), sorted(have - want)))
EOF2
then ok "the forms the value layer lacks: the list is A2's constructors less F's"
else bad "the list of the forms the value layer lacks (__fm_unrun)"; fi
# (AGORA-1644: nor a struct of buffers copied into a literal, whose copy is
# declared before it has a value)
printf '%s\n' '$ `stdlib/core/string.nu`' ': Name { String text i id }' ': Pair { Name a i n }' \
    '@ keep Name x → i { : Pair p @ Pair { x 1 } ^ . p n }' '@ main → i { ^ 0 }' > "$MK/cv.nu"
"$NURLC" --emit-core=values "$MK/cv.nu" > "$MK/cv.core" 2> /dev/null; erc=$?
"$C" vterm "$MK/cv.core" > "$MK/cv.out" 2>&1; vrc=$?
if [ "$erc" = 0 ] && [ "$vrc" = 2 ] && grep -q "copied into a literal (values)" "$MK/cv.out"; then
    ok "a struct of buffers copied into a literal is no term of the value layer: vterm says so (AGORA-1644)"
else bad "a struct of buffers copied into a literal in values mode (emit $erc, vterm $vrc)"; head -3 "$MK/cv.out" | cut -c1-200 | sed 's/^/        /'; fi
# (a struct of numbers pushed, or put into a literal: the values term erases to
# the plain one, and the checker accepts it; a borrow is refused by name)
cat > "$MK/vn.nu" <<'EOF'
$ `stdlib/core/vec.nu`
: P { i x i y }
: W { P a i n }
@ put inout ( Vec P ) v P p → v { ( vec_push [P] v p ) }
@ f P p → i { : W w @ W { p 3 } ^ . w n }
@ main → i { : ~ ( Vec P ) v ( vec_new [P] ) ( put v @ P { 1 2 } ) ^ - + ( vec_len [P] v ) ( f @ P { 1 2 } ) 4 }
EOF
"$NURLC" --emit-core=values "$MK/vn.nu" > "$MK/vn.core" 2> /dev/null; erc=$?
"$C" vterm "$MK/vn.core" > "$MK/vn.lean" 2>&1; vrc=$?
(cd formal && lake env lean "$MK/vn.lean") > "$MK/vn.out" 2>&1; lrc=$?
"$NURLC" --emit-core=values tools/ncore/certify/reader_of_its_own_read_after_its_source_moved_refused.nu > "$MK/vb.core" 2> /dev/null
"$C" vterm "$MK/vb.core" > "$MK/vb.out" 2>&1; brc=$?
if [ "$erc" = 0 ] && [ "$vrc" = 0 ] && [ "$lrc" = 0 ] && grep -qx "true" "$MK/vn.out" && [ "$brc" = 2 ] && grep -q "no form for (values)" "$MK/vb.out"; then
    ok "a struct of numbers handed on in the value layer: its term erases to the plain one, accepted (AGORA-1644)"
else bad "a struct of numbers handed on in values mode (emit $erc, vterm $vrc, Lean $lrc, a borrow $brc)"; grep -v warning "$MK/vn.out" | head -3 | cut -c1-200 | sed 's/^/        /'; fi
# (nor has it a loop over a Vec, whose elements it would read by a view)
"$NURLC" --emit-core=values tools/ncore/certify/foreach_summing_a_vec.nu > "$MK/fv.core" 2> /dev/null; erc=$?
"$C" vterm "$MK/fv.core" > "$MK/fv.out" 2>&1; vrc=$?
if [ "$erc" = 0 ] && [ "$vrc" = 2 ] && grep -q "foreach (values)" "$MK/fv.out"; then
    ok "a loop over a Vec is no term of the value layer: vterm says so (AGORA-1573)"
else bad "a loop over a Vec in values mode (emit $erc, vterm $vrc)"; head -3 "$MK/fv.out" | cut -c1-200 | sed 's/^/        /'; fi
# A mark of the term's own the words do not bear out (on a parameter only
# read), the manifest's hash made to agree: it is no term of elabIRMarked,
# so Lean refuses Cert.elab.
cp -r "$MK/p.cert" "$MK/bad.cert" \
    && sed -i 's/thru := \[0\], thruPart := \[0\]/thru := [1], thruPart := [1]/' "$MK/bad.cert/Program.lean" \
    && python3 - "$MK/bad.cert" <<'EOF9'
import hashlib, json, sys
d = sys.argv[1]; m = json.load(open(d + "/manifest.json"))
m["hashes"]["program_lean"] = hashlib.sha256(open(d + "/Program.lean", "rb").read()).hexdigest()
open(d + "/manifest.json", "w").write(json.dumps(m, indent=2, ensure_ascii=False) + "\n")
EOF9
"$C" verify "$MK/bad.cert" --formal "$ROOT/formal" > "$MK/bad.out" 2>&1; brc=$?
if [ "$brc" != 0 ] && grep -q "FAIL  Lean proves Cert.elab.*error: Tactic .decide. " "$MK/bad.out" && ! grep -q "FAIL.*hash" "$MK/bad.out"; then
    ok "another parameter marked in Program.lean: Lean refuses Cert.elab"
else bad "another parameter marked in Program.lean (verify $brc)"; grep FAIL "$MK/bad.out" | head -4 | sed 's/^/        /'; fi
# An assumed function whose inout parameters are left holding something:
# verify reads its signature as certify wrote it.
"$C" certify tools/fuzz/holes/inout_struct_of_views_field_kept_in_a_second_holder.nu "${CA[@]}" --out "$MK/oh.cert" > "$MK/oh.out" 2>&1
if grep -q 'outHolds := \[(' "$MK/oh.cert/Program.lean" \
    && "$C" verify "$MK/oh.cert" --formal "$ROOT/formal" > "$MK/ohv.out" 2>&1; then
    ok "an assumed function's outHolds: the refused program's bundle verifies"
else bad "an assumed function's outHolds: the refused program's bundle verifies"; grep FAIL "$MK/ohv.out" | sed 's/^/        /'; fi

# A machine with no Lean: certify fails, says what is missing and what to
# install, and writes no certificate.
printf '@ main → i { ^ 0 }\n' > "$MK/nolean.nu"
env -u LEAN LAKE=no-such-lake "$C" certify "$MK/nolean.nu" "${CA[@]}" --lean no-such-lean --out "$MK/nolean.cert" > "$MK/nolean.out" 2>&1; nrc=$?
if [ "$nrc" = 1 ] && grep -q 'needs Lean 4 .*elan' "$MK/nolean.out" && [ ! -f "$MK/nolean.cert/Claims.lean" ]; then
    ok "no Lean on the machine: certify says what to install"
else bad "no Lean on the machine: certify says what to install (rc $nrc)"; head -4 "$MK/nolean.out" | sed 's/^/        /'; fi
fi

if part A; then   # (to the next `if part`)
echo "== 6. the architecture map and graph.json (AGORA-1012, level 2)"
G="$TMP/graph"; mkdir -p "$G"
TB="$TMP/progs/thread_sends_on_a_channel_main_receives/thread_sends_on_a_channel_main_receives.cert"
# graph.json: two runs give the same bytes, it is valid JSON of the
# schema's name, and every function the manifest's coverage lists is in it
if "$C" report "$B" --graph "$G/a.json" > /dev/null 2>&1 && "$C" report "$B" --graph "$G/b.json" > /dev/null 2>&1 && cmp -s "$G/a.json" "$G/b.json" \
    && python3 - "$B/manifest.json" "$G/a.json" <<'EOF4'
import json, sys
m = json.load(open(sys.argv[1]))
g = json.load(open(sys.argv[2]))
if g.get("schema") != "nurl-cert-graph/1":
    print("        schema is", g.get("schema")); sys.exit(1)
names = {f["name"] for f in g.get("functions", [])}
missing = [f["name"] for f in m["coverage"]["functions"] if f["name"] not in names]
if missing:
    print("        coverage functions missing from graph.json:", missing)
sys.exit(1 if missing else 0)
EOF4
then ok "graph.json: deterministic, nurl-cert-graph/1, every coverage function in it"
else bad "graph.json: deterministic, nurl-cert-graph/1, every coverage function in it"; fi
# the report carries the map as a Mermaid fence, both languages
if "$C" report "$B" > "$G/map.md" 2> /dev/null && grep -q '^## Architecture map$' "$G/map.md" \
    && grep -q '^## Arkkitehtuurikartta$' "$G/map.md" && grep -q '```mermaid' "$G/map.md" && grep -q 'flowchart' "$G/map.md"; then
    ok "the report carries the Mermaid architecture map, both languages"
else bad "the report carries the Mermaid architecture map, both languages"; fi
# a threaded bundle: graph.json records its spawns
if "$C" report "$TB" --graph "$G/t.json" > /dev/null 2>&1 && python3 - "$G/t.json" <<'EOF5'
import json, sys
g = json.load(open(sys.argv[1]))
sp = g.get("spawns") or []
if not sp:
    print("        no spawns in the graph.json of a threaded bundle")
sys.exit(1 if not sp else 0)
EOF5
then ok "a threaded bundle's graph.json records its spawns"
else bad "a threaded bundle's graph.json records its spawns"; fi
fi

echo
echo "nurl-cert: $pass passed, $fail failed"
[ "$fail" = 0 ]
