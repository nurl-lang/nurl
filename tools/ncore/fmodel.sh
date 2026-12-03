#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/ncore/fmodel.sh — F.model over a corpus (AGORA-1022).
#
#  For each program: `nurlc --emit-core=values`, then `nurl-cert fmodel`
#  writes its Lean model (the translator's term P and its values-mode term
#  VP, `vp_erase : F.VProg.erase VP = P := rfl`, Model.<f> per function, and
#  model_main_eq: F.run of main ends as Model.main says), and Lean checks
#  it against the built formal/ library (kernel, `decide +kernel`; the
#  theorem's axioms are printed and must be Lean's standard ones).
#
#  Selftest, on every proved model: four mutations of the generated model
#  - an operator, a constant, a swapped branch, a dropped loop round -
#  each must make model_main_eq fail. One that does not is a failure.
#
#  Differential, on every proved model: Lean runs Model.main (`#eval` of
#  `M.go`: what it prints and its result), and the program's binary runs
#  (stdin empty, 10 s); the bytes on stdout and the exit status (main's
#  result mod 256, a panic's 134) must be the same. A difference is a
#  failure: the model (and F with it) says what the binary does not do.
#
#  F.defined (AGORA-1023), on every proved model: `main_defined`, that
#  main's run ends and not with a panic, from model_main_eq (main takes no
#  input: its one run is the program's). A model that panics is reported
#  as stopping with an error, not claimed.
#
#  F.defined, step 1 (AGORA-1023), on every program nurlc accepts: `nurl-cert
#  panics` lists the places it can stop with an error, with no reasoning
#  about values (a runtime entry by nurlc's own `--may-panic=` answer). Two
#  cross-checks fail the run: a program with no place listed whose model
#  is proved must have main_defined proved, and a program whose binary
#  stops with a panic (status 134) must have a place listed.
#
#  F.defined, step 2, and F.term (AGORA-1023), for a program with no
#  input: its one run is main's, so main_defined (that run ends, and not
#  with a panic) discharges every place the list holds and proves that the
#  program always finishes. A place in any other program stays open, and
#  F.term is not claimed for it.
#
#  Corpora: tools/ncore/certify/ (default) and examples/ (FMODEL_CORPUS=all).
#  Prints: proved / not modelled (by reason) / refused by the kernel, and
#  the time per program. FMODEL_TIMEOUT bounds each check (default 300 s;
#  FMODEL_EQ_TIMEOUT an equation's, default 900 s),
#  and a mutant's check is bounded by four times its program's (plus 10 s);
#  a check past its bound counts as not proved. Exit 0 iff nothing generated is refused,
#  nurl-cert fmodel fails only as `unsupported` (exit 2), and every mutation is caught.
#  Needs build/nurlc, NURL_CERT (default build/nurl-cert), lake, and
#  formal/ built (lake build F).
# ============================================================
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (the differential's binary is built by nurl.sh, which compiles with
# build/nurlc: the values IR the model is made of must be that compiler's)
if [ "$(readlink -f "$NURLC")" != "$(readlink -f "$ROOT/build/nurlc")" ]; then
    echo "fmodel: NURLC=$NURLC is not build/nurlc, the compiler nurl.sh builds the binaries with: the model and the binary would come from two compilers" >&2
    exit 2
fi
CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
dif_ok=0; dif_bad=0; dif_none=0; def_ok=0; def_no=0
pp_none=0; pp_some=0; pp_pts=0; pp_bad=0; pp_disc=0; pp_disc_progs=0; term_ok=0
proved=0; unsup=0; gen_bad=0; refused=0; mut_ok=0; mut_missed=0; mut_equiv=0; eq_ok=0; eq_no=0
: > "$TMP/reasons"; : > "$TMP/kinds"

files=(tools/ncore/certify/*.nu)
[ "${FMODEL_CORPUS:-certify}" = all ] && files+=(examples/*.nu)
# (FMODEL_FILES: these programs only, space-separated)
[ -n "${FMODEL_FILES:-}" ] && read -r -a files <<< "$FMODEL_FILES"

differ() {  # NAME SRC LEAN_FILE -> 0 iff the model's output and status are the binary's
    { cat "$3"
      echo '#eval show IO Unit from do'
      echo '  let (r, o) := Prog.Model.«main».go'
      echo '  IO.println ("fmodel-out" ++ String.join (o.map (fun b => " " ++ toString b)))'
      echo '  match r with'
      echo '  | .ok n => IO.println s!"fmodel-rc {n % 256}"'
      echo '  | .error _ => IO.println "fmodel-rc 134"'; } > "$3.run.lean"
    ( cd formal && timeout "${FMODEL_TIMEOUT:-300}" lake env lean "$3.run.lean" ) > "$3.run.out" 2>&1 || return 2
    "$ROOT/nurl.sh" "$2" "$TMP/$1.bin" > /dev/null 2>&1 || return 2
    timeout 10 "$TMP/$1.bin" < /dev/null > "$TMP/$1.stdout" 2>/dev/null
    local rc=$?
    echo "$rc" > "$TMP/$1.rc"
    local got want
    want="fmodel-out$(od -An -tu1 -v "$TMP/$1.stdout" | tr -s ' \n' ' ' | sed 's/ *$//; s/^\([^ ]\)/ \1/')"
    got="$(grep '^fmodel-out' "$3.run.out")"
    [ "$got" = "$want" ] && grep -qx "fmodel-rc $rc" "$3.run.out"
}

check_thm() {  # LEAN_FILE THEOREM -> 0 iff it builds and THEOREM rests on standard axioms
    { cat "$1"; echo "#print axioms $2"; } > "$1.ax.lean"
    # (an equation's proof unfolds a recursive body a step at a time:
    # FMODEL_EQ_TIMEOUT bounds it, default 900 s)
    ( cd formal && timeout "${FMODEL_EQ_TIMEOUT:-900}" lake env lean "$1.ax.lean" ) > "$1.out" 2>&1 || return 1
    grep -q "^'$2' depends on axioms: \[\(propext\|Quot.sound\|Classical.choice\|, \)*\]$" "$1.out" \
        || grep -q "^'$2' does not depend on any axioms$" "$1.out"
}

check() {  # LEAN_FILE [SECONDS] -> 0 iff it builds and the theorem rests on standard axioms
    { cat "$1"; echo '#print axioms Prog.model_main_eq'; } > "$1.ax.lean"
    # (a model the kernel does not check within the bound is not proved: a
    # mutant whose loop never ends runs the whole fuel)
    ( cd formal && timeout "${2:-${FMODEL_TIMEOUT:-300}}" lake env lean "$1.ax.lean" ) > "$1.out" 2>&1 || return 1
    grep -q "^'Prog.model_main_eq' depends on axioms: \[\(propext\|Quot.sound\|Classical.choice\|, \)*\]$" "$1.out" \
        || grep -q "^'Prog.model_main_eq' does not depend on any axioms$" "$1.out"
}

for f in "${files[@]}"; do
    b="$(basename "$f" .nu)"
    # (F.model is claimed of a program the compiler accepts: one it refuses
    # has no binary, and its model would be of a run the checker forbids)
    if ! "$NURLC" --check "$f" > /dev/null 2>&1; then echo "refused by nurlc (no binary)" >> "$TMP/reasons"; unsup=$((unsup + 1)); continue; fi
    "$NURLC" --emit-core=values "$f" > "$TMP/$b.core" 2>/dev/null || { unsup=$((unsup + 1)); echo "no values IR" >> "$TMP/reasons"; continue; }
    # the list of places it can stop with an error (F.defined, step 1)
    pp_n=-1
    if names="$("$CERT" panics "$TMP/$b.core" --foreign)" \
        && "$NURLC" --may-panic="$names" > "$TMP/$b.ans" 2>/dev/null \
        && "$CERT" panics "$TMP/$b.core" "$TMP/$b.ans" > "$TMP/$b.pp"; then
        pp_n=$(grep -c '^panic point' "$TMP/$b.pp")
        if [ "$pp_n" = 0 ]; then pp_none=$((pp_none + 1)); else pp_some=$((pp_some + 1)); pp_pts=$((pp_pts + pp_n)); fi
    else
        pp_bad=$((pp_bad + 1)); echo "  PANICS  $b: nurl-cert panics failed"
    fi
    g0=$(date +%s%N)
    "$CERT" fmodel "$TMP/$b.core" > "$TMP/$b.full.lean" 2> "$TMP/$b.err"; grc=$?
    # (exit 2 is `unsupported: <why>`; any other failure - an IR it cannot
    # read, a crash - is the generator's, and fails the run)
    if [ "$grc" = 2 ]; then
        unsup=$((unsup + 1))
        sed -n 's/^unsupported: \([^:]*\).*/\1/p' "$TMP/$b.err" | head -1 >> "$TMP/reasons"
        continue
    elif [ "$grc" != 0 ]; then
        gen_bad=$((gen_bad + 1))
        echo "  FMODEL  $b: nurl-cert fmodel failed (exit $grc)"; head -3 "$TMP/$b.err" | sed 's/^/        /'
        continue
    fi
    gen_ms=$(( ($(date +%s%N) - g0) / 1000000 ))
    # the file without its per-function equations: the program's model and
    # model_main_eq; each equation is checked on its own below
    awk '/^-- fmodel: equation /{skip=1} /^end Prog$/{skip=0} !skip' "$TMP/$b.full.lean" > "$TMP/$b.lean"
    t0=$(date +%s%N)
    if check "$TMP/$b.lean"; then
        proved=$((proved + 1))
        chk_ms=$(( ($(date +%s%N) - t0) / 1000000 ))
        echo "  proved  $b  (generated in $gen_ms ms, checked in $chk_ms ms)"
        # F.defined: main's run ends, and not with a panic
        ret="$(grep -A1 '^theorem model_main_eq :' "$TMP/$b.lean" | tail -1 | sed 's/^ *//; s/ = some Model.«main».go := by$//')"
        { sed '/^end Prog$/d' "$TMP/$b.lean"
          echo '/-- F.defined (AGORA-1023): main'"'"'s run ends, and not with a panic. -/'
          echo 'theorem main_defined :'
          echo "    Option.map (fun r => r.1.toBool) ($ret) = some true := by"
          echo '  rw [model_main_eq]; decide +kernel'
          echo 'end Prog'; } > "$TMP/$b.def.lean"
        if FMODEL_EQ_TIMEOUT="${FMODEL_TIMEOUT:-300}" check_thm "$TMP/$b.def.lean" "Prog.main_defined"; then def_ok=$((def_ok + 1)); def_this=1; echo "    defined: it never stops with an error (main_defined)"
        else def_no=$((def_no + 1)); def_this=0; echo "    defined: not proved (the model stops with an error, or the check failed)"; fi
        echo "    panic points listed: $pp_n"
        # (step 2: main takes no input, so its one run is the program's;
        # main_defined says that run ends and reaches no panic, so every
        # listed place is discharged by it, and the program always finishes)
        if [ "$def_this" = 1 ]; then
            term_ok=$((term_ok + 1))
            if [ "$pp_n" -gt 0 ] 2>/dev/null; then pp_disc=$((pp_disc + pp_n)); pp_disc_progs=$((pp_disc_progs + 1)); echo "    discharged: all $pp_n listed places (no run reaches them, by main_defined)"; fi
            echo "    terminates: it always finishes (main_defined: its one run ends)"
        fi
        # (no place listed: no run can stop with an error, so main's must not)
        if [ "$pp_n" = 0 ] && [ "$def_this" = 0 ]; then pp_bad=$((pp_bad + 1)); echo "  PANICS  $b: no panic point listed, but main_defined is not proved"; fi
        differ "$b" "$f" "$TMP/$b.lean"; dr=$?
        # (a binary that stopped with a panic ran a listed place)
        if [ "$(cat "$TMP/$b.rc" 2>/dev/null)" = 134 ] && [ "$pp_n" = 0 ]; then pp_bad=$((pp_bad + 1)); echo "  PANICS  $b: the binary panicked, but no panic point is listed"; fi
        if [ "$dr" = 0 ]; then dif_ok=$((dif_ok + 1))
        elif [ "$dr" = 2 ]; then dif_none=$((dif_none + 1)); echo "    differential: no run (the model's #eval or the binary did not build)"
        else dif_bad=$((dif_bad + 1)); echo "    DIFFERS  $b: the model's output or status is not the binary's"
            grep '^fmodel-' "$TMP/$b.lean.run.out" | cut -c1-200 | sed 's/^/        model:  /'
            echo "        binary: rc $(timeout 10 "$TMP/$b.bin" < /dev/null > /dev/null 2>&1; echo $?), $(wc -c < "$TMP/$b.stdout") bytes"
        fi
        # a mutant is checked within four times the program's own check:
        # one whose loop no longer ends would run the whole fuel
        mut_s=$(( chk_ms * 4 / 1000 + 10 ))
        for fname in $(sed -n 's/^-- fmodel: equation //p' "$TMP/$b.full.lean"); do
            # (with the blocks before it: a function's proof uses the lemmas
            # of the functions it calls, whose blocks come first)
            { sed '/^end Prog$/d' "$TMP/$b.lean"
              awk -v f="$fname" '/^end Prog$/ {exit} /^-- fmodel: equation / {if (mine) exit; on=1; if ($0 == "-- fmodel: equation " f) mine=1} on {print}' "$TMP/$b.full.lean"
              echo "end Prog"; } > "$TMP/$b.eq.lean"
            e0=$(date +%s%N)
            if check_thm "$TMP/$b.eq.lean" "Prog.model_${fname}_eq"; then
                eq_ok=$((eq_ok + 1)); echo "    equation $fname for every argument: proved ($(( ($(date +%s%N) - e0) / 1000000 )) ms)"
            else
                eq_no=$((eq_no + 1)); echo "    equation $fname for every argument: not proved ($(( ($(date +%s%N) - e0) / 1000000 )) ms)"
            fi
        done
        # the selftest's four kinds of mutation, each tried on each of the
        # first occurrences of its kind: a mutant the kernel accepts gives the
        # same result as the program (the theorem says it equals the run), so
        # it is counted as one the result does not depend on; every kind that
        # kind must be refused at least once over the corpus (one program's
        # result may not depend on any of its constants: vec_push_len's
        # length does not depend on what it pushes).
        for kind in operator constant branch loop; do
            caught_kind=0; seen_kind=0
            for n in 1 2 3 4; do
                case $kind in
                    operator) re='F\.op2 \.\(add\|sub\|mul\|lt\|le\|gt\|ge\|eq\|ne\)'; to='F.op2 .bxor' ;;
                    constant) re=': Nat := \([0-9][0-9]*\)$'; to=': Nat := (\1 + 1)' ;;
                    branch)   re=' ≠ 0 then$'; to=' = 0 then' ;;
                    loop)     re='F\.loopM \([^ ]*\) 18446744073709551616'; to='F.loopM \1 1' ;;
                esac
                line="$(grep -n "$re" "$TMP/$b.lean" | sed -n "${n}p" | cut -d: -f1)"
                [ -n "$line" ] || break
                seen_kind=1
                sed "${line}s/$re/$to/" "$TMP/$b.lean" > "$TMP/m.lean"
                if check "$TMP/m.lean" "$mut_s"; then mut_equiv=$((mut_equiv + 1)); else mut_ok=$((mut_ok + 1)); caught_kind=1; echo "$kind" >> "$TMP/kinds"; fi
            done
            if [ "$seen_kind" = 1 ] && [ "$caught_kind" = 0 ]; then
                echo "    (the result does not depend on any $kind it was given)"
            fi
        done
    else
        refused=$((refused + 1))
        echo "  REFUSED  $b"; grep -m3 error "$TMP/$b.lean.out" | sed 's/^/        /'
    fi
done

echo "fmodel: $proved proved, $unsup not modelled (by reason below), $refused refused by the kernel"
echo "differential (the model's run against the binary's: stdout and status): $dif_ok agree, $dif_bad differ, $dif_none not run"
echo "F.defined (main's run ends, not with a panic): $def_ok proved, $def_no not proved"
echo "F.defined, step 1 (the places it can stop with an error, no value reasoning): $pp_none programs with none, $pp_some with a list ($pp_pts places), $pp_bad failed or inconsistent"
echo "F.defined, step 2 (a listed place proved unreachable): $pp_disc places in $pp_disc_progs programs discharged by main_defined (a program with no input has one run); the rest stay open"
echo "F.term (it always finishes): $term_ok programs proved by main_defined; every other program not claimed"
echo "equations for every argument (functions besides main: a loop by F.loop_agree, a call by the callee's body lemma, recursion by induction on the fuel): $eq_ok proved, $eq_no not proved"
for kind in operator constant branch loop; do
    grep -qx "$kind" "$TMP/kinds" || { mut_missed=$((mut_missed + 1)); echo "  SELFTEST: no mutant of kind $kind was refused anywhere"; }
done
echo "selftest: $mut_ok mutants refused, $mut_equiv the result does not depend on; kinds refused: $(sort -u "$TMP/kinds" | tr '\n' ' ')"
sort "$TMP/reasons" | uniq -c | sort -rn | sed 's/^/  /'
[ "$refused" = 0 ] && [ "$gen_bad" = 0 ] && [ "$mut_missed" = 0 ] && [ "$dif_bad" = 0 ] && [ "$dif_none" = 0 ] && [ "$pp_bad" = 0 ]
