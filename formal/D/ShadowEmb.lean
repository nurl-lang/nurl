module

public import D.Shadow
public import D.Embed
public import D.Rename
public import D.EmbDefs
public import D.EmbCheck

@[expose] public section

/-!
# The emitted shapes inside the extracted graph (AGORA-1130, step 2c-iv)

`Emb` (D/Embed.lean) places the ideal lowering's chunks in the graph, which the
emitted graph does not have. `EmbE` places the emitted ones: each binding's,
scope end's and call's operations are the emitted operations `q` along a walk
of the graph, and they shadow the ideal chunk (`ShRun`, the run-level reading
of `Shadow`) from what the position before promises to what the position
after does. A position promises (`SZ`) the slots that may differ and the slots
whose flag is off on the ideal side. A loop's head makes its own promise,
which the position it is entered from keeps and each round returns to; a
branch's arms promise the same at the join, an empty one by giving up
promises (`EmbE.skip`).

`ShRun` composes (`ShRun.append`) and weakens at both ends (`ShRun.weaken`),
so `EmbE.sound`: every lowering of the body (`LowK`, the ideal chunks in the
run's order) has a walk of the graph from where the body starts to where it
ends whose operations shadow it. `embBE` checks an embedding by evaluation:
each chunk's emitted operations along a walk (`wk`) and its shadow
(`shadowB`), promising at its end at least what the next position does
(`SZ.le`, `embBE_sound`). It carries each promise as masks (`SM`): the kernel
tests a bit of a number in one step, where it finds a slot in a list by walking
it. `shadowM` is `shadowB` on masks (`shadowM_toMask`).

`stepsK_emb` reaches `stepsK_emitted`'s conclusion through `ShRun`, not
through its obligation `hem` (an indexed `Shadow`): with such an embedding
from the graph's entry (no slot differing there, any slots promised off, as
every flag starts off), the checker's verdict on every path from the entry
(`hchk`), every slot that may differ at the end a register or off on the
ideal side (`hKC`, which `embBE` does not check: it takes no register set),
and the journal compared or never registered (`hJ`), a whole run of the
body ends related to an execution of the emitted graph once its registers
are cleared and its dead slots wiped.

A scope end where the slot was handed on has no emitted operation: the move
cleared the slot's flag on the ideal side, the positions up to the scope end
promise it off, and the ideal `drop` there changes nothing (`Shadow.gone`).
A scope end without a `drop` where the flag may be set is refused.
-/

namespace D.Tie

open A2 A3

/-! ## The embedding of the emitted chunks

`ShRun` and its laws (`ShRun.weaken`, `ShRun.append`) are in D/EmbCheck.lean,
with the check of positions (`embBE_sound`), which a certificate's check
needs without the rest of this file. -/

/-! ## Where an exit lands

An exit leaves the blocks around it up to its target and the scopes inside
them. `XS` is the blocks around a point, innermost first: each block's end
(where an exit of it lands), what that position promises, and the scopes
opened inside the block so far, innermost first. An exit that leaves `n`
blocks besides the innermost runs the ideal ends of every scope it leaves
(`exitOps`), and lands at the `n`-th block's end (`tgt`). -/


theorem tgt_push {x : Var} {Γ : XS} {n : Nat} : tgt (XS.push x Γ) n = tgt Γ n := by
  cases Γ with
  | nil => rfl
  | cons t ts => cases n <;> rfl

/-- A scope opened inside the innermost block is left first. -/
theorem exitOps_push {own : Var → Bool} {x : Var} {Γ : XS} {n : Nat} {T : (Nat × Nat) × SZ}
    (h : tgt Γ n = some T) : exitOps own (XS.push x Γ) n = endOps own x ++ exitOps own Γ n := by
  cases Γ with
  | nil => simp [tgt] at h
  | cons t ts => cases n <;> simp [XS.push, exitOps, List.append_assoc]


/-- **A body that cannot end normally has no way through it that does.** -/
theorem LowK.ne_none_of_noNormal {P : Prog} {own : Var → Bool} {rv : Var → Option Var}
    {s : SK} {o : Ends} {p : List D.JOp} (hl : LowK P own rv s o p) :
    s.noNormal = true → o ≠ .fin := by
  induction hl with
  | seq _ _ iha ihb =>
    intro h
    rcases Bool.or_eq_true_iff.mp h with h | h
    · exact absurd rfl (iha h)
    · exact ihb h
  | letNew _ ih => exact ih
  | letUndef _ ih => exact ih
  | letExpr _ ih => exact ih
  | letLend _ ih => exact ih
  | letMake _ ih => exact ih
  | letChanNew _ ih => exact ih
  | letChanSend _ ih => exact ih
  | letChanRecv _ ih => exact ih
  | letChanClose _ ih => exact ih
  | letdMake _ ih => exact ih
  | letdVar _ ih => exact ih
  | scopeD _ _ ih => exact ih
  | letVar _ _ ih => exact ih
  | letVarB _ _ ih => exact ih
  | scope _ _ _ ih => exact ih
  | scopeB _ _ _ ih => exact ih
  | iteT _ _ ih => intro h; exact ih (Bool.and_eq_true_iff.mp h).1
  | iteF _ _ ih => intro h; exact ih (Bool.and_eq_true_iff.mp h).2
  | letcall _ _ ih => exact ih
  | callc _ _ ih => exact ih
  | loopRound _ _ _ ih => exact ih
  | seqX | whileX | blockX | exit | loopX | seqS | whileS | blockS | loopS | scopeS | scopeDS | rbindS => intro _; simp
  | stopLetNew | stopLetUndef | stopLetExpr | stopLetLend | stopLetMake
    | stopLetVar | stopIte | stopWhile | stopLoop | stopLetcall | stopCallc
    | stopExit | stopPanic | stopAssignExpr | stopAssignVar | stopPush
    | stopFree | stopEdit | stopLetChanNew | stopLetChanSend | stopLetChanRecv
    | stopLetChanClose | stopLetdMake | stopLetdVar => intro _; simp
  | _ => intro h; cases h


/-- Where a way through a body placed from `A` to `C` inside the blocks `Γ`
    goes: one that ends normally has a walk to `C` shadowing it; one that
    takes an exit leaving `n` blocks has a walk to the exit's target
    shadowing it followed by the ends of the scopes it leaves outside the
    body; one that stops, a walk to where it stopped shadowing it. -/
def EOut (J : Bool) (cfg : D.CFG) (own : Var → Bool) (Γ : XS) (A : Nat × Nat) (KA : SZ)
    (C : Nat × Nat) (KC : SZ) : Ends → List D.JOp → Prop
  | .fin, p => ∃ C' q, AtEq cfg C C' ∧ Walk cfg A q C' ∧ ShRun J KA p q KC
  | .ex n, p => ∃ T T' KT q, tgt Γ n = some (T, KT) ∧ AtEq cfg T T' ∧ Walk cfg A q T' ∧
      ShRun J KA (p ++ exitOps own Γ n) q KT
  | .stop, p => ∃ B KB q, Walk cfg A q B ∧ ShRun J KA p q KB

/-- A chunk in front of a way. -/
theorem EOut.pre {J : Bool} {cfg : D.CFG} {own : Var → Bool} {Γ : XS} {A B C : Nat × Nat}
    {KA KB KC : SZ} {o : Ends} {p1 p2 q1 : List D.JOp}
    (h : EOut J cfg own Γ B KB C KC o p2) (hw : Walk cfg A q1 B) (hs : ShRun J KA p1 q1 KB) :
    EOut J cfg own Γ A KA C KC o (p1 ++ p2) := by
  cases o with
  | fin =>
    obtain ⟨C', q2, hc, w2, s2⟩ := h
    exact ⟨C', q1 ++ q2, hc, hw.trans w2, hs.append s2⟩
  | ex n =>
    obtain ⟨T, T', KT, q2, ht, hT, w2, s2⟩ := h
    exact ⟨T, T', KT, q1 ++ q2, ht, hT, hw.trans w2,
      by simpa [List.append_assoc] using hs.append s2⟩
  | stop =>
    obtain ⟨B', KB', q2, w2, s2⟩ := h
    exact ⟨B', KB', q1 ++ q2, hw.trans w2, hs.append s2⟩

/-- A way from a point the body ends at alike: the same operations run on
    from there (`Walk.atEq`) to points its ends are alike to. -/
theorem EOut.move {J : Bool} {cfg : D.CFG} {own : Var → Bool} {Γ : XS} {B B' C : Nat × Nat}
    {KB KC : SZ} {o : Ends} {p : List D.JOp}
    (h : EOut J cfg own Γ B KB C KC o p) (hB : AtEq cfg B B') : EOut J cfg own Γ B' KB C KC o p := by
  cases o with
  | fin =>
    obtain ⟨C', q, hc, w, sh⟩ := h
    obtain ⟨C'', w', hc'⟩ := w.atEq hB
    exact ⟨C'', q, hc.trans hc', w', sh⟩
  | ex n =>
    obtain ⟨T, T', KT, q, ht, hT, w, sh⟩ := h
    obtain ⟨T'', w', hT'⟩ := w.atEq hB
    exact ⟨T, T'', KT, q, ht, hT.trans hT', w', sh⟩
  | stop =>
    obtain ⟨D', KD, q, w, sh⟩ := h
    obtain ⟨D'', w', -⟩ := w.atEq hB
    exact ⟨D'', KD, q, w', sh⟩

/-- A way that stopped before it did anything. -/
theorem EOut.here {J : Bool} {cfg : D.CFG} {own : Var → Bool} {Γ : XS} {A C : Nat × Nat}
    {KA KC : SZ} : EOut J cfg own Γ A KA C KC .stop [] :=
  ⟨A, KA, [], .refl, ShRun.nil _ _⟩

/-- A walk on from a point the body ends at alike. -/
theorem Walk.atEq_of {cfg : D.CFG} {B B' C : Nat × Nat} {q : List D.JOp} (hw : Walk cfg B q C)
    (hB : AtEq cfg B B') : ∃ C', Walk cfg B' q C' ∧ AtEq cfg C C' := hw.atEq hB

/-- **The emitted embedding is sound**, for every way: one that ends normally
    has a walk of the graph from where the body starts to where it ends whose
    operations shadow it; one that takes an exit, a walk to the exit's
    target; one that stops, a walk to where it stopped. -/
theorem EmbE.sound_out {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {s : SK} {o : Ends} {p : List D.JOp} (hl : LowK P own rv s o p) :
    ∀ {Γ : XS} {A C : Nat × Nat} {KA KC : SZ}, EmbE J P cfg own rv Γ s A KA C KC →
      EOut J cfg own Γ A KA C KC o p := by
  induction hl with
  | stopLetNew | stopLetUndef | stopLetExpr | stopLetLend | stopLetMake
    | stopLetVar | stopIte | stopWhile | stopLoop | stopLetcall | stopCallc
    | stopExit | stopPanic | stopAssignExpr | stopAssignVar | stopPush
    | stopFree | stopEdit | stopLetChanNew | stopLetChanSend | stopLetChanRecv
    | stopLetChanClose | stopLetdMake | stopLetdVar =>
    intro Γ A C KA KC he; exact .here
  | seqS _ iha =>
    intro Γ A C KA KC he; cases he with
    | seq h1 _ => have h := iha h1; exact h
  | scopeS _ ih =>
    intro Γ A C KA KC he; cases he with
    | scope h1 _ _ => have h := ih h1; exact h
    | scopeX _ h1 => have h := ih h1; exact h
  | scopeDS _ ih =>
    intro Γ A C KA KC he; cases he with
    | scopeD h1 _ _ => have h := ih h1; exact h
    | scopeDX _ h1 => have h := ih h1; exact h
  | rbindS _ ih =>
    intro Γ A C KA KC he; cases he with
    | rbind h1 _ _ => have h := ih h1; exact h
  | whileS _ ihs =>
    intro Γ A C KA KC he
    cases he with
    | «while» hle w1 hs _ =>
      have h1 := ihs hs
      have := h1.pre w1 ((ShRun.nil _ _).weaken hle (SZ.le_refl _))
      simp only [List.nil_append] at this
      exact this
  | loopS _ ihs =>
    intro Γ A C KA KC he
    cases he with
    | loop hle w1 hs =>
      have h1 := ihs hs
      have := h1.pre w1 ((ShRun.nil _ _).weaken hle (SZ.le_refl _))
      simp only [List.nil_append] at this
      exact this
  | blockS _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 => have h := ih h1; exact h
  | skip =>
    intro Γ A C KA KC he
    cases he with
    | skip hle => exact ⟨_, [], .refl _ _, .refl, (ShRun.nil _ _).weaken (SZ.le_refl _) hle⟩
  | seq _ _ iha ihb =>
    intro Γ A C KA KC he; cases he with
    | seq h1 h2 =>
      obtain ⟨B', q1, hb, w1, s1⟩ := iha h1
      exact ((ihb h2).move hb).pre w1 s1
  | seqX _ iha =>
    intro Γ A C KA KC he; cases he with
    | seq h1 _ => have h := iha h1; exact h
  | letNew _ ih =>
    intro Γ A C KA KC he; cases he with
    | letNew hw hs h2 => simpa using (ih h2).pre hw hs
  | letUndef _ ih =>
    intro Γ A C KA KC he; cases he with
    | letUndef hw hs h2 => simpa using (ih h2).pre hw hs
  | letExpr _ ih =>
    intro Γ A C KA KC he; cases he with
    | letExpr hw hs h2 => simpa using (ih h2).pre hw hs
  | letLend _ ih =>
    intro Γ A C KA KC he; cases he with
    | letLend hw hs h2 => simpa using (ih h2).pre hw hs
  | letMake _ ih =>
    intro Γ A C KA KC he; cases he with
    | letMake hw hs h2 => simpa using (ih h2).pre hw hs
  | letChanNew _ ih =>
    intro Γ A C KA KC he; cases he with
    | letChanNew hw hs h2 => simpa using (ih h2).pre hw hs
  | chanNewMid _ _ => intro Γ A C KA KC he; cases he
  | letChanSend _ ih =>
    intro Γ A C KA KC he; cases he with
    | letChanSend hw hs h2 => simpa using (ih h2).pre hw hs
  | letChanRecv _ ih =>
    intro Γ A C KA KC he; cases he with
    | letChanRecv hw hs h2 => simpa using (ih h2).pre hw hs
  | letChanClose _ ih =>
    intro Γ A C KA KC he; cases he with
    | letChanClose hw hs h2 => simpa using (ih h2).pre hw hs
  | letdMake _ ih =>
    intro Γ A C KA KC he; cases he with
    | letdMake hw hs h2 => simpa using (ih h2).pre hw hs
  | letdVar _ ih =>
    intro Γ A C KA KC he; cases he with
    | letdVar hw hs h2 => simpa using (ih h2).pre hw hs
  | @scopeD x _ b o p hstop hb ih =>
    intro Γ A C KA KC he
    cases o with
    | fin =>
      cases he with
      | scopeD h1 hw hs =>
        obtain ⟨B', q1, hB, w1, s1⟩ := ih h1
        obtain ⟨C', w2, hC⟩ := hw.atEq hB
        exact ⟨C', _, hC, w1.trans w2, s1.append hs⟩
      | scopeDX hn _ => exact absurd rfl (hb.ne_none_of_noNormal hn)
    | ex n =>
      obtain ⟨B, KB, h1⟩ : ∃ B KB, EmbE J P cfg own rv (XS.push x Γ) b A KA B KB := by
        cases he with
        | scopeD h1 _ _ => exact ⟨_, _, h1⟩
        | scopeDX _ h1 => exact ⟨_, _, h1⟩
      obtain ⟨T, T', KT, q1, ht, hT, w1, s1⟩ := ih h1
      rw [tgt_push] at ht
      rw [exitOps_push ht] at s1
      exact ⟨T, T', KT, q1, ht, hT, w1, by simpa only [List.append_assoc] using s1⟩
    | stop => exact absurd rfl hstop
  | dtorEnd => intro Γ A C KA KC he; cases he
  | letVar ho _ ih =>
    intro Γ A C KA KC he; cases he with
    | letVar hw hs h2 =>
      simp only [varOps, ho, ite_true] at hs
      simpa using (ih h2).pre hw hs
  | letVarB ho _ ih =>
    intro Γ A C KA KC he; cases he with
    | letVar hw hs h2 =>
      simp only [varOps, ho, Bool.false_eq_true, ite_false] at hs
      simpa using (ih h2).pre hw hs
  | @scope x b o p ho hstop hb ih =>
    intro Γ A C KA KC he
    cases o with
    | fin =>
      cases he with
      | scope h1 hw hs =>
        simp only [endOps, ho, ite_true] at hs
        obtain ⟨B', q1, hB, w1, s1⟩ := ih h1
        obtain ⟨C', w2, hC⟩ := hw.atEq hB
        exact ⟨C', _, hC, w1.trans w2, s1.append hs⟩
      | scopeX hn _ => exact absurd rfl (hb.ne_none_of_noNormal hn)
    | ex n =>
      obtain ⟨B, KB, h1⟩ : ∃ B KB, EmbE J P cfg own rv (XS.push x Γ) b A KA B KB := by
        cases he with
        | scope h1 _ _ => exact ⟨_, _, h1⟩
        | scopeX _ h1 => exact ⟨_, _, h1⟩
      obtain ⟨T, T', KT, q1, ht, hT, w1, s1⟩ := ih h1
      rw [tgt_push] at ht
      rw [exitOps_push ht] at s1
      exact ⟨T, T', KT, q1, ht, hT, w1, by
        simpa only [endOps, ho, ite_true, List.append_assoc] using s1⟩
    | stop => exact absurd rfl hstop
  | @scopeB x b o p ho hstop hb ih =>
    intro Γ A C KA KC he
    cases o with
    | fin =>
      cases he with
      | scope h1 hw hs =>
        simp only [endOps, ho, Bool.false_eq_true, ite_false] at hs
        obtain ⟨B', q1, hB, w1, s1⟩ := ih h1
        obtain ⟨C', w2, hC⟩ := hw.atEq hB
        exact ⟨C', _, hC, w1.trans w2, s1.append hs⟩
      | scopeX hn _ => exact absurd rfl (hb.ne_none_of_noNormal hn)
    | ex n =>
      obtain ⟨B, KB, h1⟩ : ∃ B KB, EmbE J P cfg own rv (XS.push x Γ) b A KA B KB := by
        cases he with
        | scope h1 _ _ => exact ⟨_, _, h1⟩
        | scopeX _ h1 => exact ⟨_, _, h1⟩
      obtain ⟨T, T', KT, q1, ht, hT, w1, s1⟩ := ih h1
      rw [tgt_push] at ht
      rw [exitOps_push ht] at s1
      exact ⟨T, T', KT, q1, ht, hT, w1, by
        simpa only [endOps, ho, Bool.false_eq_true, ite_false, List.append_assoc] using s1⟩
    | stop => exact absurd rfl hstop
  | rbind ho _ ih =>
    intro Γ A C KA KC he; cases he with
    | rbind h1 hw hs =>
      simp only [endOps, ho, Bool.false_eq_true, ite_false] at hs
      obtain ⟨B', q1, hB, w1, s1⟩ := ih h1
      obtain ⟨C', w2, hC⟩ := hw.atEq hB
      exact ⟨C', _, hC, w1.trans w2, s1.append hs⟩
  | iteT hc _ ih =>
    intro Γ A C KA KC he; cases he with
    | ite w1 h1 _ _ => simpa using (ih h1).pre w1 (ShRun.nil _ _)
    | iteP h1 => exact ih h1
    | iteL _ h1 => exact ih h1
    | iteL0 _ => simp [Expr.mayT] at hc
  | iteF hc hb ih =>
    intro Γ A C KA KC he; cases he with
    | ite _ _ w2 h2 => simpa using (ih h2).pre w2 (ShRun.nil _ _)
    | iteP _ => cases hb; exact .here
    | iteL hn _ => exact absurd (by simpa [Expr.mayF] using hc) hn
    | iteL0 h1 => exact ih h1
  | whileExit =>
    intro Γ A C KA KC he; cases he with
    | «while» hle _ _ w2 => exact ⟨C, [], .refl _ _, w2, (ShRun.nil _ _).weaken hle (SZ.le_refl _)⟩
  | whileRound _ _ ihs ihw =>
    intro Γ A C KA KC he
    cases he with
    | «while» hle w1 hs w2 =>
      obtain ⟨A', q1, hA, wq1, s1⟩ := ihs hs
      have h2 := (ihw (.while (SZ.le_refl _) w1 hs w2)).move hA
      have := (h2.pre (w1.trans wq1) (s1 : ShRun J _ _ _ _)).pre (Walk.refl)
        ((ShRun.nil _ _).weaken hle (SZ.le_refl _))
      simpa using this
  | whileX _ ihs =>
    intro Γ A C KA KC he
    cases he with
    | «while» hle w1 hs _ =>
      have h1 := ihs hs
      have := h1.pre w1 ((ShRun.nil _ _).weaken hle (SZ.le_refl _))
      simp only [List.nil_append] at this
      exact this
  | loopRound _ _ ihs ihl =>
    intro Γ A C KA KC he
    cases he with
    | loop hle w1 hs =>
      obtain ⟨A', q1, hA, wq1, s1⟩ := ihs hs
      have h2 := (ihl (.loop (C := C) (KC := KC) (SZ.le_refl _) w1 hs)).move hA
      have := (h2.pre (w1.trans wq1) (s1 : ShRun J _ _ _ _)).pre (Walk.refl)
        ((ShRun.nil _ _).weaken hle (SZ.le_refl _))
      simpa using this
  | loopX _ ihs =>
    intro Γ A C KA KC he
    cases he with
    | loop hle w1 hs =>
      have h1 := ihs hs
      have := h1.pre w1 ((ShRun.nil _ _).weaken hle (SZ.le_refl _))
      simp only [List.nil_append] at this
      exact this
  | letcall hf _ ih =>
    intro Γ A C KA KC he; cases he with
    | letcall hf' hw hs h2 =>
      rw [hf] at hf'; cases hf'
      have := (ih h2).pre hw hs
      simpa [callOps, List.append_assoc] using this
  | callc hσ _ ih =>
    intro Γ A C KA KC he; cases he with
    | callc hσ' hw hs h2 =>
      rw [hσ] at hσ'; cases hσ'
      have := (ih h2).pre hw hs
      simpa [callcOps, callOps, List.append_assoc] using this
  | wrapEnd _ _ => intro Γ A C KA KC he; cases he
  | mid _ _ => intro Γ A C KA KC he; cases he
  | dtor _ _ => intro Γ A C KA KC he; cases he
  | block _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 => have h := ih h1; exact h
  | blockX0 _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 =>
      obtain ⟨T, T', KT, q, ht, hT, w, s⟩ := ih h1
      simp only [tgt, List.getElem?_cons_zero, Option.map_some, Option.some.injEq,
        Prod.mk.injEq] at ht
      obtain ⟨rfl, rfl⟩ := ht
      exact ⟨T', q, hT, w, by simpa [exitOps] using s⟩
  | blockX _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 =>
      obtain ⟨T, T', KT, q, ht, hT, w, s⟩ := ih h1
      exact ⟨T, T', KT, q, by simpa [tgt] using ht, hT, w, by simpa [exitOps] using s⟩
  | exit =>
    intro Γ A C KA KC he; cases he with
    | exit ht hT hw hs => exact ⟨_, _, _, _, ht, hT, hw, by simpa using hs⟩
  | assignExpr =>
    intro Γ A C KA KC he; cases he with
    | assignExpr hw hs => exact ⟨C, _, .refl _ _, hw, hs⟩
  | assignVar ho =>
    intro Γ A C KA KC he; cases he with
    | assignVar hw hs =>
      simp only [asgOps, ho, ite_true] at hs
      exact ⟨C, _, .refl _ _, hw, hs⟩
  | assignVarB ho =>
    intro Γ A C KA KC he; cases he with
    | assignVar hw hs =>
      simp only [asgOps, ho, Bool.false_eq_true, ite_false] at hs
      exact ⟨C, _, .refl _ _, hw, hs⟩
  | push =>
    intro Γ A C KA KC he; cases he with
    | push hw hs => exact ⟨C, _, .refl _ _, hw, hs⟩
  | free _ =>
    intro Γ A C KA KC he; cases he with
    | free hw hs => exact ⟨C, _, .refl _ _, hw, hs⟩
  | edit =>
    intro Γ A C KA KC he; cases he with
    | edit hw hs => exact ⟨C, _, .refl _ _, hw, hs⟩

/-- **The emitted embedding is sound**: every lowering of the body that ends
    normally has a walk of the graph, from where the body starts to a point
    it ends at alike to where it ends, whose operations shadow it. -/
theorem EmbE.sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {s : SK} {p : List D.JOp} (hl : LowK P own rv s .fin p) :
    ∀ {Γ : XS} {A C : Nat × Nat} {KA KC : SZ}, EmbE J P cfg own rv Γ s A KA C KC →
      ∃ C' q, AtEq cfg C C' ∧ Walk cfg A q C' ∧ ShRun J KA p q KC :=
  fun he => EmbE.sound_out hl he

/-! ## The whole run, from the embedding -/

/-- `frameRelR_shadow`, from a run-level shadow. -/
theorem frameRelR_shRun {J : Bool} {S R Z0 : List D.Slot} {K' : SZ} {m : A2.Mem}
    {p q : List D.JOp} {a b a' b' : D.JState} {ownMap : Nat → List Nat}
    (hs : ShRun J ([], Z0) p q K') (hK' : ∀ x ∈ K'.1, x ∈ R ∨ x ∈ K'.2) (hvm : ValsMade b)
    (h : Ag J [] a b) (hz : Off Z0 a) (hj : J = true ∨ (b.jr = [] ∧ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f))
    (ha : runJOps p a = some a') (hb : runJOps q b = some b') (hf : D.runJCPreF q b = true)
    (hr : FrameRelR S R m a' ownMap) :
    FrameRelR S R m (regsOff R (wipeSt (dead R K'.1) b')) ownMap :=
  have hab := hs _ _ _ _ h hz ha hb hf
  frameRelR_end hK' hab.1 hab.2 (hj.imp id (fun hj => runJOps_jr_nil hj.2 hj.1 hb))
    (runJOps_valsMade hvm hb) hr

/-- **A whole run of the body, on the emitted graph, from the embedding.** The
    graph's entry block is `0`; the body is embedded from its start, with no
    slot differing there and any slots promised off (every flag starts off),
    to some position where a slot that may differ is
    a register or has its flag off on the ideal side; the journal is compared
    (`J`), or the emitted graph registers nothing. Then a run of the body to
    `skip`, from a frame related to the graph's entry state, ends related to
    an execution of the emitted graph once its registers are cleared and its
    dead slots (none of them a register) wiped. -/
theorem stepsK_emb {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {cfg : D.CFG} {b0 : D.Block} (hb0 : cfg[0]? = some b0)
    (hchk : ∀ ops, D.PathPre cfg 0 ops → D.runJCPreF ops D.JState.init = true)
    {J : Bool} {s : SK} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ}
    (he : EmbE J P cfg own rv [] s (0, 0) ([], Z0) C KC) (hKC : ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2)
    (hJ : J = true ∨ ∀ ops, D.PathPre cfg 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m D.JState.init ownMap) :
    ∃ q b' ownMap' Dd, D.PathPre cfg 0 q ∧ runJOps q D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨p, a', ow', hlow, hpa, hra, -⟩ :=
    stepsK_low hP hrv I hI hstep hpres hrun s rfl hIs hwf hcl hS hr
  obtain ⟨_, q, _, hw, hsh⟩ := EmbE.sound hlow he
  have hpq : D.PathPre cfg 0 q := hw.toPathPre hb0
  obtain ⟨b', hqb⟩ := runJOps_of_runJCPreF (hchk q hpq)
  exact ⟨q, b', ow', dead R KC.1, hpq, hqb,
    fun d hd => by simpa using (List.mem_filter.mp hd).2,
    frameRelR_shRun hsh hKC valsMade_init (Ag.refl J [] _) (fun _ _ => rfl)
      (hJ.imp id (fun h => ⟨rfl, h q hpq⟩)) hpa hqb (hchk q hpq) hra⟩

/-- **A whole run of the body, from where its parameters have arrived.**
    `stepsK_emb` for a body embedded from `A`, which a walk from the entry
    reaches running `pre` (a function's graph opens with its parameters'
    arrival: an `in` one's borrow `lent p`, a `sink` one's value made in its
    register and moved in, `new r; copy p r; off r`). Both runs start at the
    state `pre` leaves, `st0`, which the frame is related to, with the slots
    `Z0` off there; the execution found is `pre` and then the body's.
    The frame is related to an ideal start `a0` that agrees with `st0`
    (`Ag J []`): where the journal is not compared, `a0` may register
    what the arrival owns (a `sink` parameter) while the emitted run, which
    registers nothing, does not. -/
theorem stepsK_emb_at {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {cfg : D.CFG} {b0 : D.Block} (hb0 : cfg[0]? = some b0)
    (hchk : ∀ ops, D.PathPre cfg 0 ops → D.runJCPreF ops D.JState.init = true)
    {pre : List D.JOp} {A : Nat × Nat} {st0 : D.JState} (hpre : Walk cfg (0, 0) pre A)
    (hst0 : runJOps pre D.JState.init = some st0)
    {J : Bool} {s : SK} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ} (hoff : Off Z0 st0)
    (he : EmbE J P cfg own rv [] s A ([], Z0) C KC) (hKC : ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2)
    (hJ : J = true ∨ ∀ ops, D.PathPre cfg 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {a0 : D.JState} (hag : Ag J [] a0 st0)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m a0 ownMap) :
    ∃ q b' ownMap' Dd, D.PathPre cfg 0 (pre ++ q) ∧ runJOps (pre ++ q) D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨p, a', ow', hlow, hpa, hra, -⟩ :=
    stepsK_low hP hrv I hI hstep hpres hrun s rfl hIs hwf hcl hS hr
  obtain ⟨_, q, _, hw, hsh⟩ := EmbE.sound hlow he
  have hpq : D.PathPre cfg 0 (pre ++ q) := (hpre.trans hw).toPathPre hb0
  obtain ⟨b', hqb⟩ := runJOps_of_runJCPreF (hchk _ hpq)
  obtain ⟨s1, h1, hq⟩ := runJOps_append_some.mp hqb
  have h1' : s1 = st0 := by rw [hst0] at h1; exact (Option.some.inj h1).symm
  rw [h1'] at hq
  have hf := (runJCPreF_append (hchk _ hpq) hst0).2
  have hj : J = true ∨ (st0.jr = [] ∧ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f) :=
    hJ.imp id (fun h => ⟨runJOps_jr_nil (fun o ho => h _ hpq o (List.mem_append_left _ ho)) rfl hst0,
      fun o ho => h _ hpq o (List.mem_append_right _ ho)⟩)
  exact ⟨q, b', ow', dead R KC.1, hpq, hqb,
    fun d hd => by simpa using (List.mem_filter.mp hd).2,
    frameRelR_shRun hsh hKC (runJOps_valsMade valsMade_init hst0) hag
      (fun x hx => (hag.flg x (List.not_mem_nil)).trans (hoff x hx)) hj hpa hq hf hra⟩

/-! ## One check for a function

What a certificate decides for one function: the graph checker's verdict
(`checkCFG`), the positions (`embBE`, from the entry with no slot differing
and any slots promised off), the end (`endB`) and, where the
journal is not compared, that no block registers anything (`noJpushB`).
`stepsK_cert` takes these four booleans and nothing else about the graph. -/


theorem endB_sound {R : List D.Slot} {KC : SZ} (h : endB R KC = true) :
    ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2 := by
  intro x hx
  have := List.all_eq_true.mp h x hx
  simpa [Bool.or_eq_true, List.contains_iff_mem] using this


theorem noJpushB_sound {cfg : D.CFG} (h : noJpushB cfg = true) :
    ∀ i ops, D.PathPre cfg i ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f := by
  have hb : ∀ (i : Nat) (blk : D.Block), cfg[i]? = some blk → ∀ o ∈ blk.ops, ∀ s f, o ≠ D.JOp.jpush s f := by
    intro i blk hi o ho s f he
    subst he
    have hm : blk ∈ cfg := List.mem_of_getElem? hi
    have := List.all_eq_true.mp (List.all_eq_true.mp h blk hm) _ ho
    simp at this
  intro i ops hp
  induction hp with
  | stop hci hpre => exact fun o ho => hb _ _ hci o (hpre.subset ho)
  | edge hci _ _ ih =>
    intro o ho
    rcases List.mem_append.mp ho with ho | ho
    · exact hb _ _ hci o ho
    · exact ih o ho

theorem checkCFG_entry {n : Nat} {cfg : D.CFG} {invs : List D.Abs}
    (h : D.checkCFG n cfg invs = true) : ∃ b0, cfg[0]? = some b0 := by
  unfold D.checkCFG at h
  simp only [Bool.and_eq_true, decide_eq_true_eq] at h
  have hl : 0 < cfg.length := h.1.1
  exact ⟨cfg[0], List.getElem?_eq_getElem hl⟩

/-- **A whole run of the body, on the emitted graph, from four booleans.**
    `stepsK_emb` with its premises on the graph decided: the checker accepts
    the graph, `embBE` the positions from the entry (no slot differing, any
    slots `Z0` promised off: every flag starts off, so that promise holds at
    the entry state with nothing more to check), `endB` the end, and the
    journal is compared or no block registers anything. -/
theorem stepsK_cert {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {n k : Nat} {cfg : D.CFG} {invs : List D.Abs} (hchk : D.checkCFG n cfg invs = true)
    {J : Bool} {s : SK} {e : EAE} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ}
    (he : embBE J P cfg own rv k s e (0, 0) ([], Z0) C KC = true) (hend : endB R KC = true)
    (hJ : (J || noJpushB cfg) = true)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m D.JState.init ownMap) :
    ∃ q b' ownMap' Dd, D.PathPre cfg 0 q ∧ runJOps q D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨b0, hb0⟩ := checkCFG_entry hchk
  have hJ' : J = true ∨ ∀ ops, D.PathPre cfg 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f := by
    rcases Bool.or_eq_true _ _ ▸ hJ with h | h
    · exact .inl h
    · exact .inr (noJpushB_sound h 0)
  exact stepsK_emb hP hrv I hI hstep hpres hb0 (D.checkCFG_prefix_flags n cfg invs hchk)
    (embBE_sound he) (endB_sound hend) hJ' hrun hIs hwf hcl hS hr

/-- The owning scope end below ends at `([0], [0])`: slot `0` differs and is
    off on the ideal side. Not off there, it would have to be a register. -/
example : endB [] ([0], [0]) = true := by decide
example : endB [] ([0], []) = false := by decide
example : endB [0] ([0], []) = true := by decide

/-- A graph that registers a slot needs the journal compared. -/
example : noJpushB [⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [], true⟩] = false := by
  decide
example : noJpushB [⟨[.new 0, .dropForce 0], [], true⟩] = true := by decide


/-! ## Through the slot map nurl-cert emits

nurl-cert's graph names slots as the extractor numbered them; `Drops.lean`'s
`dropMaps` gives, per function, the A2 variable each slot stands for
(`D.SlotMap`, checked injective by `D.Lowers`). The body's slots are its
variables, so the embedding is checked against the graph renamed by the map,
`cfg.ren sm.φ`. The checker's verdict on the extracted graph carries over to
the renamed one (`runJCPreF_ren`, `checkCFG_prefix_flags_ren`), and the run
`stepsK_lowered` finds is an execution of the extracted graph, renamed. -/

theorem forceOK_ren {φ : D.Slot → D.Slot} {st st' : D.JState} (h : D.RenSt φ st st')
    (o : D.JOp) : D.forceOK st' (o.ren φ) = D.forceOK st o := by
  cases o <;> simp [D.forceOK, D.JOp.ren, h.flg]

theorem runJCPreF_ren {φ : D.Slot → D.Slot} (hφ : D.SlotInj φ) :
    ∀ (os : List D.JOp) {st st' : D.JState}, D.RenSt φ st st' →
      D.runJCPreF (os.map (D.JOp.ren φ)) st' = D.runJCPreF os st
  | [], _, _, _ => rfl
  | o :: os, st, st', h => by
    have hs := D.stepJC_ren hφ h o
    simp only [List.map, D.runJCPreF, forceOK_ren h o]
    revert hs
    cases D.stepJC st o <;> cases D.stepJC st' (o.ren φ) <;> intro hs
    all_goals first | rfl | (simp only [runJCPreF_ren hφ os hs]) | (simp [D.StepRen] at hs)

/-- The checker's verdict on every path from the entry, for the graph
    renamed by an injective map. -/
theorem checkCFG_prefix_flags_ren {n : Nat} {cfg : D.CFG} {invs : List D.Abs}
    {φ : D.Slot → D.Slot} (hφ : D.SlotInj φ) (h : D.checkCFG n cfg invs = true) :
    ∀ ops, D.PathPre (cfg.ren φ) 0 ops → D.runJCPreF ops D.JState.init = true := by
  intro ops hp
  obtain ⟨o, ho, rfl⟩ := D.PathPre_ren hp
  rw [runJCPreF_ren hφ o (D.renSt_init φ)]
  exact D.checkCFG_prefix_flags n cfg invs h o ho

theorem checkCFG_entry_ren {n : Nat} {cfg : D.CFG} {invs : List D.Abs} (φ : D.Slot → D.Slot)
    (h : D.checkCFG n cfg invs = true) : ∃ b0, (cfg.ren φ)[0]? = some b0 := by
  obtain ⟨b0, hb⟩ := checkCFG_entry h
  exact ⟨b0.ren φ, by simp [D.CFG.ren, List.getElem?_map, hb]⟩

/-- **A whole run of the body, on the graph nurl-cert extracts, through its
    slot map.** `stepsK_cert` for the extracted graph `cfg` read through the
    map `sm` (`Lowers sm`): the checker accepts `cfg`, and `embBE`, `endB`
    and `noJpushB` hold of `cfg.ren sm.φ`, the graph in the body's
    variables. Then a run of the body to `skip` ends related to an execution
    of that graph, which is an execution `o` of the extracted graph with its
    slots renamed. -/
theorem stepsK_lowered {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {n k : Nat} {cfg : D.CFG} {invs : List D.Abs} (hchk : D.checkCFG n cfg invs = true)
    {sm : D.SlotMap} (hl : D.Lowers sm = true)
    {J : Bool} {s : SK} {e : EAE} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ}
    (he : embBE J P (cfg.ren sm.φ) own rv k s e (0, 0) ([], Z0) C KC = true)
    (hend : endB R KC = true) (hJ : (J || noJpushB (cfg.ren sm.φ)) = true)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m D.JState.init ownMap) :
    ∃ o b' ownMap' Dd, D.PathPre cfg 0 o ∧
      runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨b0, hb0⟩ := checkCFG_entry_ren sm.φ hchk
  have hJ' : J = true ∨
      ∀ ops, D.PathPre (cfg.ren sm.φ) 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f := by
    rcases Bool.or_eq_true _ _ ▸ hJ with h | h
    · exact .inl h
    · exact .inr (noJpushB_sound h 0)
  obtain ⟨q, b', ow', Dd, hq, hqb, hD, hrel⟩ :=
    stepsK_emb hP hrv I hI hstep hpres hb0
      (checkCFG_prefix_flags_ren (D.SlotMap.inj hl) hchk)
      (embBE_sound he) (endB_sound hend) hJ' hrun hIs hwf hcl hS hr
  obtain ⟨o, ho, rfl⟩ := D.PathPre_ren hq
  exact ⟨o, b', ow', Dd, ho, hqb, hD, hrel⟩

/-- **A whole run of the body, from where its parameters have arrived, on
    the graph nurl-cert extracts, through its slot map.** `stepsK_lowered`
    for a body embedded from `A`, reached from the entry of the renamed graph
    by the walk `pre` (the parameters' arrival), with the frame related to the
    state `st0` it leaves and the slots `Z0` off there: a run of the body to
    `skip` ends related to an execution of the graph, renamed, that runs `pre`
    and then the body's. -/
theorem stepsK_lowered_at {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {n : Nat} {cfg : D.CFG} {invs : List D.Abs} (hchk : D.checkCFG n cfg invs = true)
    {sm : D.SlotMap} (hl : D.Lowers sm = true)
    {pre : List D.JOp} {A : Nat × Nat} {st0 : D.JState} (hpre : Walk (cfg.ren sm.φ) (0, 0) pre A)
    (hst0 : runJOps pre D.JState.init = some st0)
    {J : Bool} {s : SK} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ} (hoff : Off Z0 st0)
    (he : EmbE J P (cfg.ren sm.φ) own rv [] s A ([], Z0) C KC)
    (hend : endB R KC = true) (hJ : (J || noJpushB (cfg.ren sm.φ)) = true)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {a0 : D.JState} (hag : Ag J [] a0 st0)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m a0 ownMap) :
    ∃ o b' ownMap' Dd, D.PathPre cfg 0 o ∧
      runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨b0, hb0⟩ := checkCFG_entry_ren sm.φ hchk
  have hJ' : J = true ∨
      ∀ ops, D.PathPre (cfg.ren sm.φ) 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f := by
    rcases Bool.or_eq_true _ _ ▸ hJ with h | h
    · exact .inl h
    · exact .inr (noJpushB_sound h 0)
  obtain ⟨q, b', ow', Dd, hq, hqb, hD, hrel⟩ :=
    stepsK_emb_at hP hrv I hI hstep hpres hb0
      (checkCFG_prefix_flags_ren (D.SlotMap.inj hl) hchk) hpre hst0 hoff he
      (endB_sound hend) hJ' hrun hIs hwf hcl hS hag hr
  obtain ⟨o, ho, ho'⟩ := D.PathPre_ren hq
  exact ⟨o, b', ow', Dd, ho, ho' ▸ hqb, hD, hrel⟩

/-- The owning scope end below, on a graph whose extractor numbered the
    variable's slot `1` (slot `0` is another): through the map, the same
    positions are accepted; read without the map, they are not. -/
example : D.Lowers ⟨2, [7, 0]⟩ = true := by decide
example : embBE true []
    (D.CFG.ren (D.SlotMap.φ ⟨2, [7, 0]⟩) [⟨[.jpush 1 1, .new 1, .jforget 1, .dropForce 1], [], true⟩])
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 2) (0, 0) [.jforget 0, .dropForce 0] .skip))
    (0, 0) ([], []) (0, 4) ([0], [0]) = true := by decide
example : embBE true [] [⟨[.jpush 1 1, .new 1, .jforget 1, .dropForce 1], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 2) (0, 0) [.jforget 0, .dropForce 0] .skip))
    (0, 0) ([], []) (0, 4) ([0], [0]) = false := by decide

/-! ## Bodies checked against a graph

`let x = new; drop x` in one block, the emitted scope end `jforget x;
dropForce x` (the slot still owns), and the registration ahead of `new`. The
slot differs at the end, its flag set on the emitted side, off on the ideal
one: a dead slot, as `stepsK_emb` takes it. -/

example : embBE true [] [⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 2) (0, 0) [.jforget 0, .dropForce 0] .skip))
    (0, 0) ([], []) (0, 4) ([0], [0]) = true := by decide

/-- A scope end that frees nothing where the slot still owns is refused. -/
example : embBE true [] [⟨[.jpush 0 0, .new 0, .jforget 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0) (.scope (0, 2) (0, 0) [.jforget 0] .skip))
    (0, 0) ([], []) (0, 3) ([0], []) = false := by decide

/-- `let x = new; let y = x`: `y`'s scope end frees the block (`dropForce`),
    and `x`'s, the slot handed on, has no `drop`: its flag is off from the
    move on (`Shadow.gone`). -/
example : embBE true []
    [⟨[.jpush 0 0, .new 0, .copy 1 0, .off 0, .jpush 1 1, .jforget 1, .dropForce 1,
      .jforget 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) (.letVar 1 0 .skip))
    (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 7) (2, 3) [.jforget 0]
        (.bind [.copy 1 0, .off 0, .jpush 1 1] (0, 5) (0, 1)
          (.scope (0, 5) (0, 1) [.jforget 1, .dropForce 1] .skip))))
    (0, 0) ([], []) (0, 8) ([0, 1], [0, 1]) = true := by decide

/-- The same scope end where `y` is bound from another slot (`let y = z`) is
    refused: `x` was not handed on, so its flag may be set. -/
example : embBE true []
    [⟨[.jpush 0 0, .new 0, .copy 1 2, .off 2, .jpush 1 1, .jforget 1, .dropForce 1,
      .jforget 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) (.letVar 1 2 .skip))
    (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 7) (2, 4) [.jforget 0]
        (.bind [.copy 1 2, .off 2, .jpush 1 1] (0, 5) (0, 4)
          (.scope (0, 5) (0, 4) [.jforget 1, .dropForce 1] .skip))))
    (0, 0) ([], []) (0, 8) ([0, 1], []) = false := by decide

/-- `while c { let x = new }`: the loop's head (block `0`) promises
    `([0], [0])`, slot `0` dead after each round (`dropForce` leaves its flag
    set, the ideal run's is off) and off before the first, as every flag
    starts. Each round makes `0` afresh and returns to the head's promise. -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [0], true⟩,
      ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.while (.lit 1) (.letNew 0 (.vec .int) .skip))
    (.while (1, 0) (1, 1)
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [.jforget 0, .dropForce 0] .skip)))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = true := by decide

/-- The same loop entered with no promise that slot `0` is off is refused:
    with no round at all, the head's promise would not hold. -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [0], true⟩,
      ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.while (.lit 1) (.letNew 0 (.vec .int) .skip))
    (.while (1, 0) (1, 1)
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [.jforget 0, .dropForce 0] .skip)))
    (0, 0) ([], []) (2, 0) ([0], [0]) = false := by decide

/-- `if c { let x = new } else { }`: the arm that makes `0` releases it
    (`dropForce`, its flag left set), the empty arm leaves it off, as every
    flag starts; both reach the join promising `([0], [0])`, the empty arm
    by giving up promises (`EmbE.skip`). -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [3], true⟩,
      ⟨[], [3], true⟩, ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.ite (.lit 1) (.letNew 0 (.vec .int) .skip) .skip)
    (.ite (1, 0) (3, 0)
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [.jforget 0, .dropForce 0] .skip))
      .skip)
    (0, 0) ([], [0]) (3, 0) ([0], [0]) = true := by decide

/-- The same branch entered with no promise that slot `0` is off is refused:
    the empty arm cannot promise it off at the join. -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [3], true⟩,
      ⟨[], [3], true⟩, ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.ite (.lit 1) (.letNew 0 (.vec .int) .skip) .skip)
    (.ite (1, 0) (3, 0)
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [.jforget 0, .dropForce 0] .skip))
      .skip)
    (0, 0) ([], []) (3, 0) ([0], [0]) = false := by decide

/-! ## Blocks, exits and assignments

A function body as nurl-cert emits it is a block, left by an exit after the
result's assignment. The block's end is where the exit lands. -/

/-- `{ r = 0; ^ }`: the assignment and the exit run no operation. -/
example : embBE true [] [⟨[], [], true⟩]
    (fun _ => false) (fun _ => none) 8 (.block (.seq (.assignExpr 2 (.lit 0)) (.exit 0)))
    (.block (.seq (0, 0) (0, 0) (.assign []) (.exit [])))
    (0, 0) ([], []) (0, 0) ([], []) = true := by decide

/-- `{ let x = new; r = 0; ^ }`: the exit leaves `x`'s scope, so its emitted
    operations shadow `x`'s end (`jforget x; dropForce x` against the ideal
    `jforget x; drop x; off x`) on the way to the block's end, which promises
    `x` dead. The scope's body cannot end normally (`SK.noNormal`), so its
    own end is never reached and is not checked. -/
example : embBE true [] [⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [], true⟩]
    (fun x => x == 0) (fun _ => none) 8
    (.block (.letNew 0 (.vec .int) (.seq (.assignExpr 2 (.lit 0)) (.exit 0))))
    (.block (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 2) (0, 0) [.jforget 0, .dropForce 0]
        (.seq (0, 2) (0, 0) (.assign []) (.exit [.jforget 0, .dropForce 0])))))
    (0, 0) ([], []) (0, 4) ([0], [0]) = true := by decide

/-- `{ let x = new; if c { r = 0; ^ } }`: the scope can end normally (the
    empty arm), so its own end is checked, along block `1`, which drops `x`;
    the exit, along the same block, drops it too. Accepted. -/
example : embBE true []
    [⟨[.jpush 0 0, .new 0], [1, 2], true⟩, ⟨[.jforget 0, .dropForce 0], [3], true⟩,
      ⟨[.jforget 0], [3], true⟩, ⟨[], [], true⟩]
    (fun x => x == 0) (fun _ => none) 8
    (.block (.letNew 0 (.vec .int)
      (.ite (.lit 1) (.seq (.assignExpr 2 (.lit 0)) (.exit 0)) .skip)))
    (.block (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 2) (0, 0) [.jforget 0, .dropForce 0]
        (.ite (0, 2) (0, 2) (.seq (0, 2) (0, 0) (.assign []) (.exit [.jforget 0, .dropForce 0]))
          .skip))))
    (0, 0) ([], []) (3, 0) ([0], [0]) = true := by decide

/-- The same scope, its own end still along block `1`, with the exit routed
    along block `2`, which does not drop `x`: refused, as the exit would leave
    `x`'s block live. Only the exit's chunk differs from the example above. -/
example : embBE true []
    [⟨[.jpush 0 0, .new 0], [1, 2], true⟩, ⟨[.jforget 0, .dropForce 0], [3], true⟩,
      ⟨[.jforget 0], [3], true⟩, ⟨[], [], true⟩]
    (fun x => x == 0) (fun _ => none) 8
    (.block (.letNew 0 (.vec .int)
      (.ite (.lit 1) (.seq (.assignExpr 2 (.lit 0)) (.exit 0)) .skip)))
    (.block (.bind [.jpush 0 0, .new 0] (0, 2) (0, 0)
      (.scope (0, 2) (0, 0) [.jforget 0, .dropForce 0]
        (.ite (0, 2) (0, 2) (.seq (0, 2) (0, 0) (.assign []) (.exit [.jforget 0]))
          .skip))))
    (0, 0) ([], []) (3, 0) ([0], [0]) = false := by decide

/-- An exit with no block around it is refused. -/
example : embBE true [] [⟨[], [], true⟩]
    (fun _ => false) (fun _ => none) 8 (.exit 0) (.exit []) (0, 0) ([], []) (0, 0) ([], []) =
      false := by decide

/-! ## A loop with no condition

`while T` as nurl-cert emits it: a loop in a block, whose round is a block.
`continue` leaves the round's block, landing on the loop's head (`exit 0`);
`break` leaves the loop's, landing past the loop (`exit 1`). Both leave the
round's scopes, so their emitted operations shadow those scopes' ends. -/

/-- `loop { let x = new; if c { break } else { continue } }`: the head
    (block `0`) promises `([0], [0])` as a `while`'s does; each exit drops `0`
    on its way, to the head or past the loop (block `2`). -/
example : embBE true []
    [⟨[], [1], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [0, 2], true⟩,
      ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8
    (.block (.loop (.block (.letNew 0 (.vec .int) (.ite (.lit 1) (.exit 1) (.exit 0))))))
    (.block (.while (1, 0) (1, 1) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [.jforget 0, .dropForce 0]
          (.ite (1, 2) (1, 2) (.exit [.jforget 0, .dropForce 0])
            (.exit [.jforget 0, .dropForce 0])))))))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = true := by decide

/-- A `break` that leaves the loop with `0` still live is refused, though the
    `continue` drops it (through block `3`). -/
example : embBE true []
    [⟨[], [1], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0], [3, 2], true⟩, ⟨[], [], true⟩,
      ⟨[.dropForce 0], [0, 2], true⟩]
    (fun _ => true) (fun _ => none) 8
    (.block (.loop (.block (.letNew 0 (.vec .int) (.ite (.lit 1) (.exit 1) (.exit 0))))))
    (.block (.while (1, 0) (1, 1) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [.jforget 0, .dropForce 0]
          (.ite (1, 2) (1, 2) (.exit [.jforget 0])
            (.exit [.jforget 0, .dropForce 0])))))))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = false := by decide

/-- `loop { let x = new; break }`: the round never ends normally, so no walk
    leads from it back to the head (the graph has no such edge), and `x`'s
    scope needs none (`EmbE.scopeX`); the `break` drops `x` on its way past
    the loop. Accepted. -/
example : embBE true []
    [⟨[], [1], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [2], true⟩,
      ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8
    (.block (.loop (.block (.letNew 0 (.vec .int) (.exit 1)))))
    (.block (.while (1, 0) (1, 1) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [] (.exit [.jforget 0, .dropForce 0]))))))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = true := by decide

/-- The same loop whose `break` does not drop `x` is refused. -/
example : embBE true []
    [⟨[], [1], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0], [2], true⟩, ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8
    (.block (.loop (.block (.letNew 0 (.vec .int) (.exit 1)))))
    (.block (.while (1, 0) (1, 1) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) (0, 0)
        (.scope (1, 2) (0, 0) [] (.exit [.jforget 0]))))))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = false := by decide

end D.Tie
