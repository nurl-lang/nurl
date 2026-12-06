#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/ncore/interp.sh — the value-carrying core IR (`nurlc
#  --emit-core=values`, AGORA-1021) run by nurl-cert's interpreter
#  (packages/nurl-cert/src/interp.nu), compared with the binary.
#
#  Corpora: the programs of compiler/tests/ the suite runs (their goldens,
#  outputs/<name>.txt, are what the binary prints and its status), and
#  examples/ (built and run here, stdin empty, 10 s each).
#
#  For each program: the interpreter runs it, or says what it does not run
#  (`interp-unsupported: <why>`), counted by reason. A program it runs must
#  agree with the binary: the same stdout and the same status. Every
#  mismatch is a gap of the IR or a compiler bug, and fails the run.
#
#  Env: NURLC (default build/nurlc), NURL_CERT (default build/nurl-cert),
#  INTERP_CORPUS=tests|examples|all (default all), JOBS (default nproc).
#  Exit 0 iff no program the interpreter runs disagrees, and every binary
#  run as a reference finishes within its 10 s (one that does not is
#  reported as TIMEOUT, not compared). An unknown INTERP_CORPUS exits 2.
# ============================================================
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="${NURLC:-$ROOT/build/nurlc}"
CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
CORPUS="${INTERP_CORPUS:-all}"
case "$CORPUS" in tests|examples|all) ;; *) echo "interp: INTERP_CORPUS=$CORPUS: expected tests, examples or all" >&2; exit 2 ;; esac
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
[ -x "$NURLC" ] || { echo "interp: $NURLC not found — run ./build.sh" >&2; exit 2; }
[ -x "$CERT" ] || { echo "interp: $CERT not found — build packages/nurl-cert" >&2; exit 2; }

agree=0; disagree=0; unsup=0; noir=0; slow=0; agreed_ex=
: > "$TMP/reasons"

# Each program is a job of its own (JOBS at a time, default nproc); job I
# writes $TMP/r/I: its verdict on the first line (agree, disagree, unsup
# <why>, noir, slow), then what it prints. The report reads them in order.
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
export ROOT NURLC CERT TMP
mkdir -p "$TMP/r"

# run_one I NAME SRC EXPECTED_STATUS EXPECTED_STDOUT_FILE
run_one() {
    local i="$1" name="$2" src="$3" want_rc="$4" want_out="$5" R="$TMP/r/$1"
    if ! "$NURLC" --emit-core=values "$src" > "$TMP/$i.core" 2>/dev/null; then
        echo noir > "$R"; return
    fi
    "$CERT" interp "$TMP/$i.core" > "$TMP/$i.out" 2> "$TMP/$i.err"
    local rc=$?
    if grep -q '^interp-unsupported: ' "$TMP/$i.err"; then
        # the reason up to its first `:`, so the table counts kinds
        echo "unsup $(sed -n 's/^interp-unsupported: \([^:]*\).*/\1/p' "$TMP/$i.err" | head -1)" > "$R"
        return
    fi
    if [ "$rc" = "$want_rc" ] && cmp -s "$TMP/$i.out" "$want_out"; then
        echo agree > "$R"
    else
        { echo disagree
          echo "  DISAGREE  $name: interpreter exit $rc, binary exit $want_rc"
          diff <(head -c 2000 "$TMP/$i.out") <(head -c 2000 "$want_out") | head -6 | sed 's/^/        /'; } > "$R"
    fi
}

# one I KIND SRC: a program of compiler/tests/ (KIND tests: its golden is
# the reference) or of examples/ (KIND examples: built and run here)
one() {
    local i="$1" kind="$2" src="$3" name
    name="$(basename "$src" .nu)"
    if [ "$kind" = tests ]; then
        local gold="compiler/tests/outputs/$name.txt" want_rc
        want_rc="$(sed -n 's/^EXIT //p' "$gold" | head -1)"
        sed '1,/^OUTPUT$/d' "$gold" > "$TMP/$i.want"
        run_one "$i" "tests/$name" "$src" "$want_rc" "$TMP/$i.want"
        return
    fi
    "$NURLC" --emit-core=values "$src" > "$TMP/$i.ecore" 2>/dev/null || { echo noir > "$TMP/r/$i"; return; }
    # (only a program the interpreter runs is built: the binary is the
    # reference for those)
    "$CERT" interp "$TMP/$i.ecore" > /dev/null 2> "$TMP/$i.eerr"
    if grep -q '^interp-unsupported: ' "$TMP/$i.eerr"; then
        echo "unsup $(sed -n 's/^interp-unsupported: \([^:]*\).*/\1/p' "$TMP/$i.eerr" | head -1)" > "$TMP/r/$i"
        return
    fi
    if ! "$ROOT/nurl.sh" "$src" "$TMP/$i.bin" > /dev/null 2>&1; then echo noir > "$TMP/r/$i"; return; fi
    timeout 10 "$TMP/$i.bin" < /dev/null > "$TMP/$i.bout" 2>/dev/null
    local brc=$?
    # (a binary past its 10 s did not finish: no reference to compare with)
    if [ "$brc" = 124 ]; then printf 'slow\n  TIMEOUT  examples/%s: the binary did not finish in 10 s\n' "$name" > "$TMP/r/$i"; return; fi
    run_one "$i" "examples/$name" "$src" "$brc" "$TMP/$i.bout"
}
export -f run_one one

: > "$TMP/jobs"
if [ "$CORPUS" = tests ] || [ "$CORPUS" = all ]; then
    for gold in compiler/tests/outputs/*.txt; do
        name="$(basename "$gold" .txt)"
        src="compiler/tests/$name.nu"
        [ -f "$src" ] || continue
        case "$name" in should_fail_*|diag_*|borrow_*|should_warn_*|lint_*) continue ;; esac
        [ "$(sed -n 1p "$gold")" = "COMPILE OK" ] && [ "$(sed -n 2p "$gold")" = "LINK OK" ] || continue
        [ -n "$(sed -n 's/^EXIT //p' "$gold" | head -1)" ] || continue
        echo "tests $src" >> "$TMP/jobs"
    done
fi
if [ "$CORPUS" = examples ] || [ "$CORPUS" = all ]; then
    for src in examples/*.nu; do echo "examples $src" >> "$TMP/jobs"; done
fi
# (a source path has no blank: compiler/tests/ and examples/ names)
awk '{print NR, $0}' "$TMP/jobs" | xargs -r -L 1 -P "$JOBS" bash -c 'one "$@"' _
xrc=$?
# (a job that left no verdict - or a queue that did not run - fails the
# run: that program was never compared)
lost=0
[ "$xrc" = 0 ] || echo "  QUEUE  xargs exited $xrc (JOBS=$JOBS)"
n=$(wc -l < "$TMP/jobs")
for i in $(seq 1 "$n"); do
    [ -s "$TMP/r/$i" ] || { lost=$((lost + 1)); echo "  NO RESULT  $(sed -n "${i}p" "$TMP/jobs")"; continue; }
    read -r v why < "$TMP/r/$i"
    case "$v" in
        agree) agree=$((agree + 1))
            # (an example that agrees is named: the run's own programs, not
            # the compiler's tests, are what it covers, AGORA-1108)
            case "$(sed -n "${i}p" "$TMP/jobs")" in examples\ *) agreed_ex="$agreed_ex $(basename "$(sed -n "${i}p" "$TMP/jobs" | cut -d' ' -f2)" .nu)" ;; esac ;;
        disagree) disagree=$((disagree + 1)); tail -n +2 "$TMP/r/$i" ;;
        unsup) unsup=$((unsup + 1)); echo "$why" >> "$TMP/reasons" ;;
        slow) slow=$((slow + 1)); tail -n +2 "$TMP/r/$i" ;;
        *) noir=$((noir + 1)) ;;
    esac
done

# (a construct the IR leaves implicit is refused, never guessed: an
# instance of a generic drop hook of the program's own runs where the IR
# does not say, AGORA-1108)
refused=0
cat > "$TMP/gdrop.nu" <<'NU'
: Cell [T] { T v i n }

@ Cell_drop [T] sink ( Cell T ) c → v { ( nurl_println_int . c n ) }

@ main → i {
    : ( Cell i ) c @ ( Cell i ) { 7 3 }
    ^ . c n
}
NU
if "$NURLC" --emit-core=values "$TMP/gdrop.nu" > "$TMP/gdrop.core" 2>/dev/null \
    && "$CERT" interp "$TMP/gdrop.core" 2>&1 >/dev/null | grep -qF "interp-unsupported: a drop hook of the program's own, whose calls the IR leaves implicit: Cell_drop__"; then :
else echo "  NOT REFUSED  an instance of a generic drop hook of the program's own"; refused=1; fi

# A text that doubles each turn is refused once the run would hold more
# than the interpreter's heap bound, before the join is made; a strcmp of
# texts that differ is refused too (C fixes only the sign of its value,
# the rest is the linked libc's): never a guess (AGORA-1108)
cat > "$TMP/grow.nu" <<'NU'
$ `stdlib/core/string.nu`

@ main → i {
    : ~ s t `ab`
    : ~ i k 0
    ~ < k 40 {
        = t ( nurl_str_cat t t )
        = k + k 1
    }
    ^ # i ( strlen t )
}
NU
cat > "$TMP/scmp.nu" <<'NU'
@ main → i {
    ( nurl_println_int # i ( strcmp `a` `z` ) )
    ^ 0
}
NU
for g in "grow:a run that holds more than the interpreter's heap bound" "scmp:a strcmp of texts that differ (C fixes only the sign of its value)"; do
    if "$NURLC" --emit-core=values "$TMP/${g%%:*}.nu" > "$TMP/${g%%:*}.core" 2>/dev/null \
        && "$CERT" interp "$TMP/${g%%:*}.core" 2>&1 >/dev/null | grep -qxF "interp-unsupported: ${g#*:}"; then :
    else echo "  NOT REFUSED  ${g%%:*}: ${g#*:}"; refused=1; fi
done

echo "interp: $agree agree, $disagree disagree, $unsup not run (by reason below), $noir with no IR or no binary"
[ -z "$agreed_ex" ] || echo "  examples that agree:$agreed_ex"
sort "$TMP/reasons" | uniq -c | sort -rn | sed 's/^/  /'
[ "$lost" = 0 ] || echo "  $lost programs with no verdict"
[ "$disagree" = 0 ] && [ "$slow" = 0 ] && [ "$lost" = 0 ] && [ "$xrc" = 0 ] && [ "$refused" = 0 ]
