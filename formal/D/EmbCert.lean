module

public import D.EmbDefs
import D.EmbCheck

@[expose] public section

/-!
# A function's embedding, as a certificate states it (AGORA-1127)

nurl-cert's `Drops.lean` states, for each validated function whose body
`SK.ofStmt` reads and that nurl-cert finds positions for, the premises
`D.Tie.stepsK_lowered` takes on the graph: the body sits in the extracted graph
read through its slot map (`EmbE`, decided by `embBE`), every slot that may
differ at the end is a register or off on the ideal side (`endB`), and the
journal is compared or no block registers anything (`J || noJpushB`). It also
states that the body ends at the end of a returning block (`retAtB`: one with
no successor, as `D.PathIn.ret` ends a path), so the walk it embeds in is a
whole run of the graph, not a prefix of one.

A function's record (`FnEmb`) carries what the extractor decides and the term
does not say: the drop flag per variable (`own`), the register an owned call
result is made on (`rv`), each call's registers (`regs`, read off the graph's
loads), the positions (`EAE`), the slots promised off at the entry (`z0`), the
end and the registers (`R`). One boolean checks it against the term's body and
graph `ix` (`FnEmb.ok`); `FnEmb.ok_sound` gives the body read off the term and
its embedding.

A certificate decides one `ok` per function with `decide +kernel` and states
`Holds` through `FnEmb.ok_sound`. A record's positions carry each promise as
masks (`SM`), which the check reads as they are; its entry's and end's sets it
writes as `ofMask` of a mask. Either is one numeral for Lean to read, not a list
of slots.

The definitions `ok` and `Holds` reach are in `D.EmbDefs`, which this module
imports publicly; the theorems `ok_sound` rests on are in `D.EmbCheck`, which it
imports privately. A certificate loads the definitions and not the theorems.
Its check builds `D.EmbDefs`, `D.EmbCheck` and what they import (`A2.Syntax`,
`D.Path`, `D.Drops`, `D.Rename`, `C.Dedup`), and none of the modules about A2's
steps and their lowering (`D.ShadowEmb`, `D.Shadow`, `D.Embed`, `D.CallStep`,
`D.HandOver`, `D.CallWhole`, `D.ForceFlag`, `D.TieReg`).
-/

namespace D.Tie

open A2

example : ofMask 0 = [] := by decide
example : ofMask 0x16 = [1, 2, 4] := by decide

/-- The variables whose drop flag is set: a variable owns exactly when it is
    listed. -/
def ownOf (l : List Var) : Var → Bool := fun x => l.contains x

/-- The register a call's owned result is made on, per result binding. -/
def rvOf (l : List (Var × Var)) : Var → Option Var := fun x => l.lookup x

/-- A call's registers, per result binding; none listed is none. -/
def regsOf (l : List (Var × List Var)) : Var → List Var := fun x => (l.lookup x).getD []

/-- Graph `i` of a certificate read through map `i`: the graph in the body's
    variables. No graph or no map is the empty graph, which embeds nothing. -/
def embCfg (cfgs : List D.FnCFG) (maps : List D.SlotMap) (i : Nat) : D.CFG :=
  match cfgs[i]?, maps[i]? with
  | some f, some m => f.cfg.ren m.φ
  | _, _ => []

/-- `C` is the end of a returning block of `cfg`: a block with no successor
    that returns, as `D.PathIn.ret` ends a path (one with successors returns
    nothing there, whatever its `isRet`). -/
def retAtB (cfg : D.CFG) (C : Nat × Nat) : Bool :=
  match cfg[C.1]? with
  | some b => b.succs.isEmpty && b.isRet && C.2 == b.ops.length
  | none => false

/-- `C` is the end of a block `D.PathIn.ret` ends a path in. -/
def RetAt (cfg : D.CFG) (C : Nat × Nat) : Prop :=
  ∃ b, cfg[C.1]? = some b ∧ b.succs = [] ∧ b.isRet = true ∧ C.2 = b.ops.length

theorem retAtB_sound {cfg : D.CFG} {C : Nat × Nat} (h : retAtB cfg C = true) :
    RetAt cfg C := by
  unfold retAtB at h
  split at h
  · rename_i b hb
    simp only [Bool.and_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    exact ⟨b, hb, h.1.1, h.1.2, h.2⟩
  · cases h

/-- What a certificate records of one function's embedding. -/
structure FnEmb where
  /-- the journal compared -/
  J : Bool
  own : List Var
  rv : List (Var × Var)
  regs : List (Var × List Var)
  /-- the moves allowed per walk and per shadow -/
  n : Nat
  e : EAE
  /-- the slots promised off at the entry -/
  z0 : List D.Slot
  C : Nat × Nat
  KC : SZ
  /-- the registers -/
  R : List D.Slot
deriving Repr

/-- The checks of one function, against the body `body` of its term and graph
    `ix`: the body is read (`SK.ofStmt`), embedded from the entry (`embBE`) to
    a returning block's end (`retAtB`), ends with every slot that may differ a
    register or off (`endB`), and the journal is compared or never
    registered. -/
def FnEmb.ok (E : FnEmb) (P : Prog) (cfgs : List D.FnCFG) (maps : List D.SlotMap) (ix : Nat)
    (body : Stmt) : Bool :=
  match SK.ofStmt (regsOf E.regs) body with
  | some s =>
    embBE E.J P (embCfg cfgs maps ix) (ownOf E.own) (rvOf E.rv) E.n s E.e (0, 0) ([], E.z0)
        E.C E.KC &&
      retAtB (embCfg cfgs maps ix) E.C && endB E.R E.KC &&
        (E.J || noJpushB (embCfg cfgs maps ix))
  | none => false

/-- What one function's record states: the body read off its term, which is
    that term with nothing in flight, embedded in graph `ix` from its entry to
    a returning block's end (the boolean `stepsK_lowered` takes, and the
    embedding it gives), its end and the journal as `stepsK_lowered` asks. -/
def FnEmb.Holds (E : FnEmb) (P : Prog) (cfgs : List D.FnCFG) (maps : List D.SlotMap) (ix : Nat)
    (body : Stmt) : Prop :=
  ∃ s, SK.ofStmt (regsOf E.regs) body = some s ∧ s.stmt = body ∧ s.noMid ∧
    embBE E.J P (embCfg cfgs maps ix) (ownOf E.own) (rvOf E.rv) E.n s E.e (0, 0) ([], E.z0)
      E.C E.KC = true ∧
    EmbE E.J P (embCfg cfgs maps ix) (ownOf E.own) (rvOf E.rv) [] s (0, 0) ([], E.z0) E.C E.KC ∧
    RetAt (embCfg cfgs maps ix) E.C ∧ endB E.R E.KC = true ∧
    (E.J || noJpushB (embCfg cfgs maps ix)) = true

/-- **The record's check is sound.** -/
theorem FnEmb.ok_sound {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {body : Stmt} (h : E.ok P cfgs maps ix body = true) :
    E.Holds P cfgs maps ix body := by
  unfold FnEmb.ok at h
  split at h
  · rename_i s hs
    simp only [Bool.and_eq_true] at h
    obtain ⟨⟨⟨he, hret⟩, hend⟩, hJ⟩ := h
    obtain ⟨hst, hmid⟩ := SK.ofStmt_sound hs
    exact ⟨s, hs, hst, hmid, he, embBE_sound he, retAtB_sound hret, hend, hJ⟩
  · cases h

/-! ## Checks -/

/-- A whole function as nurl-cert emits it: `{ let x = 0; r = x; ^ }` on a
    graph of one block with no operation, through a map with no slot. The
    binding's `put` runs on the ideal side only, so `1` may differ from there
    on, its flag off; the exit leaves its scope, whose `drop` finds the flag
    off and needs no emitted operation. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.expr (.lit 0)) (.seq (.assign 2 (.var 1)) (.exit 0)))) = true := by
  decide

/-- The same record on a block that loops back to itself is refused: its
    `isRet` is set, but a block with a successor ends no returning path
    (`D.PathIn.ret`). -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [0], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.expr (.lit 0)) (.seq (.assign 2 (.var 1)) (.exit 0)))) = false := by
  decide

/-- The same record with the end placed past the block's last operation is
    refused: no walk reaches it. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 1), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.expr (.lit 0)) (.seq (.assign 2 (.var 1)) (.exit 0)))) = false := by
  decide

/-- A binding to a view of a vector's elements (`slice_from_vec`): `{ v = s[..];
    r = 0; ^ }`. Like an expression's, it owns nothing and has no emitted
    operation; its `put` runs on the ideal side only. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.view 0) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) = true := by
  decide

/-- A binding to an element of a view (`.sat`) is a lent binding too
    (AGORA-1130): the same record is accepted. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.sat 0 (.lit 0)) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) =
      true := by
  decide

/-- An element popped (`.pop`) moves out: a form `SK.ofStmt` does not read,
    so the same record is refused. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.pop 0) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) =
      false := by
  decide

/-- The view's record with its binding placed past the block's last
    operation is refused: no walk reaches it. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 1) (2, 2)
        (.scope (0, 1) (2, 2) []
          (.seq (0, 1) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (.block (.letv 1 (.view 0) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) = false := by
  decide

end D.Tie
