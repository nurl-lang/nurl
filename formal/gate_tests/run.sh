#!/bin/bash
# formal/gate_tests/run.sh — the proof gate's own tests (AGORA-1070).
#
# The gate (Gate.lean's `#formal_gate`, and the kernel replay check.sh runs)
# is what says "no sorry, no new axiom". These scratch libraries hold what
# it must not let through, and one it must pass:
#   GPos      nothing but the three standard axioms          passes
#   GNative   a proof by native_decide                       refused
#   GLong     an axiom whose printed list Lean breaks over
#             several lines (the text gate passed it)        refused
#   GSorry    a sorry                                        refused
#   GLoose    a source file nothing imports                  refused
#   GForeign  a module that imports Lean's elaborator        refused
#   GBogus    a declaration added with the kernel's check
#             switched off: no axiom to find                 refused by the replay
# Run by check.sh after the proof itself is checked; needs formal/ built.
set -uo pipefail
cd "$(dirname "$0")"
cmp -s ../lean-toolchain lean-toolchain || { echo "gate tests: gate_tests/lean-toolchain differs from formal/lean-toolchain" >&2; exit 1; }
fail=0
bad() { echo "gate tests: FAIL: $1" >&2; fail=1; }
# (GSorry's `sorry` is a warning here, as it would be in the proof's build)
lake build > build.log 2>&1 || { cat build.log >&2; echo "gate tests: the scratch libraries did not build" >&2; exit 1; }
rm -f build.log
# pass LIB: the gate accepts it, with its one line
pass() {
    out=$(lake env lean "Check$1.lean" 2>&1); rc=$?
    if [ $rc -ne 0 ] || ! grep -q "^formal gate: .* of \[$1\], and the .* rest on \[.*\] only$" <<<"$out"; then
        bad "$1 should pass the gate (exit $rc): $(head -3 <<<"$out")"
    fi
}
# refuse LIB WORDS: the gate fails, and says WORDS
refuse() {
    out=$(lake env lean "Check$1.lean" 2>&1); rc=$?
    if [ $rc -eq 0 ]; then bad "$1 passed the gate"; return; fi
    grep -q "formal gate: " <<<"$out" || bad "$1 failed, but not by the gate: $(head -3 <<<"$out")"
    grep -qF -- "$2" <<<"$out" || bad "$1 was refused without naming '$2': $(head -4 <<<"$out")"
}
pass GPos
refuse GNative "native_decide"
refuse GNative "GNative.eight"
refuse GLong "anAxiomWhoseNameIsLongEnough"
refuse GLong "GLong.absurd"
refuse GSorry "sorryAx"
refuse GSorry "GSorry.wrong"
refuse GLoose "imported by nothing"
refuse GLoose "GLoose.Loose"
refuse GForeign "leave the proof"
# the kernel replay: a clean library replays, and a declaration the kernel
# never saw does not
lake env leanchecker GPos > /dev/null 2>&1 || bad "leanchecker refuses GPos"
if out=$(lake env leanchecker GBogus 2>&1); then bad "leanchecker accepts GBogus (a declaration added with the kernel's check off)"
else grep -q "GBogus.bad" <<<"$out" || bad "leanchecker refused GBogus without naming GBogus.bad: $(head -3 <<<"$out")"; fi
[ $fail -eq 0 ] || exit 1
echo "gate tests: the gate passes a clean library and refuses native_decide, a wrapped axiom list, sorry, an unimported file and a foreign import; the replay refuses an unchecked declaration"
