import Gate
import A1
import A2
import A3
import B
import C
import D
/-! Run by `check.sh`: what the proof rests on, asked of Lean itself
(AGORA-1070; `Gate.lean` says how).

Every constant of every module of the six libraries, and everything it
reaches, rests on `propext`, `Classical.choice` and `Quot.sound` only: no
admitted step, no proof by compiled code, no assumption of the proof's own
(`Gate.lean` names each). The command fails, naming the constants, otherwise. It also fails if a source file of the
libraries is imported by nothing (its proofs would not be checked), or if a
module of the proof imports anything but the proof (Lean's elaborator, say).

There is no list of theorems to keep here: a new theorem is checked because
it is in the environment, not because a line was added for it. -/
#formal_gate A1 A2 A3 B C D

/-! What the documents say of the proof is checked too. Every name they cite
with a library's prefix (`A2.memory_safe`) is a constant, a namespace or a
module of the proof, and every paragraph of a `lean` code block is text of
its sources: a theorem renamed, or a definition that gained an argument,
fails here until the document says so too. `rules` is the change rows
(`RULES.md`'s, one file a change). `B.bind` is a certificate's claim
(docs/dev/CERTIFICATE.md), not a name of the proof. -/
#formal_docs A1 A2 A3 B C D in "CLAIM.md" "README.md" "RULES.md" "BLUEPRINT.md" "rules" except B.bind

-- Kernel-checked completeness: every library call of C.Elab's subset (the runtime's read-only
-- calls among them, AGORA-1059) has a row in B.summaryTable of its kind (exact name or prefix),
-- and no name is listed twice, in the table or in C.Elab. The table has as many exact rows as
-- C.Elab has exact names, and as many prefix rows as it has prefixes: so every row names a
-- library call of the subset, and the table holds no stale row.
example :
    (let rows := B.summaryTable.map fun r => (r.isPrefix, C.Elab.bytesOf r.name)
     let ex := (rows.filter (!·.1)).map (·.2)
     let pre := (rows.filter (·.1)).map (·.2)
     C.Elab.intrinsicExact.all ex.contains && C.Elab.intrinsicPrefix.all pre.contains &&
     ex.length == C.Elab.intrinsicExact.length && pre.length == C.Elab.intrinsicPrefix.length &&
     C.Elab.intrinsicExact.eraseDups.length == C.Elab.intrinsicExact.length &&
     C.Elab.intrinsicPrefix.eraseDups.length == C.Elab.intrinsicPrefix.length &&
     (ex ++ pre).eraseDups.length == rows.length) = true := by
  decide +kernel

-- ... and every `proved` row of `B.summaryTable` names a theorem of
-- `B/Summaries.lean` (which the gate above has checked, as it has every
-- other one): a theorem of Lean's library, or of another module, is no
-- refinement theorem of the row's.
open Lean Elab Command in
run_cmd do
  let env ← getEnv
  for r in B.summaryTable do
    if r.status == .proved then
      let n := r.theoremName.toName
      let inSummaries := (env.getModuleIdxFor? n).any fun i => env.header.moduleNames[i.toNat]! == `B.Summaries
      match env.find? n with
      | some (.thmInfo _) =>
        unless inSummaries do
          throwError "B.summaryTable: the proved row `{r.name}` names `{r.theoremName}`, which is no theorem of B/Summaries.lean"
      | _ => throwError "B.summaryTable: the proved row `{r.name}` names `{r.theoremName}`, which is no theorem"
