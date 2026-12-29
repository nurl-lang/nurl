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
#   GUnsafe   an `unsafe` definition, the word on a line of
#             its own (a line-by-line look misses it)        refused
#   GDup      a theorem two modules declare, one body
#             admitted; Lean keeps the clean one             refused
#   GDeep     a root of two parts (`GDeep.Core`) with a
#             source file nothing imports                    refused
#   GForms    a library whose declarations a program of
#             its own writes (`#formal_forms`)             passes
#   GFormsLoose  one that imports the program itself,
#             not as a tool of its build                   refused
#   GFormsSorry  one with a form that is not proved        refused
#   GUses     a module of the proof that imports a form    refused
#   GBogus    a declaration added with the kernel's check
#             switched off: no axiom to find                 refused by the replay
# and the documents' check (`#formal_docs`), on docs/:
#   good.md         cites GPos's theorems, quotes two        passes
#   stale_name.md   cites a theorem GPos does not hold       refused
#   stale_quote.md  quotes a statement the source has not    refused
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
refuse GUnsafe "\`unsafe\`, \`partial\` or \`opaque\`"
refuse GUnsafe "GUnsafe.cast"
refuse GDup "sorryAx"
refuse GDup "GDup.same"
refuse GDeep "imported by nothing"
refuse GDeep "GDeep.Core.Loose"
out=$(lake env lean CheckGForms.lean 2>&1) && grep -q "^formal forms: .* of \[GForms\], and the .* rest on \[.*\] only$" <<<"$out" \
    || bad "GForms should pass as a library of forms: $(head -3 <<<"$out")"
refuse GFormsLoose "leave the proof"
refuse GFormsLoose "GForms.Pass"
refuse GFormsSorry "sorryAx"
refuse GFormsSorry "GFormsSorry.wrong"
refuse GUses "leave the proof"
refuse GUses "GForms.Made"
# the kernel replay: a clean library replays, and a declaration the kernel
# never saw does not
lake env leanchecker GPos GForms > /dev/null 2>&1 || bad "leanchecker refuses GPos and GForms"
if out=$(lake env leanchecker GBogus 2>&1); then bad "leanchecker accepts GBogus (a declaration added with the kernel's check off)"
else grep -q "GBogus.bad" <<<"$out" || bad "leanchecker refused GBogus without naming GBogus.bad: $(head -3 <<<"$out")"; fi
# the documents: what they cite is there, what they quote is the source's
out=$(lake env lean CheckDocsGood.lean 2>&1) && grep -q "^formal docs: 2 names cited in 1 documents are the proof's, and 2 quoted declarations are its sources' text$" <<<"$out" \
    || bad "docs/good.md should pass the documents' check: $(head -3 <<<"$out")"
out=$(lake env lean CheckDocsExcept.lean 2>&1) || bad "a name listed after 'except' was refused: $(head -3 <<<"$out")"
if out=$(lake env lean CheckDocsName.lean 2>&1); then bad "docs/stale_name.md passed the documents' check"
else grep -q "stale_name.md:3: GPos.three" <<<"$out" || bad "stale_name.md was refused without naming GPos.three: $(head -3 <<<"$out")"; fi
if out=$(lake env lean CheckDocsQuote.lean 2>&1); then bad "docs/stale_quote.md passed the documents' check"
else grep -q "stale_quote.md:4: theorem two : 1 + 1 = 3" <<<"$out" || bad "stale_quote.md was refused without its quote: $(head -3 <<<"$out")"; fi
[ $fail -eq 0 ] || exit 1
echo "gate tests: the gate passes a clean library and refuses native_decide, a wrapped axiom list, sorry, an unimported file, a foreign import, an unsafe definition, an admitted body Lean dropped, and a library of forms that loads its program or admits a form; the replay refuses an unchecked declaration; the documents' check refuses a name and a quote the proof does not hold"
