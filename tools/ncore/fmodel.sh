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
#  the time per program. JOBS checks run at once (default nproc, lowered to
#  fit FMODEL_MEM, see below).
#  FMODEL_EQ=0 leaves the equations out: they are reported, not gated, and
#  the few that end at their time limit take longer than all the rest.
#  FMODEL_TIMEOUT bounds each check (default 300 s;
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
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
# A Lean run of the parallel passes is capped at FMODEL_MEM MB. One past
# it stops with Lean's "excessive memory consumption" and is run again
# after its pass, one at a time and with no cap: its verdict is the
# uncapped run's. (An equation is not: the cap bounds it as its time does.) (A recursive model's kernel check takes ~10 GB, and any
# check ~2 GB: four of the first are more than a CI runner has.) Default:
# two thirds of the available memory over JOBS, and JOBS lowered until
# each run has 3072 MB, which an equation takes; FMODEL_MEM=0: no cap.
if [ -z "${FMODEL_MEM:-}" ]; then
    FMODEL_MEM=0
    avail=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo 2>/dev/null)
    if [ -n "$avail" ] && [ "$JOBS" -gt 1 ] 2>/dev/null; then
        budget=$(( avail * 2 / 3 ))
        [ $(( budget / JOBS )) -lt 3072 ] && JOBS=$(( budget / 3072 ))
        [ "$JOBS" -ge 1 ] || JOBS=1
        [ "$JOBS" -gt 1 ] && FMODEL_MEM=$(( budget / JOBS ))
    fi
fi
FMODEL_EQ="${FMODEL_EQ:-1}"
LEAN_CAP=""; [ "$FMODEL_MEM" -gt 0 ] 2>/dev/null && LEAN_CAP="$FMODEL_MEM"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export ROOT NURLC CERT TMP LEAN_CAP
export FMODEL_TIMEOUT="${FMODEL_TIMEOUT:-300}" FMODEL_EQ_TIMEOUT="${FMODEL_EQ_TIMEOUT:-900}"
dif_ok=0; dif_bad=0; dif_none=0; def_ok=0; def_no=0
pp_none=0; pp_some=0; pp_pts=0; pp_bad=0; pp_disc=0; pp_disc_progs=0; term_ok=0
proved=0; unsup=0; gen_bad=0; refused=0; mut_ok=0; mut_missed=0; mut_equiv=0; mut_lost=0; eq_ok=0; eq_no=0
: > "$TMP/reasons"; : > "$TMP/kinds"

files=(tools/ncore/certify/*.nu)
[ "${FMODEL_CORPUS:-certify}" = all ] && files+=(examples/*.nu)
# (FMODEL_FILES: these programs only, space-separated)
[ -n "${FMODEL_FILES:-}" ] && read -r -a files <<< "$FMODEL_FILES"

# The work runs in three passes (AGORA-1131), each Lean check a process of its own:
#   A. per program, JOBS at a time: the values IR, the panic points, the
#      model, and its check (model_main_eq and main_defined in one file);
#   B. every check the proved models ask for - the differential, each
#      equation, each mutant - in one queue, JOBS at a time, the slowest
#      program's first;
#   C. the report, program by program in the corpus's order, from the
#      files A and B left.
# A program's own state lives in $TMP/<name>.*; a pass-A verdict in
# $TMP/<name>.vars (sourced by C), what it prints in $TMP/<name>.log.

leanrun() {  # SECONDS LEAN_FILE OUT -> Lean's status; 99 when the run passed LEAN_CAP MB
    ( cd "$ROOT/formal" && timeout "$1" lake env lean ${LEAN_CAP:+-M "$LEAN_CAP"} "$2" ) > "$3" 2>&1
    local rc=$?
    if [ -n "${LEAN_CAP:-}" ] && grep -q 'excessive memory consumption' "$3"; then return 99; fi
    return "$rc"
}

# LEAN_FILE without model_main_eq and its doc comment, on stdout: for a
# check that does not use it (#eval of Model.main, an equation), which
# would otherwise have the kernel check it again - a minute for a
# recursive model. Pass A checks it.
strip_main_eq() {
    awk '
        inDoc { buf = buf $0 "\n"; if ($0 ~ /-\//) { inDoc = 0; pending = 1 }; next }
        /^\/--/ { buf = $0 "\n"; if ($0 ~ /-\//) pending = 1; else inDoc = 1; next }
        pending { pending = 0; if ($0 !~ /^theorem model_main_eq :/) printf "%s", buf; buf = "" }
        /^theorem model_main_eq :/ { skip = 1; next }
        skip { if ($0 ~ /^$/ || $0 ~ /^end Prog$/ || $0 ~ /^-- fmodel:/) skip = 0; else next }
        { print }
        END { printf "%s", buf }' "$1"
}

differ() {  # NAME SRC LEAN_FILE -> 0 iff the model's output and status are the binary's
    { strip_main_eq "$3"
      echo '#eval show IO Unit from do'
      echo '  let (r, o) := Prog.Model.«main».go'
      echo '  IO.println ("fmodel-out" ++ String.join (o.map (fun b => " " ++ toString b)))'
      echo '  match r with'
      echo '  | .ok n => IO.println s!"fmodel-rc {n % 256}"'
      echo '  | .error _ => IO.println "fmodel-rc 134"'; } > "$3.run.lean"
    leanrun "$FMODEL_TIMEOUT" "$3.run.lean" "$3.run.out"
    case $? in 0) ;; 99) return 99 ;; *) return 2 ;; esac
    "$ROOT/nurl.sh" "$2" "$TMP/$1.bin" > /dev/null 2>&1 || return 2
    timeout 10 "$TMP/$1.bin" < /dev/null > "$TMP/$1.stdout" 2>/dev/null
    local rc=$?
    echo "$rc" > "$TMP/$1.rc"
    local got want
    want="fmodel-out$(od -An -tu1 -v "$TMP/$1.stdout" | tr -s ' \n' ' ' | sed 's/ *$//; s/^\([^ ]\)/ \1/')"
    got="$(grep '^fmodel-out' "$3.run.out")"
    [ "$got" = "$want" ] && grep -qx "fmodel-rc $rc" "$3.run.out"
}

axioms_ok() {  # OUT THEOREM -> 0 iff OUT says THEOREM rests on standard axioms
    grep -q "^'$2' depends on axioms: \[\(propext\|Quot.sound\|Classical.choice\|, \)*\]$" "$1" \
        || grep -q "^'$2' does not depend on any axioms$" "$1"
}

check_thm() {  # LEAN_FILE THEOREM -> 0 iff it builds and THEOREM rests on standard axioms
    { cat "$1"; echo "#print axioms $2"; } > "$1.ax.lean"
    # (an equation's proof unfolds a recursive body a step at a time:
    # FMODEL_EQ_TIMEOUT bounds it, default 900 s)
    leanrun "$FMODEL_EQ_TIMEOUT" "$1.ax.lean" "$1.out"
    case $? in 0) ;; 99) return 99 ;; *) return 1 ;; esac
    axioms_ok "$1.out" "$2"
}

check() {  # LEAN_FILE [SECONDS] -> 0 iff it builds and the theorem rests on standard axioms
    { cat "$1"; echo '#print axioms Prog.model_main_eq'; } > "$1.ax.lean"
    # (a model the kernel does not check within the bound is not proved: a
    # mutant whose loop never ends runs the whole fuel)
    leanrun "${2:-$FMODEL_TIMEOUT}" "$1.ax.lean" "$1.out"
    case $? in 0) ;; 99) return 99 ;; *) return 1 ;; esac
    axioms_ok "$1.out" Prog.model_main_eq
}

# The mutation of each kind the selftest makes (see pass B).
mut_re() {
    case $1 in
        operator) re='F\.op2 \.\(add\|sub\|mul\|lt\|le\|gt\|ge\|eq\|ne\)'; to='F.op2 .bxor' ;;
        constant) re=': Nat := \([0-9][0-9]*\)$'; to=': Nat := (\1 + 1)' ;;
        branch)   re=' ≠ 0 then$'; to=' = 0 then' ;;
        loop)     re='F\.loopM \([^ ]*\) 18446744073709551616'; to='F.loopM \1 1' ;;
    esac
}

# Pass A, one program: INDEX SRC. Writes $TMP/p<INDEX>.vars and .log.
prep() {
    local f="$2" b k; b="$(basename "$f" .nu)"; k="p$1"   # (k: the files' key, the index alone; b: the name shown)
    local V="$TMP/$k.vars" L="$TMP/$k.log"
    : > "$L"; printf '%s\n' "$f" > "$TMP/$k.src"
    {
    # (F.model is claimed of a program the compiler accepts: one it refuses
    # has no binary, and its model would be of a run the checker forbids)
    if ! "$NURLC" --check "$f" > /dev/null 2>&1; then echo "st=unsup; reason='refused by nurlc (no binary)'" > "$V"; return; fi
    "$NURLC" --emit-core=values "$f" > "$TMP/$k.core" 2>/dev/null || { echo "st=unsup; reason='no values IR'" > "$V"; return; }
    # the list of places it can stop with an error (F.defined, step 1)
    local pp_n=-1 pp_fail=0 names
    if names="$("$CERT" panics "$TMP/$k.core" --foreign)" \
        && "$NURLC" --may-panic="$names" > "$TMP/$k.ans" 2>/dev/null \
        && "$CERT" panics "$TMP/$k.core" "$TMP/$k.ans" > "$TMP/$k.pp"; then
        pp_n=$(grep -c '^panic point' "$TMP/$k.pp")
    else
        pp_fail=1; echo "  PANICS  $b: nurl-cert panics failed"
    fi
    local g0 grc gen_ms
    g0=$(date +%s%N)
    "$CERT" fmodel "$TMP/$k.core" > "$TMP/$k.full.lean" 2> "$TMP/$k.err"; grc=$?
    # (exit 2 is `unsupported: <why>`; any other failure - an IR it cannot
    # read, a crash - is the generator's, and fails the run)
    if [ "$grc" = 2 ]; then
        printf 'st=unsup; pp_n=%s; pp_fail=%s; reason=%q\n' "$pp_n" "$pp_fail" "$(sed -n 's/^unsupported: \([^:]*\).*/\1/p' "$TMP/$k.err" | head -1)" > "$V"
        return
    elif [ "$grc" != 0 ]; then
        echo "  FMODEL  $b: nurl-cert fmodel failed (exit $grc)"; head -3 "$TMP/$k.err" | sed 's/^/        /'
        echo "st=genbad; pp_n=$pp_n; pp_fail=$pp_fail" > "$V"; return
    fi
    gen_ms=$(( ($(date +%s%N) - g0) / 1000000 ))
    # the file without its per-function equations, their tactics and Lean's
    # elaborator: the program's model and model_main_eq; each equation is
    # checked on its own in pass B
    awk '/^import Lean$/{next} /^-- fmodel: the tactics of the equations$/{skip=1} /^end Prog$/{skip=0} !skip' "$TMP/$k.full.lean" > "$TMP/$k.lean"
    # F.defined: main's run ends, and not with a panic. Checked in the
    # same Lean run as model_main_eq (it rewrites with it, so a file of its
    # own would check the model a second time); each theorem's axioms are
    # read on their own.
    local ret t0 chk_ms def_this=0
    ret="$(grep -A1 '^theorem model_main_eq :' "$TMP/$k.lean" | tail -1 | sed 's/^ *//; s/ = some Model.«main».go := by$//')"
    { sed '/^end Prog$/d' "$TMP/$k.lean"
      echo '/-- F.defined (AGORA-1023): main'"'"'s run ends, and not with a panic. -/'
      echo 'theorem main_defined :'
      echo "    Option.map (fun r => r.1.toBool) ($ret) = some true := by"
      echo '  rw [model_main_eq]; decide +kernel'
      echo 'end Prog'
      echo '#print axioms Prog.model_main_eq'
      echo '#print axioms Prog.main_defined'; } > "$TMP/$k.both.lean"
    t0=$(date +%s%N)
    leanrun "$FMODEL_TIMEOUT" "$TMP/$k.both.lean" "$TMP/$k.lean.out"; local lrc=$?
    chk_ms=$(( ($(date +%s%N) - t0) / 1000000 ))
    # (past the memory cap: run again, alone and uncapped, after pass A)
    if [ "$lrc" = 99 ]; then echo "st=retry" > "$V"; return; fi
    local ok=0 crc
    if axioms_ok "$TMP/$k.lean.out" Prog.model_main_eq; then
        ok=1; axioms_ok "$TMP/$k.lean.out" Prog.main_defined && def_this=1
    elif [ "$lrc" = 124 ]; then
        # (the two together past the bound: the model alone, as it was
        # checked before, then main_defined on its own)
        t0=$(date +%s%N)
        check "$TMP/$k.lean"; crc=$?
        if [ "$crc" = 99 ]; then echo "st=retry" > "$V"; return; fi
        if [ "$crc" = 0 ]; then
            ok=1; chk_ms=$(( ($(date +%s%N) - t0) / 1000000 ))
            sed '$d' "$TMP/$k.both.lean" | sed '$d' > "$TMP/$k.def.lean"
            FMODEL_EQ_TIMEOUT="$FMODEL_TIMEOUT" check_thm "$TMP/$k.def.lean" "Prog.main_defined"; crc=$?
            if [ "$crc" = 99 ]; then echo "st=retry" > "$V"; return; fi
            [ "$crc" = 0 ] && def_this=1
        fi
    fi
    if [ "$ok" = 1 ]; then
        echo "  proved  $b  (generated in $gen_ms ms, checked in $chk_ms ms)"
        if [ "$def_this" = 1 ]; then echo "    defined: it never stops with an error (main_defined)"
        else echo "    defined: not proved (the model stops with an error, or the check failed)"; fi
        echo "    panic points listed: $pp_n"
        # (step 2: main takes no input, so its one run is the program's;
        # main_defined says that run ends and reaches no panic, so every
        # listed place is discharged by it, and the program always finishes)
        if [ "$def_this" = 1 ]; then
            if [ "$pp_n" -gt 0 ] 2>/dev/null; then echo "    discharged: all $pp_n listed places (no run reaches them, by main_defined)"; fi
            echo "    terminates: it always finishes (main_defined: its one run ends)"
        fi
        # (no place listed: no run can stop with an error, so main's must not)
        if [ "$pp_n" = 0 ] && [ "$def_this" = 0 ]; then echo "  PANICS  $b: no panic point listed, but main_defined is not proved"; fi
        echo "st=proved; pp_n=$pp_n; pp_fail=$pp_fail; def_this=$def_this; chk_ms=$chk_ms" > "$V"
    else
        echo "  REFUSED  $b"; grep -m3 error "$TMP/$k.lean.out" | sed 's/^/        /'
        echo "st=refused; pp_n=$pp_n; pp_fail=$pp_fail" > "$V"
    fi
    } >> "$L" 2>&1
}

# Pass B, one check: "differ B", "eq B FNAME" or "mut B KIND N".
# Writes $TMP/t/<B>.<what>: its result (and the lines it prints).
task() {
    local what="$1" b="$2" R rc
    case "$what" in
    differ)
        R="$TMP/t/$b.differ"
        differ "$b" "$(cat "$TMP/$b.src")" "$TMP/$b.lean"; rc=$?
        # (past the memory cap: queued again, to run alone and uncapped)
        if [ "$rc" = 99 ]; then echo "$*" >> "$TMP/retry"; return; fi
        echo "$rc" > "$R" ;;
    eq)
        local fname="$3" e0; R="$TMP/t/$b.eq.$fname"
        # (with the tactics and the blocks before it: a function's proof uses
        # the lemmas of the functions it calls, whose blocks come first)
        { echo "import Lean"; strip_main_eq "$TMP/$b.lean" | sed '/^end Prog$/d'
          awk -v f="$fname" '/^end Prog$/ {exit} /^-- fmodel: the tactics of the equations$/ {on=1} /^-- fmodel: equation / {if (mine) exit; if ($0 == "-- fmodel: equation " f) mine=1} on {print}' "$TMP/$b.full.lean"
          echo "end Prog"; } > "$TMP/$b.eq.$fname.lean"
        e0=$(date +%s%N)
        check_thm "$TMP/$b.eq.$fname.lean" "Prog.model_${fname}_eq"; rc=$?
        # (one past the memory cap is past a bound, as one past its time is:
        # an equation is reported, not gated)
        if [ "$rc" = 0 ]; then
            echo "ok $(( ($(date +%s%N) - e0) / 1000000 ))" > "$R"
        else
            echo "no $(( ($(date +%s%N) - e0) / 1000000 ))" > "$R"
        fi ;;
    mut)
        local kind="$3" n="$4" re to line chk_ms
        R="$TMP/t/$b.mut.$kind.$n"
        mut_re "$kind"
        chk_ms="$(sed -n 's/.*chk_ms=\([0-9]*\).*/\1/p' "$TMP/$b.vars")"
        line="$(grep -n "$re" "$TMP/$b.lean" | sed -n "${n}p" | cut -d: -f1)"
        sed "${line}s/$re/$to/" "$TMP/$b.lean" > "$TMP/$b.m.$kind.$n.lean"
        # a mutant is checked within four times the program's own check:
        # one whose loop no longer ends would run the whole fuel
        check "$TMP/$b.m.$kind.$n.lean" "$(( chk_ms * 4 / 1000 + 10 ))"; rc=$?
        if [ "$rc" = 99 ]; then echo "$*" >> "$TMP/retry"; return; fi
        if [ "$rc" = 0 ]; then echo equiv > "$R"; else echo caught > "$R"; fi ;;
    esac
}
export -f leanrun strip_main_eq differ axioms_ok check_thm check mut_re prep task

echo "fmodel: $JOBS Lean runs at a time, each capped at ${LEAN_CAP:-no} MB"
# Pass A, then the programs whose check passed the memory cap, one at a
# time and uncapped.
for i in "${!files[@]}"; do printf '%s\0%s\0' "$i" "${files[$i]}"; done | xargs -r -0 -n 2 -P "$JOBS" bash -c 'prep "$0" "$1"'
retried=0
for i in "${!files[@]}"; do
    f="${files[$i]}"; k="p$i"
    if grep -qx 'st=retry' "$TMP/$k.vars" 2>/dev/null; then
        retried=$((retried + 1)); LEAN_CAP="" prep "$i" "$f"; echo "heavy=1" >> "$TMP/$k.vars"
    fi
done

# Pass B: the tasks of every proved model, the slowest model's first (its
# mutants are bounded by four times its check: they set the run's length).
# A model whose check passed the memory cap in pass A is heavy: its tasks
# run one at a time and uncapped, beside one capped light task at a time
# (two heavy checks would not fit where the cap was set for JOBS light
# ones); with no heavy model, the light tasks run JOBS at a time.
# (one task a line; a program's name, a function's and a kind have no blank)
mkdir -p "$TMP/t"; : > "$TMP/heavy"; : > "$TMP/retry"
for i in "${!files[@]}"; do
    f="${files[$i]}"; b="p$i"   # (the files' key: the index alone, so a task line is safe for xargs)
    st=; chk_ms=0; heavy=0; . "$TMP/$b.vars"
    [ "$st" = proved ] || continue
    {
        echo "$chk_ms differ $b"
        # (an equation takes up to FMODEL_EQ_TIMEOUT, whatever its program's
        # check took: before every other check)
        [ "$FMODEL_EQ" = 0 ] || for fname in $(sed -n 's/^-- fmodel: equation //p' "$TMP/$b.full.lean"); do echo "$((chk_ms + 1000000)) eq $b $fname"; done
        # the selftest's four kinds of mutation, each tried on each of the
        # first occurrences of its kind (up to four)
        for kind in operator constant branch loop; do
            mut_re "$kind"
            nk=$(grep -c "$re" "$TMP/$b.lean"); [ "$nk" -gt 4 ] && nk=4
            for n in $(seq 1 "$nk"); do echo "$chk_ms mut $b $kind $n"; done
        done
    } | if [ "$heavy" = 1 ]; then cut -d' ' -f2- >> "$TMP/heavy"; else cat; fi
done | sort -s -k1,1nr | cut -d' ' -f2- > "$TMP/light"
light_jobs="$JOBS"
if [ -s "$TMP/heavy" ]; then
    light_jobs=1
    LEAN_CAP="" xargs -L 1 -P 1 bash -c 'task "$@"' _ < "$TMP/heavy" &
    heavy_pid=$!
fi
xargs -r -L 1 -P "$light_jobs" bash -c 'task "$@"' _ < "$TMP/light"
[ -n "${heavy_pid:-}" ] && wait "$heavy_pid"
# (the checks past the memory cap, one at a time and uncapped)
if [ -s "$TMP/retry" ]; then
    retried=$((retried + $(wc -l < "$TMP/retry")))
    LEAN_CAP="" xargs -L 1 -P 1 bash -c 'task "$@"' _ < "$TMP/retry"
fi

# Pass C: the report.
for i in "${!files[@]}"; do
    f="${files[$i]}"; b="$(basename "$f" .nu)"; k="p$i"   # (k: the files' key, b: the name shown)
    st=; pp_n=-1; pp_fail=0; def_this=0; reason=
    # (a program pass A left no verdict for fails the run)
    if [ ! -s "$TMP/$k.vars" ] || ! . "$TMP/$k.vars" || [ -z "$st" ] || [ "$st" = retry ]; then
        gen_bad=$((gen_bad + 1)); echo "  FMODEL  $b: no verdict (its check did not finish)"; continue
    fi
    cat "$TMP/$k.log"
    # (the panic-point list, of every program nurlc gave a values IR)
    [ "$pp_fail" = 1 ] && pp_bad=$((pp_bad + 1))
    if [ "$pp_n" = 0 ]; then pp_none=$((pp_none + 1))
    elif [ "$pp_n" -gt 0 ] 2>/dev/null; then pp_some=$((pp_some + 1)); pp_pts=$((pp_pts + pp_n)); fi
    case "$st" in
        unsup) unsup=$((unsup + 1)); echo "$reason" >> "$TMP/reasons"; continue ;;
        genbad) gen_bad=$((gen_bad + 1)); continue ;;
        refused) refused=$((refused + 1)); continue ;;
    esac
    proved=$((proved + 1))
    if [ "$def_this" = 1 ]; then
        def_ok=$((def_ok + 1)); term_ok=$((term_ok + 1))
        if [ "$pp_n" -gt 0 ] 2>/dev/null; then pp_disc=$((pp_disc + pp_n)); pp_disc_progs=$((pp_disc_progs + 1)); fi
    else def_no=$((def_no + 1)); fi
    if [ "$pp_n" = 0 ] && [ "$def_this" = 0 ]; then pp_bad=$((pp_bad + 1)); fi
    dr="$(cat "$TMP/t/$k.differ" 2>/dev/null || echo 2)"
    # (a binary that stopped with a panic ran a listed place)
    if [ "$(cat "$TMP/$k.rc" 2>/dev/null)" = 134 ] && [ "$pp_n" = 0 ]; then pp_bad=$((pp_bad + 1)); echo "  PANICS  $b: the binary panicked, but no panic point is listed"; fi
    if [ "$dr" = 0 ]; then dif_ok=$((dif_ok + 1))
    elif [ "$dr" = 2 ]; then dif_none=$((dif_none + 1)); echo "    differential: no run (the model's #eval or the binary did not build)"
    else dif_bad=$((dif_bad + 1)); echo "    DIFFERS  $b: the model's output or status is not the binary's"
        grep '^fmodel-' "$TMP/$k.lean.run.out" | cut -c1-200 | sed 's/^/        model:  /'
        echo "        binary: rc $(timeout 10 "$TMP/$k.bin" < /dev/null > /dev/null 2>&1; echo $?), $(wc -c < "$TMP/$k.stdout") bytes"
    fi
    [ "$FMODEL_EQ" = 0 ] || for fname in $(sed -n 's/^-- fmodel: equation //p' "$TMP/$k.full.lean"); do
        read -r er ems < "$TMP/t/$k.eq.$fname" 2>/dev/null || { er=no; ems=0; }
        if [ "$er" = ok ]; then eq_ok=$((eq_ok + 1)); echo "    equation $fname for every argument: proved ($ems ms)"
        else eq_no=$((eq_no + 1)); echo "    equation $fname for every argument: not proved ($ems ms)"; fi
    done
    # a mutant the kernel accepts gives the same result as the program (the
    # theorem says it equals the run), so it is counted as one the result
    # does not depend on; every kind must be refused at least once over the
    # corpus (one program's result may not depend on any of its constants:
    # vec_push_len's length does not depend on what it pushes).
    for kind in operator constant branch loop; do
        caught_kind=0; seen_kind=0
        # (the occurrences pass B scheduled: each must have a verdict)
        mut_re "$kind"
        nk=$(grep -c "$re" "$TMP/$k.lean"); [ "$nk" -gt 4 ] && nk=4
        for n in $(seq 1 "$nk"); do
            seen_kind=1
            if [ ! -s "$TMP/t/$k.mut.$kind.$n" ]; then
                mut_lost=$((mut_lost + 1)); echo "  SELFTEST  $b: the $kind mutant $n has no verdict"
            elif [ "$(cat "$TMP/t/$k.mut.$kind.$n")" = equiv ]; then mut_equiv=$((mut_equiv + 1))
            else mut_ok=$((mut_ok + 1)); caught_kind=1; echo "$kind" >> "$TMP/kinds"; fi
        done
        if [ "$seen_kind" = 1 ] && [ "$caught_kind" = 0 ]; then
            echo "    (the result does not depend on any $kind it was given)"
        fi
    done
done
echo "fmodel: $proved proved, $unsup not modelled (by reason below), $refused refused by the kernel"
echo "differential (the model's run against the binary's: stdout and status): $dif_ok agree, $dif_bad differ, $dif_none not run"
echo "F.defined (main's run ends, not with a panic): $def_ok proved, $def_no not proved"
echo "F.defined, step 1 (the places it can stop with an error, no value reasoning): $pp_none programs with none, $pp_some with a list ($pp_pts places), $pp_bad failed or inconsistent"
echo "F.defined, step 2 (a listed place proved unreachable): $pp_disc places in $pp_disc_progs programs discharged by main_defined (a program with no input has one run); the rest stay open"
echo "F.term (it always finishes): $term_ok programs proved by main_defined; every other program not claimed"
if [ "$FMODEL_EQ" = 0 ]; then echo "equations for every argument: not asked for (FMODEL_EQ=0)"
else echo "equations for every argument (functions besides main: a loop by F.loop_agree, a call by the callee's body lemma, recursion by induction on the fuel): $eq_ok proved, $eq_no not proved"
fi
for kind in operator constant branch loop; do
    grep -qx "$kind" "$TMP/kinds" || { mut_missed=$((mut_missed + 1)); echo "  SELFTEST: no mutant of kind $kind was refused anywhere"; }
done
echo "selftest: $mut_ok mutants refused, $mut_equiv the result does not depend on; kinds refused: $(sort -u "$TMP/kinds" | tr '\n' ' ')"
[ "$mut_lost" = 0 ] || echo "selftest: $mut_lost scheduled mutants have no verdict"
[ "${retried:-0}" = 0 ] || echo "memory: $retried checks past ${LEAN_CAP:-?} MB run again, one at a time and uncapped"
sort "$TMP/reasons" | uniq -c | sort -rn | sed 's/^/  /'
[ "$refused" = 0 ] && [ "$gen_bad" = 0 ] && [ "$mut_missed" = 0 ] && [ "$mut_lost" = 0 ] && [ "$dif_bad" = 0 ] && [ "$dif_none" = 0 ] && [ "$pp_bad" = 0 ]
