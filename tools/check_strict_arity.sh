#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
# ============================================================
#  check_strict_arity.sh — no first-party file may contain the
#  n-ary `&`/`|` arity trap.
#
#  `? & a b c d { then } { else }` reads as a four-way AND and is
#  not one: `&` is BINARY, so it takes `a b`, then `c` and `d` are
#  consumed as the bare then/else values and the two blocks that
#  follow run as plain statements. The conditional logic is wrong
#  and the compiler still emits a working binary — nothing
#  downstream can tell, which is what makes it worth a gate.
#
#  nurlc errors on this. This script runs the compiler over every
#  first-party .nu file that no other gate holds to it. These must
#  compile, or their gate fails: a program of the corpus whose golden
#  says COMPILE OK (run_tests.sh), a module of the library
#  (stdlib_eager.sh), a module of a package (check_package_entries.py
#  --modules); and tools/fuzz/holes/check.sh fails a probe refused for
#  its arity. (`--all`, or files by name: those too.)
#
#  It found the shape it was written for on its first run:
#  examples/audio_sparcles2.nu culled EVERY particle on every frame
#  because the off-screen test's second half had been swallowed and
#  the kill ran unconditionally.
#
#  Usage:
#    ./tools/check_strict_arity.sh            # what no other gate compiles
#    ./tools/check_strict_arity.sh --all      # whole first-party tree
#    ./tools/check_strict_arity.sh FILE…      # just those files
#
#  Exit codes:
#    0 — clean
#    1 — at least one file carries the trap (offenders listed)
#    2 — environment problem (nurlc missing)
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

NURLC="$ROOT_DIR/build/nurlc"
if [[ ! -x "$NURLC" ]]; then
    echo "ERROR: $NURLC not found. Run ./build.sh first." >&2
    exit 2
fi

ALL=0
if [[ "${1:-}" == --all ]]; then ALL=1; shift; fi
if [[ $# -ge 1 ]]; then
    ALL=1
    FILES=("$@")
else
    # The tracked inventory, minus bench/ (recorded model outputs, not
    # first-party source) and vendored deps/ copies. A hand-listed set of
    # directories silently skips whatever is added next: this one named
    # six and left unikernel/ and pttvoice/ out.
    mapfile -t FILES < <(
        {
            if git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1
            then
                git -C "$ROOT_DIR" ls-files '*.nu'
            else
                find . -name '*.nu' -type f | sed 's|^\./||'
            fi
        } | grep -Ev '^bench/|/deps/' | sort -u
    )
fi

# compiler/tests/ carries fixtures whose JOB is to be wrong — including
# this diagnostic's own regression, so without an exclusion the gate
# flags the test that proves the gate works.
#
# Ask the GOLDEN, not the name. A golden whose first line is
# "COMPILE FAIL" marks a test the corpus expects the compiler to reject;
# run_san_tests.sh chose that rule for exactly this reason ("and
# whatever tomorrow's negative test is called"). A name list would be
# the fourth copy in this repo, and the copy that gets forgotten fails
# in a way that reads as a real defect.
is_deliberate_failure() {
    case "$1" in
        compiler/tests/*) ;;
        *) return 1 ;;
    esac
    local base golden
    base="$(basename "$1" .nu)"
    golden="$ROOT_DIR/compiler/tests/outputs/$base.txt"
    [[ -f "$golden" ]] || return 1
    case "$(head -n 1 "$golden")" in
        "COMPILE FAIL"*) return 0 ;;
        *) return 1 ;;
    esac
}

# Only the arity diagnostic counts. A file that fails to compile for an
# unrelated reason (a package module that needs its deps/ resolved, say)
# is not this gate's business — it has its own.
#
# One compiler process per file over ~2,500 files is six minutes of CI
# wall time, nearly all of it process startup, and it was the step that
# pushed the compiler job past its budget and into a cancelled — that
# is, undiagnosable — run. The work is embarrassingly parallel: each
# file is compiled alone and only its own diagnostics are read.
# compiled by another gate, which fails when this diagnostic stops it
is_held_elsewhere() {
    case "$1" in
        tools/fuzz/holes/open/*) return 1 ;;
        tools/fuzz/holes/*|stdlib/*|packages/*/src/*) return 0 ;;
        compiler/tests/*) ;;
        *) return 1 ;;
    esac
    # (one that a host may skip, for what it `requires`, is compiled nowhere there)
    grep -q '^// requires:' "$1" && return 1
    local golden="$ROOT_DIR/compiler/tests/outputs/$(basename "$1" .nu).txt"
    [[ "$1" == "compiler/tests/$(basename "$1")" && -f "$golden" && "$(head -n 1 "$golden")" == "COMPILE OK" ]]
}
CHECK=()
SKIPPED=0
ELSEWHERE=0
for f in "${FILES[@]}"; do
    [[ -f "$f" ]] || continue
    if is_deliberate_failure "$f"; then SKIPPED=$((SKIPPED + 1)); continue; fi
    if (( ALL == 0 )) && is_held_elsewhere "$f"; then ELSEWHERE=$((ELSEWHERE + 1)); continue; fi
    CHECK+=("$f")
done

JOBS="${NURL_CHECK_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}"
HITS="$(mktemp)"
trap 'rm -f "$HITS"' EXIT
if (( ${#CHECK[@]} > 0 )); then
    printf '%s\n' "${CHECK[@]}" | NURLC_BIN="$NURLC" xargs -P "$JOBS" -I{} bash -c '
        out="$("$NURLC_BIN" "$1" 2>&1 >/dev/null \
              | grep -E ": error: the condition (is .* is no part of it|of this .\?. ends before)")"
        [[ -n "$out" ]] && printf "%s\n" "$out"
        exit 0
    ' _ {} > "$HITS"
fi
mapfile -t OFFENDERS < "$HITS"

if (( ${#OFFENDERS[@]} > 0 )); then
    echo "ERROR: the n-ary '&'/'|' arity trap is present in ${#OFFENDERS[@]} place(s):" >&2
    printf '%s\n' "${OFFENDERS[@]}" >&2
    echo >&2
    echo "Each '&' and '|' takes exactly TWO operands. For n conditions write" >&2
    echo "n-1 of them up front:  ? & & & a b c d { then } { else }" >&2
    exit 1
fi

echo "strict-arity: OK — ${#CHECK[@]} files carry no arity trap ($SKIPPED deliberate-failure fixtures skipped, $ELSEWHERE held to it by the gates that compile them)."
