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
#  INTERP_CORPUS=tests|examples|all (default all).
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

agree=0; disagree=0; unsup=0; noir=0; slow=0
: > "$TMP/reasons"

# run_one NAME SRC EXPECTED_STATUS EXPECTED_STDOUT_FILE
run_one() {
    local name="$1" src="$2" want_rc="$3" want_out="$4"
    if ! "$NURLC" --emit-core=values "$src" > "$TMP/p.core" 2>/dev/null; then
        noir=$((noir + 1)); return
    fi
    "$CERT" interp "$TMP/p.core" > "$TMP/p.out" 2> "$TMP/p.err"
    local rc=$?
    if grep -q '^interp-unsupported: ' "$TMP/p.err"; then
        unsup=$((unsup + 1))
        # the reason up to its first `:`, so the table counts kinds
        sed -n 's/^interp-unsupported: \([^:]*\).*/\1/p' "$TMP/p.err" | head -1 >> "$TMP/reasons"
        return
    fi
    if [ "$rc" = "$want_rc" ] && cmp -s "$TMP/p.out" "$want_out"; then
        agree=$((agree + 1))
    else
        disagree=$((disagree + 1))
        echo "  DISAGREE  $name: interpreter exit $rc, binary exit $want_rc"
        diff <(head -c 2000 "$TMP/p.out") <(head -c 2000 "$want_out") | head -6 | sed 's/^/        /'
    fi
}

if [ "$CORPUS" = tests ] || [ "$CORPUS" = all ]; then
    for gold in compiler/tests/outputs/*.txt; do
        name="$(basename "$gold" .txt)"
        src="compiler/tests/$name.nu"
        [ -f "$src" ] || continue
        case "$name" in should_fail_*|diag_*|borrow_*|should_warn_*|lint_*) continue ;; esac
        [ "$(sed -n 1p "$gold")" = "COMPILE OK" ] && [ "$(sed -n 2p "$gold")" = "LINK OK" ] || continue
        want_rc="$(sed -n 's/^EXIT //p' "$gold" | head -1)"
        [ -n "$want_rc" ] || continue
        sed '1,/^OUTPUT$/d' "$gold" > "$TMP/want.out"
        run_one "tests/$name" "$src" "$want_rc" "$TMP/want.out"
    done
fi

if [ "$CORPUS" = examples ] || [ "$CORPUS" = all ]; then
    for src in examples/*.nu; do
        name="$(basename "$src" .nu)"
        "$NURLC" --emit-core=values "$src" > "$TMP/e.core" 2>/dev/null || { noir=$((noir + 1)); continue; }
        # (only a program the interpreter runs is built: the binary is the
        # reference for those)
        "$CERT" interp "$TMP/e.core" > /dev/null 2> "$TMP/e.err"
        if grep -q '^interp-unsupported: ' "$TMP/e.err"; then
            unsup=$((unsup + 1))
            sed -n 's/^interp-unsupported: \([^:]*\).*/\1/p' "$TMP/e.err" | head -1 >> "$TMP/reasons"
            continue
        fi
        if ! "$ROOT/nurl.sh" "$src" "$TMP/e.bin" > /dev/null 2>&1; then noir=$((noir + 1)); continue; fi
        timeout 10 "$TMP/e.bin" < /dev/null > "$TMP/e.out" 2>/dev/null
        brc=$?
        # (a binary past its 10 s did not finish: no reference to compare with)
        if [ "$brc" = 124 ]; then slow=$((slow + 1)); echo "  TIMEOUT  examples/$name: the binary did not finish in 10 s"; continue; fi
        run_one "examples/$name" "$src" "$brc" "$TMP/e.out"
    done
fi

echo "interp: $agree agree, $disagree disagree, $unsup not run (by reason below), $noir with no IR or no binary"
sort "$TMP/reasons" | uniq -c | sort -rn | sed 's/^/  /'
[ "$disagree" = 0 ] && [ "$slow" = 0 ]
