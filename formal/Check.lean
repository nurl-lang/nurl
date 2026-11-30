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

-- Kernel-checked completeness: every intrinsic and read-only stub runtime function in C.Elab
-- has a row in B.summaryTable, and no row name is duplicated.
example :
    (C.Elab.intrinsicExact.all fun w =>
      B.summaryTable.any fun r => !r.isPrefix && C.Elab.bytesOf r.name == w) &&
    (C.Elab.intrinsicPrefix.all fun w =>
      B.summaryTable.any fun r => r.isPrefix && C.Elab.bytesOf r.name == w) &&
    (C.Elab.stubExtraNonThru.all fun w =>
      B.summaryTable.any fun r => !r.isPrefix && C.Elab.bytesOf r.name == w) &&
    ((B.summaryTable.map (·.name)).eraseDups.length == B.summaryTable.length) = true := by decide +kernel

-- ... and every `proved` row of `B.summaryTable` names a theorem of
-- `B/Summaries.lean` (which the gate above has checked, as it has every
-- other one): a theorem of Lean's library, or of another module, is no
-- refinement theorem of the row's.  A `model` row names the theorem about
-- its model the same way (AGORA-1072: what that theorem says is less than
-- a refinement, which is why the row is `model`).
open Lean Elab Command in
run_cmd do
  let env ← getEnv
  for r in B.summaryTable do
    if r.status == .proved || r.status == .model then
      let n := r.theoremName.toName
      let inSummaries := (env.getModuleIdxFor? n).any fun i => env.header.moduleNames[i.toNat]! == `B.Summaries
      match env.find? n with
      | some (.thmInfo ti) =>
        unless inSummaries do
          throwError "B.summaryTable: the row `{r.name}` names `{r.theoremName}`, which is no theorem of B/Summaries.lean"
        -- a `proved` row's theorem is about A2's step: its statement names `A2.Step`
        -- (a theorem about the model alone is a `model` row's, AGORA-1072)
        if r.status == .proved && !(ti.type.getUsedConstants.contains ``A2.Step) then
          throwError "B.summaryTable: the row `{r.name}` is `proved`, but `{r.theoremName}` does not state an A2 step (its statement does not name `A2.Step`): it is a `model` row"
      | _ => throwError "B.summaryTable: the row `{r.name}` names `{r.theoremName}`, which is no theorem"
