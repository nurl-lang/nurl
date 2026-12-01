#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/ncore/fmodel.sh — F.model over a corpus (AGORA-1022).
#
#  For each program: `nurlc --emit-core=values`, then `nurl-cert fmodel`
#  writes its Lean model (the deep term VP, Model.<f> per function, and
#  model_main_eq: F.run of main ends as Model.main says), and Lean checks
#  it against the built formal/ library (kernel, `decide +kernel`; the
#  theorem's axioms are printed and must be Lean's standard ones).
#
#  Selftest, on every proved model: four mutations of the generated model
#  - an operator, a constant, a swapped branch, a dropped loop round -
#  each must make model_main_eq fail. One that does not is a failure.
#
#  Corpora: tools/ncore/certify/ (default) and examples/ (FMODEL_CORPUS=all).
#  Prints: proved / not modelled (by reason) / refused by the kernel, and
#  the time per program. FMODEL_TIMEOUT bounds each check (default 300 s);
#  a check past it counts as not proved. Exit 0 iff nothing generated is refused and every
#  mutation is caught.
#  Needs build/nurlc, NURL_CERT (default build/nurl-cert), lake, and
#  formal/ built (lake build F).
# ============================================================
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="${NURLC:-$ROOT/build/nurlc}"
CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
proved=0; unsup=0; refused=0; mut_ok=0; mut_missed=0
: > "$TMP/reasons"

files=(tools/ncore/certify/*.nu)
[ "${FMODEL_CORPUS:-certify}" = all ] && files+=(examples/*.nu)

check() {  # LEAN_FILE -> 0 iff it builds and the theorem rests on standard axioms
    { cat "$1"; echo '#print axioms Prog.model_main_eq'; } > "$1.ax.lean"
    # (a model the kernel does not check within the bound is not proved: a
    # mutant whose loop never ends runs the whole fuel)
    ( cd formal && timeout "${FMODEL_TIMEOUT:-300}" lake env lean "$1.ax.lean" ) > "$1.out" 2>&1 || return 1
    grep -q "^'Prog.model_main_eq' depends on axioms: \[\(propext\|Quot.sound\|Classical.choice\|, \)*\]$" "$1.out" \
        || grep -q "^'Prog.model_main_eq' does not depend on any axioms$" "$1.out"
}

mutate() {  # NAME FILE SED -> counts whether the mutation is caught
    sed "$3" "$2" > "$TMP/m.lean"
    if cmp -s "$2" "$TMP/m.lean"; then return; fi   # nothing of that kind in this model
    if check "$TMP/m.lean"; then mut_missed=$((mut_missed + 1)); echo "  MUTATION NOT CAUGHT  $1: $3"
    else mut_ok=$((mut_ok + 1)); fi
}

for f in "${files[@]}"; do
    b="$(basename "$f" .nu)"
    "$NURLC" --emit-core=values "$f" > "$TMP/$b.core" 2>/dev/null || { unsup=$((unsup + 1)); echo "no values IR" >> "$TMP/reasons"; continue; }
    if ! "$CERT" fmodel "$TMP/$b.core" > "$TMP/$b.lean" 2> "$TMP/$b.err"; then
        unsup=$((unsup + 1))
        sed -n 's/^unsupported: \([^:]*\).*/\1/p' "$TMP/$b.err" | head -1 >> "$TMP/reasons"
        continue
    fi
    t0=$(date +%s%N)
    if check "$TMP/$b.lean"; then
        proved=$((proved + 1))
        echo "  proved  $b  ($(( ($(date +%s%N) - t0) / 1000000 )) ms)"
        # the four mutations of the selftest (each changes what any loop or
        # sum computes, so a model it leaves "correct" means the check is blind)
        if grep -q 'F.op2 \.add' "$TMP/$b.lean"; then
            mutate "$b operator" "$TMP/$b.lean" 's/F.op2 \.add/F.op2 .sub/g'
        else
            mutate "$b operator" "$TMP/$b.lean" 's/F.op2 \.\(sub\|mul\|lt\|gt\)/F.op2 .add/g'
        fi
        mutate "$b constant" "$TMP/$b.lean" 's/: Nat := \([0-9][0-9]*\)$/: Nat := (\1 + 1)/g'
        mutate "$b branch" "$TMP/$b.lean" '0,/ ≠ 0 then$/s// = 0 then/'
        mutate "$b loop cut to one round" "$TMP/$b.lean" 's/for _ in \[0:[0-9]*\] do$/for _ in [0:1] do/g'
    else
        refused=$((refused + 1))
        echo "  REFUSED  $b"; grep -m3 error "$TMP/$b.lean.out" | sed 's/^/        /'
    fi
done

echo "fmodel: $proved proved, $unsup not modelled (by reason below), $refused refused by the kernel"
echo "selftest: $mut_ok mutations caught, $mut_missed not caught"
sort "$TMP/reasons" | uniq -c | sort -rn | sed 's/^/  /'
[ "$refused" = 0 ] && [ "$mut_missed" = 0 ]
