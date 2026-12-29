#!/bin/bash
# formal/check.sh — build the proof and check it is complete (AGORA-1070):
#   1. every module builds, without a warning;
#   2. the sources hold none of the words a proof must not need (a second
#      opinion: the gate below does not read text);
#   3. the kernel replays every module (`leanchecker`): nothing is in the
#      environment that the kernel did not check. It skips `unsafe` and
#      `partial` declarations, which the gate refuses the proof to have;
#   4. the gate (`Check.lean`, `Gate.lean`): every constant of the seven
#      libraries, and everything it reaches, rests on Lean's three standard
#      axioms only; every source file is imported; the proof imports only
#      itself; no name is declared twice, none `unsafe`, `partial` or
#      `opaque`; and what CLAIM.md, README.md, RULES.md, BLUEPRINT.md and the
#      change rows cite by name is in the proof, what they quote its text;
#      and a library summary's `proved` row holds a refinement of the form
#      it shows, by the theorem it names;
#   5. the gate's own tests (`gate_tests/run.sh`): it refuses what it must.
# The library `K` (AGORA-1407) holds second forms of definitions of the proof,
# for the kernel to run in a certificate's checks, each with a theorem that it
# is the first. A program writes them, `K/Pass.lean`, which imports Lean and is
# not of the proof. What it writes is held to 1-4 like the proof; the program
# itself is read for the ways there are past the kernel (2), and the replay
# (3) is what finds one if there is another.
# FORMAL_REPLAY=0 skips 3 and FORMAL_GATE_TESTS=0 skips 5, for a quick local
# run; CI runs all five.
set -euo pipefail
cd "$(dirname "$0")"
LIBS="A1 A2 A3 B C D F"
SRC=""
for l in $LIBS; do SRC="$SRC $l $l.lean"; done
SRC="$SRC K.lean $(ls K/*.lean | grep -vx 'K/Pass.lean' | tr '\n' ' ')"

# (A warning fails it: a name Lean has deprecated is one its next release may
# not have, and a build that always warns is one nobody reads. lake prints a
# module's warnings again when it takes the module from its cache.)
built="$(mktemp)"; trap 'rm -f "$built"' EXIT
lake build 2>&1 | tee "$built"
if grep -q '^warning: ' "$built"; then
  echo "error: the proof builds with warnings (above)" >&2; exit 1
fi

# 2. The word list. `sorry`, `admit` and `axiom` as before; what proves by
#    compiled code (`native_decide`, `decide +native`, and what feeds it:
#    `implemented_by`, `extern`); the kernel's check switched off; code the
#    kernel does not see (`unsafe`, `partial`, `opaque` declarations); and
#    any option but the few the proof sets. A build option could switch the
#    kernel's check off for every file, so the package sets none.
if grep -rnwE --include='*.lean' 'sorry|admit|axiom|native_decide|sorryAx|implemented_by|skipKernelTC' $SRC Check.lean; then
  echo "error: the proof is incomplete, adds an axiom, or trusts compiled code" >&2; exit 1
fi
if grep -rnE --include='*.lean' 'decide[[:space:]]*\+native|@\[[^]]*extern' $SRC Check.lean; then
  echo "error: the proof trusts compiled code" >&2; exit 1
fi
# (a first look, a line at a time; the gate asks the environment, which
# holds every such declaration however its source is laid out)
if grep -rnE --include='*.lean' '^[[:space:]]*((private|protected|public|noncomputable|meta)[[:space:]]+|@\[[^]]*\][[:space:]]*)*(unsafe|partial|opaque)([[:space:]]|$)' $SRC; then
  echo "error: the proof declares code the kernel does not check (unsafe, partial or opaque)" >&2; exit 1
fi
# (each occurrence by itself: an allowed option on a line excuses no other)
if grep -rnoE --include='*.lean' 'set_option[[:space:]]+[^[:space:]]+' $SRC Check.lean | grep -vE 'set_option[[:space:]]+(hygiene|maxHeartbeats|maxRecDepth|linter\.[A-Za-z.]+)$'; then
  echo "error: the proof sets an option outside the allowed few (hygiene, maxHeartbeats, maxRecDepth, linter.*)" >&2; exit 1
fi
# (the program that writes K's declarations: what could put one there that
# the kernel does not see, or let compiled code answer for it)
if grep -nE 'sorry|admit|axiom|native_decide|implemented_by|extern|skipKernelTC|[wW]ithoutChecking|addDeclCore|doCheck|setEnv|ofReduceBool|unsafe|opaque|evalDecl|evalExpr|\.importModules|Kernel\.Environment' K/Pass.lean; then
  echo "error: K/Pass.lean has a way past the kernel's check" >&2; exit 1
fi
if grep -nE 'Options|Args|skipKernelTC' lakefile.toml; then
  echo "error: formal/lakefile.toml passes options to Lean; the proof is built with none" >&2; exit 1
fi

# 3. The kernel replay.
if [ "${FORMAL_REPLAY:-1}" != 0 ]; then
  lake env sh -c 'command -v leanchecker' > /dev/null || {
    echo "error: leanchecker (the kernel replay that ships with Lean) is not on PATH beside lean" >&2; exit 1; }
  lake env leanchecker $LIBS K
  echo "formal: the kernel replayed the modules of $LIBS K"
fi

# 4. The gate. Its one line names the libraries it walked: all seven, or fail.
# (Lean's messages are shown whether it passes or fails: an error is the
# gate's answer, and the script would otherwise end on it without a word)
if out=$(lake env lean Check.lean 2>&1); then echo "$out"
else echo "$out"; echo "error: the gate (Check.lean) failed" >&2; exit 1; fi
if ! grep -qE '^formal gate: [0-9]+ constants of [0-9]+ modules of \[A1 A2 A3 B C D F\], and the [0-9]+ they reach, rest on \[[A-Za-z. ]*\] only$' <<<"$out"; then
  echo "error: the gate did not report on the seven libraries" >&2; exit 1
fi
if ! grep -qE '^formal forms: [0-9]+ constants of [0-9]+ modules of \[K\], and the [0-9]+ they reach, rest on \[[A-Za-z. ]*\] only$' <<<"$out"; then
  echo "error: the gate did not report on K, the forms a certificate's checks run on" >&2; exit 1
fi
if ! grep -qE "^formal docs: [0-9]+ names cited in [0-9]+ documents are the proof's, and [0-9]+ quoted declarations are its sources' text$" <<<"$out"; then
  echo "error: the documents' names and quotes were not checked" >&2; exit 1
fi
# (the library summaries' rows: a `proved` row holds a refinement of the
# form it shows, by the theorem it names; AGORA-1072)
if ! grep -qE '^formal summaries: [0-9]+ proved rows hold a refinement of the form they show, by the theorem they name; [0-9]+ model, [0-9]+ assumed$' <<<"$out"; then
  echo "error: the library summaries' rows were not checked" >&2; exit 1
fi

# 5. The gate's own tests.
if [ "${FORMAL_GATE_TESTS:-1}" != 0 ]; then
  gate_tests/run.sh
fi
echo "formal: the proofs of A1, A2, A3, B, C, D and F are complete"
