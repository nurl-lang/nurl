module

public import D.Shadow
public import D.Embed
public import D.Rename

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
(`SZ.le`, `embBE_sound`).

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

/-! ## The shadow of a run -/

/-- What a position promises of the two runs: the slots that may differ
    (`.1`) and those whose flag is off on the ideal side (`.2`). -/
abbrev SZ := List D.Slot × List D.Slot

/-- `x` promises at least what `y` does: no more slots may differ, and no
    fewer have their flag off. -/
def SZ.le (x y : SZ) : Prop := (∀ s ∈ x.1, s ∈ y.1) ∧ (∀ s ∈ y.2, s ∈ x.2)

theorem SZ.le_refl (x : SZ) : SZ.le x x := ⟨fun _ h => h, fun _ h => h⟩

/-- `SZ.le`, by evaluation. -/
def SZ.leB (x y : SZ) : Bool := x.1.all (fun s => y.1.contains s) && y.2.all (fun s => x.2.contains s)

theorem SZ.leB_sound {x y : SZ} (h : SZ.leB x y = true) : SZ.le x y := by
  simp only [SZ.leB, Bool.and_eq_true, List.all_eq_true] at h
  exact ⟨fun s hs => by simpa using h.1 s hs, fun s hs => by simpa using h.2 s hs⟩

/-- `ShRun J A p q B`: from states agreeing but on `A.1`, with the slots of
    `A.2` off on the ideal side, the ideal operations `p` and the emitted
    `q`, when both run and the emitted run's every `dropForce` is on a set
    flag, end agreeing but on `B.1`, with the slots of `B.2` off. -/
def ShRun (J : Bool) (A : SZ) (p q : List D.JOp) (B : SZ) : Prop :=
  ∀ (a b a' b' : D.JState), Ag J A.1 a b → Off A.2 a → runJOps p a = some a' →
    runJOps q b = some b' → D.runJCPreF q b = true → Ag J B.1 a' b' ∧ Off B.2 a'

theorem Shadow.shRun {J : Bool} {K Z K' Z' : List D.Slot} {p q : List D.JOp}
    (h : Shadow J K Z p q K' Z') : ShRun J (K, Z) p q (K', Z') :=
  fun _ _ _ _ hab hz hp hq hf => h.run hab hz hp hq hf

theorem ShRun.nil (J : Bool) (A : SZ) : ShRun J A [] [] A := by
  intro a b a' b' h hz hp hq _
  simp only [runJOps, Option.some.injEq] at hp hq; subst hp hq; exact ⟨h, hz⟩

/-- A position may promise less at the start, and less at the end. -/
theorem ShRun.weaken {J : Bool} {A A0 B B1 : SZ} {p q : List D.JOp}
    (h : ShRun J A p q B) (h0 : SZ.le A0 A) (h1 : SZ.le B B1) : ShRun J A0 p q B1 :=
  fun _ _ _ _ hab hz hp hq hf =>
    have r := h _ _ _ _ (hab.mono h0.1) (fun x hx => hz x (h0.2 x hx)) hp hq hf
    ⟨r.1.mono h1.1, fun x hx => r.2 x (h1.2 x hx)⟩

theorem runJCPreF_append {q1 q2 : List D.JOp} :
    ∀ {b b1 : D.JState}, D.runJCPreF (q1 ++ q2) b = true → runJOps q1 b = some b1 →
      D.runJCPreF q1 b = true ∧ D.runJCPreF q2 b1 = true := by
  induction q1 with
  | nil =>
    intro b b1 h hq
    simp only [runJOps, Option.some.injEq] at hq; subst hq
    exact ⟨rfl, h⟩
  | cons o os ih =>
    intro b b1 h hq
    obtain ⟨s1, hs, hq⟩ := runJOps_cons_some.mp hq
    obtain ⟨hok, h'⟩ := runJCPreF_cons (q := os ++ q2) h hs
    obtain ⟨h1, h2⟩ := ih h' hq
    refine ⟨?_, h2⟩
    simp only [D.runJCPreF, hok, hs, Bool.true_and]
    exact h1

/-- **Shadows compose** along a sequence. -/
theorem ShRun.append {J : Bool} {A B C : SZ} {p1 p2 q1 q2 : List D.JOp}
    (h1 : ShRun J A p1 q1 B) (h2 : ShRun J B p2 q2 C) :
    ShRun J A (p1 ++ p2) (q1 ++ q2) C := by
  intro a b a' b' hab hz hp hq hf
  obtain ⟨a1, hp1, hp2⟩ := runJOps_append_some.mp hp
  obtain ⟨b1, hq1, hq2⟩ := runJOps_append_some.mp hq
  obtain ⟨hf1, hf2⟩ := runJCPreF_append hf hq1
  obtain ⟨hab1, hz1⟩ := h1 _ _ _ _ hab hz hp1 hq1 hf1
  exact h2 _ _ _ _ hab1 hz1 hp2 hq2 hf2

/-! ## The embedding of the emitted chunks -/

/-- The ideal chunk of a scope end, by the slot's own bit. -/
def endOps (own : Var → Bool) (x : Var) : List D.JOp :=
  if own x then [.jforget x, .drop x, .off x] else [.drop x, .off x]

/-- The ideal chunk of a `let` from a variable, by the slot's own bit. -/
def varOps (own : Var → Bool) (x y : Var) : List D.JOp :=
  if own x then [.copy x y, .off y, .jpush x x] else [.copy x y, .off y]

/-- The ideal chunk of a call: the loads, the sinks, the panic point and the
    result's operations. -/
def callOps (rv : Var → Option Var) (fn : Fn) (x : Var) (args rs : List Var) : List D.JOp :=
  loadsR fn.params args rs ++ (sinksR fn.params args rs ++
    .panicPt :: (resOpsO rv fn.resOwn x ++ resJ fn.resOwn x))

/-- The ideal chunk of an assignment from a variable: into an owning slot,
    what it held is dropped and the owner moved in; into a borrowing one,
    no slot's block or flag changes. -/
def asgOps (own : Var → Bool) (x y : Var) : List D.JOp :=
  if own x then [.drop x, .off x, .copy x y, .off y] else []

/-! ## Where an exit lands

An exit leaves the blocks around it up to its target and the scopes inside
them. `XS` is the blocks around a point, innermost first: each block's end
(where an exit of it lands), what that position promises, and the scopes
opened inside the block so far, innermost first. An exit that leaves `n`
blocks besides the innermost runs the ideal ends of every scope it leaves
(`exitOps`), and lands at the `n`-th block's end (`tgt`). -/

/-- A block around a point: its end, what the end promises, and the scopes
    opened inside it so far, innermost first. -/
structure XT where
  pos : Nat × Nat
  sz : SZ
  scopes : List Var

/-- The blocks around a point, innermost first. -/
abbrev XS := List XT

/-- A scope opened inside the innermost block. -/
def XS.push (x : Var) : XS → XS
  | [] => []
  | t :: ts => { t with scopes := x :: t.scopes } :: ts

/-- Where an exit that leaves `n` blocks besides the innermost lands, and what
    that position promises. -/
def tgt (Γ : XS) (n : Nat) : Option ((Nat × Nat) × SZ) := Γ[n]?.map fun t => (t.pos, t.sz)

/-- The ideal ends of the scopes such an exit leaves, innermost first. -/
def exitOps (own : Var → Bool) : XS → Nat → List D.JOp
  | [], _ => []
  | t :: _, 0 => t.scopes.flatMap (endOps own)
  | t :: ts, n + 1 => t.scopes.flatMap (endOps own) ++ exitOps own ts n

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

/-- The body cannot end normally: every way through it takes an exit. An
    exit; a loop with no condition; a sequence whose either part cannot; a
    branch whose arms both cannot; a binding or a scope whose body cannot. -/
def SK.noNormal : SK → Bool
  | .exit _ => true
  | .loop _ => true
  | .seq a b => a.noNormal || b.noNormal
  | .ite _ a b => a.noNormal && b.noNormal
  | .scope _ s => s.noNormal
  | .letNew _ _ s => s.noNormal
  | .letExpr _ _ s => s.noNormal
  | .letView _ _ s => s.noNormal
  | .letVar _ _ s => s.noNormal
  | .letcall _ _ _ _ k => k.noNormal
  | _ => false

/-- **A body that cannot end normally has no way through it that does.** -/
theorem LowK.ne_none_of_noNormal {P : Prog} {own : Var → Bool} {rv : Var → Option Var}
    {s : SK} {o : Option Nat} {p : List D.JOp} (hl : LowK P own rv s o p) :
    s.noNormal = true → o ≠ none := by
  induction hl with
  | seq _ _ iha ihb =>
    intro h
    rcases Bool.or_eq_true_iff.mp h with h | h
    · exact absurd rfl (iha h)
    · exact ihb h
  | letNew _ ih => exact ih
  | letExpr _ ih => exact ih
  | letView _ ih => exact ih
  | letVar _ _ ih => exact ih
  | letVarB _ _ ih => exact ih
  | scope _ _ ih => exact ih
  | scopeB _ _ ih => exact ih
  | iteT _ ih => intro h; exact ih (Bool.and_eq_true_iff.mp h).1
  | iteF _ ih => intro h; exact ih (Bool.and_eq_true_iff.mp h).2
  | letcall _ _ ih => exact ih
  | loopRound _ _ _ ih => exact ih
  | seqX | whileX | blockX | exit | loopX => intro _; exact Option.some_ne_none _
  | _ => intro h; cases h

/-- `EmbE J P cfg own rv Γ s A KA C KC`: the body `s`, inside the blocks `Γ`,
    sits in the graph from `A` to `C`, each chunk's emitted operations along a
    walk shadowing its ideal chunk, from the slots `KA` that may differ at `A`
    to `KC` at `C`. A block's end is where an exit of it lands; an exit's
    emitted operations shadow the ends of the scopes it leaves, along a walk
    to its target. -/
inductive EmbE (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var) :
    XS → SK → Nat × Nat → SZ → Nat × Nat → SZ → Prop
  | skip {Γ : XS} {A : Nat × Nat} {K K' : SZ} : SZ.le K K' → EmbE J P cfg own rv Γ .skip A K A K'
  | seq {Γ : XS} {a b : SK} {A B C : Nat × Nat} {KA KB KC : SZ} :
      EmbE J P cfg own rv Γ a A KA B KB → EmbE J P cfg own rv Γ b B KB C KC →
      EmbE J P cfg own rv Γ (.seq a b) A KA C KC
  | letNew {Γ : XS} {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.new x, .jpush x x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letNew x t s) A KA C KC
  | letExpr {Γ : XS} {x : Var} {e : Expr} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.put x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letExpr x e s) A KA C KC
  /-- a view's binding: a borrowing slot's, as an expression's -/
  | letView {Γ : XS} {x y : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.put x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letView x y s) A KA C KC
  | letVar {Γ : XS} {x y : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA (varOps own x y) q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letVar x y s) A KA C KC
  | scope {Γ : XS} {x : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      EmbE J P cfg own rv (XS.push x Γ) s A KA B KB → Walk cfg B q C →
      ShRun J KB (endOps own x) q KC → EmbE J P cfg own rv Γ (.scope x s) A KA C KC
  /-- a scope whose body cannot end normally: its end runs only on the exits
      that leave it, which shadow it (`exitOps`), so it needs no walk of its
      own -/
  | scopeX {Γ : XS} {x : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} :
      s.noNormal = true → EmbE J P cfg own rv (XS.push x Γ) s A KA B KB →
      EmbE J P cfg own rv Γ (.scope x s) A KA C KC
  | ite {Γ : XS} {c : Expr} {a b : SK} {A A1 A2 C : Nat × Nat} {K KC : SZ} :
      Walk cfg A [] A1 → EmbE J P cfg own rv Γ a A1 K C KC →
      Walk cfg A [] A2 → EmbE J P cfg own rv Γ b A2 K C KC →
      EmbE J P cfg own rv Γ (.ite c a b) A K C KC
  | while {Γ : XS} {c : Expr} {s : SK} {A B C : Nat × Nat} {K H : SZ} :
      SZ.le K H → Walk cfg A [] B → EmbE J P cfg own rv Γ s B H A H → Walk cfg A [] C →
      EmbE J P cfg own rv Γ (.while c s) A K C H
  /-- a loop with no condition: its head as a `while`'s, and no way out but an
      exit, so it does not end where it starts -/
  | loop {Γ : XS} {s : SK} {A B C : Nat × Nat} {K H KC : SZ} :
      SZ.le K H → Walk cfg A [] B → EmbE J P cfg own rv Γ s B H A H →
      EmbE J P cfg own rv Γ (.loop s) A K C KC
  | letcall {Γ : XS} {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn}
      {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      P[f]? = some fn → Walk cfg A q B → ShRun J KA (callOps rv fn x args rs) q KB →
      EmbE J P cfg own rv Γ (.scope x (.seq .skip k)) B KB C KC →
      EmbE J P cfg own rv Γ (.letcall x f args rs k) A KA C KC
  /-- a block: its end is where an exit of it lands -/
  | block {Γ : XS} {s : SK} {A C : Nat × Nat} {KA KC : SZ} :
      EmbE J P cfg own rv (⟨C, KC, []⟩ :: Γ) s A KA C KC →
      EmbE J P cfg own rv Γ (.block s) A KA C KC
  /-- an exit: the ends of the scopes it leaves, along a walk to its target;
      it does not end where it starts -/
  | exit {Γ : XS} {n : Nat} {A C T : Nat × Nat} {KA KC KT : SZ} {q : List D.JOp} :
      tgt Γ n = some (T, KT) → Walk cfg A q T → ShRun J KA (exitOps own Γ n) q KT →
      EmbE J P cfg own rv Γ (.exit n) A KA C KC
  | assignExpr {Γ : XS} {x : Var} {e : Expr} {A C : Nat × Nat} {KA KC : SZ} {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA [] q KC → EmbE J P cfg own rv Γ (.assignExpr x e) A KA C KC
  | assignVar {Γ : XS} {x y : Var} {A C : Nat × Nat} {KA KC : SZ} {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA (asgOps own x y) q KC →
      EmbE J P cfg own rv Γ (.assignVar x y) A KA C KC

/-- Where a way through a body placed from `A` to `C` inside the blocks `Γ`
    goes: one that ends normally has a walk to `C` shadowing it; one that
    takes an exit leaving `n` blocks has a walk to the exit's target
    shadowing it followed by the ends of the scopes it leaves outside the
    body. -/
def EOut (J : Bool) (cfg : D.CFG) (own : Var → Bool) (Γ : XS) (A : Nat × Nat) (KA : SZ)
    (C : Nat × Nat) (KC : SZ) : Option Nat → List D.JOp → Prop
  | none, p => ∃ q, Walk cfg A q C ∧ ShRun J KA p q KC
  | some n, p => ∃ T KT q, tgt Γ n = some (T, KT) ∧ Walk cfg A q T ∧
      ShRun J KA (p ++ exitOps own Γ n) q KT

/-- A chunk in front of a way. -/
theorem EOut.pre {J : Bool} {cfg : D.CFG} {own : Var → Bool} {Γ : XS} {A B C : Nat × Nat}
    {KA KB KC : SZ} {o : Option Nat} {p1 p2 q1 : List D.JOp}
    (h : EOut J cfg own Γ B KB C KC o p2) (hw : Walk cfg A q1 B) (hs : ShRun J KA p1 q1 KB) :
    EOut J cfg own Γ A KA C KC o (p1 ++ p2) := by
  cases o with
  | none =>
    obtain ⟨q2, w2, s2⟩ := h
    exact ⟨q1 ++ q2, hw.trans w2, hs.append s2⟩
  | some n =>
    obtain ⟨T, KT, q2, ht, w2, s2⟩ := h
    exact ⟨T, KT, q1 ++ q2, ht, hw.trans w2, by simpa [List.append_assoc] using hs.append s2⟩

/-- **The emitted embedding is sound**, for every way: one that ends normally
    has a walk of the graph from where the body starts to where it ends whose
    operations shadow it; one that takes an exit, a walk to the exit's
    target. -/
theorem EmbE.sound_out {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {s : SK} {o : Option Nat} {p : List D.JOp} (hl : LowK P own rv s o p) :
    ∀ {Γ : XS} {A C : Nat × Nat} {KA KC : SZ}, EmbE J P cfg own rv Γ s A KA C KC →
      EOut J cfg own Γ A KA C KC o p := by
  induction hl with
  | skip =>
    intro Γ A C KA KC he
    cases he with
    | skip hle => exact ⟨[], .refl, (ShRun.nil _ _).weaken (SZ.le_refl _) hle⟩
  | seq _ _ iha ihb =>
    intro Γ A C KA KC he; cases he with
    | seq h1 h2 =>
      obtain ⟨q1, w1, s1⟩ := iha h1
      exact (ihb h2).pre w1 s1
  | seqX _ iha =>
    intro Γ A C KA KC he; cases he with
    | seq h1 _ => have h := iha h1; exact h
  | letNew _ ih =>
    intro Γ A C KA KC he; cases he with
    | letNew hw hs h2 => simpa using (ih h2).pre hw hs
  | letExpr _ ih =>
    intro Γ A C KA KC he; cases he with
    | letExpr hw hs h2 => simpa using (ih h2).pre hw hs
  | letView _ ih =>
    intro Γ A C KA KC he; cases he with
    | letView hw hs h2 => simpa using (ih h2).pre hw hs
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
  | @scope x b o p ho hb ih =>
    intro Γ A C KA KC he
    cases o with
    | none =>
      cases he with
      | scope h1 hw hs =>
        simp only [endOps, ho, ite_true] at hs
        obtain ⟨q1, w1, s1⟩ := ih h1
        exact ⟨_, w1.trans hw, s1.append hs⟩
      | scopeX hn _ => exact absurd rfl (hb.ne_none_of_noNormal hn)
    | some n =>
      obtain ⟨B, KB, h1⟩ : ∃ B KB, EmbE J P cfg own rv (XS.push x Γ) b A KA B KB := by
        cases he with
        | scope h1 _ _ => exact ⟨_, _, h1⟩
        | scopeX _ h1 => exact ⟨_, _, h1⟩
      obtain ⟨T, KT, q1, ht, w1, s1⟩ := ih h1
      rw [tgt_push] at ht
      rw [exitOps_push ht] at s1
      exact ⟨T, KT, q1, ht, w1, by
        simpa only [endOps, ho, ite_true, List.append_assoc] using s1⟩
  | @scopeB x b o p ho hb ih =>
    intro Γ A C KA KC he
    cases o with
    | none =>
      cases he with
      | scope h1 hw hs =>
        simp only [endOps, ho, Bool.false_eq_true, ite_false] at hs
        obtain ⟨q1, w1, s1⟩ := ih h1
        exact ⟨_, w1.trans hw, s1.append hs⟩
      | scopeX hn _ => exact absurd rfl (hb.ne_none_of_noNormal hn)
    | some n =>
      obtain ⟨B, KB, h1⟩ : ∃ B KB, EmbE J P cfg own rv (XS.push x Γ) b A KA B KB := by
        cases he with
        | scope h1 _ _ => exact ⟨_, _, h1⟩
        | scopeX _ h1 => exact ⟨_, _, h1⟩
      obtain ⟨T, KT, q1, ht, w1, s1⟩ := ih h1
      rw [tgt_push] at ht
      rw [exitOps_push ht] at s1
      exact ⟨T, KT, q1, ht, w1, by
        simpa only [endOps, ho, Bool.false_eq_true, ite_false, List.append_assoc] using s1⟩
  | iteT _ ih =>
    intro Γ A C KA KC he; cases he with
    | ite w1 h1 _ _ => simpa using (ih h1).pre w1 (ShRun.nil _ _)
  | iteF _ ih =>
    intro Γ A C KA KC he; cases he with
    | ite _ _ w2 h2 => simpa using (ih h2).pre w2 (ShRun.nil _ _)
  | whileExit =>
    intro Γ A C KA KC he; cases he with
    | «while» hle _ _ w2 => exact ⟨[], w2, (ShRun.nil _ _).weaken hle (SZ.le_refl _)⟩
  | whileRound _ _ ihs ihw =>
    intro Γ A C KA KC he
    cases he with
    | «while» hle w1 hs w2 =>
      obtain ⟨q1, wq1, s1⟩ := ihs hs
      have h2 := ihw (.while (SZ.le_refl _) w1 hs w2)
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
      obtain ⟨q1, wq1, s1⟩ := ihs hs
      have h2 := ihl (.loop (C := C) (KC := KC) (SZ.le_refl _) w1 hs)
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
  | mid _ _ => intro Γ A C KA KC he; cases he
  | dtor _ _ => intro Γ A C KA KC he; cases he
  | block _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 => have h := ih h1; exact h
  | blockX0 _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 =>
      obtain ⟨T, KT, q, ht, w, s⟩ := ih h1
      simp only [tgt, List.getElem?_cons_zero, Option.map_some, Option.some.injEq,
        Prod.mk.injEq] at ht
      obtain ⟨rfl, rfl⟩ := ht
      exact ⟨q, w, by simpa [exitOps] using s⟩
  | blockX _ ih =>
    intro Γ A C KA KC he; cases he with
    | block h1 =>
      obtain ⟨T, KT, q, ht, w, s⟩ := ih h1
      exact ⟨T, KT, q, by simpa [tgt] using ht, w, by simpa [exitOps] using s⟩
  | exit =>
    intro Γ A C KA KC he; cases he with
    | exit ht hw hs => exact ⟨_, _, _, ht, hw, by simpa using hs⟩
  | assignExpr =>
    intro Γ A C KA KC he; cases he with
    | assignExpr hw hs => exact ⟨_, hw, hs⟩
  | assignVar ho =>
    intro Γ A C KA KC he; cases he with
    | assignVar hw hs =>
      simp only [asgOps, ho, ite_true] at hs
      exact ⟨_, hw, hs⟩
  | assignVarB ho =>
    intro Γ A C KA KC he; cases he with
    | assignVar hw hs =>
      simp only [asgOps, ho, Bool.false_eq_true, ite_false] at hs
      exact ⟨_, hw, hs⟩

/-- **The emitted embedding is sound**: every lowering of the body that ends
    normally has a walk of the graph, from where the body starts to where it
    ends, whose operations shadow it. -/
theorem EmbE.sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {s : SK} {p : List D.JOp} (hl : LowK P own rv s none p) :
    ∀ {Γ : XS} {A C : Nat × Nat} {KA KC : SZ}, EmbE J P cfg own rv Γ s A KA C KC →
      ∃ q, Walk cfg A q C ∧ ShRun J KA p q KC :=
  fun he => EmbE.sound_out hl he

/-! ## The check nurl-cert's emitted positions go through -/

/-- The positions of an emitted embedding, each with the slots that may differ
    there, and each chunk's emitted operations. A block's end is the body's;
    an exit's target is its block's. A loop with no condition has a `while`'s
    positions, its head and its body's start, and no edge out. -/
inductive EAE where
  | skip
  | seq (B : Nat × Nat) (KB : SZ) (a b : EAE)
  | bind (q : List D.JOp) (B : Nat × Nat) (KB : SZ) (body : EAE)
  | scope (B : Nat × Nat) (KB : SZ) (q : List D.JOp) (body : EAE)
  | ite (A1 A2 : Nat × Nat) (a b : EAE)
  | while (B : Nat × Nat) (H : SZ) (body : EAE)
  | block (body : EAE)
  | exit (q : List D.JOp)
  | assign (q : List D.JOp)
deriving Repr

/-- One chunk, checked: its emitted operations `q` along a walk from `A` to
    `B`, shadowing the ideal `p` from `KA`, with the slots at its end within
    `KB`. -/
def chunkB (J : Bool) (cfg : D.CFG) (n : Nat) (A : Nat × Nat) (KA : SZ)
    (p q : List D.JOp) (B : Nat × Nat) (KB : SZ) : Bool :=
  wk cfg n A q B &&
    match shadowB J n KA.1 KA.2 p q with
    | some (K', Z') => K'.all (fun x => KB.1.contains x) && KB.2.all (fun x => Z'.contains x)
    | none => false

theorem chunkB_sound {J : Bool} {cfg : D.CFG} {n : Nat} {A B : Nat × Nat} {KA KB : SZ}
    {p q : List D.JOp} (h : chunkB J cfg n A KA p q B KB = true) :
    Walk cfg A q B ∧ ShRun J KA p q KB := by
  simp only [chunkB, Bool.and_eq_true] at h
  obtain ⟨hw, hs⟩ := h
  refine ⟨wk_sound hw, ?_⟩
  split at hs
  · rename_i K' Z' hK'
    simp only [Bool.and_eq_true, List.all_eq_true] at hs
    exact ShRun.weaken (shadowB_sound hK').shRun ⟨fun _ h => h, fun _ h => h⟩
      ⟨fun x hx => by simpa using hs.1 x hx, fun x hx => by simpa using hs.2 x hx⟩
  · cases hs

/-- The emitted embedding inside the blocks `Γ`, checked against the
    positions, with `n` moves allowed per walk and per shadow. -/
def embBX (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var)
    (n : Nat) : XS → SK → EAE → Nat × Nat → SZ → Nat × Nat → SZ → Bool
  | _, s, .skip, A, KA, C, KC =>
    match s with
    | .skip => A == C && SZ.leB KA KC
    | _ => false
  | Γ, s, .seq B KB ea eb, A, KA, C, KC =>
    match s with
    | .seq a b =>
      embBX J P cfg own rv n Γ a ea A KA B KB && embBX J P cfg own rv n Γ b eb B KB C KC
    | _ => false
  | Γ, s, .bind q B KB e, A, KA, C, KC =>
    match s with
    | .letNew x _ s =>
      chunkB J cfg n A KA [.new x, .jpush x x] q B KB &&
        embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letExpr x _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letView x _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letVar x y s =>
      chunkB J cfg n A KA (varOps own x y) q B KB &&
        embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letcall x f args rs k =>
      match P[f]? with
      | some fn =>
        chunkB J cfg n A KA (callOps rv fn x args rs) q B KB &&
          embBX J P cfg own rv n Γ (.scope x (.seq .skip k)) e B KB C KC
      | none => false
    | _ => false
  | Γ, s, .scope B KB q e, A, KA, C, KC =>
    match s with
    | .scope x s =>
      if s.noNormal then embBX J P cfg own rv n (XS.push x Γ) s e A KA B KB
      else embBX J P cfg own rv n (XS.push x Γ) s e A KA B KB &&
        chunkB J cfg n B KB (endOps own x) q C KC
    | _ => false
  | Γ, s, .ite A1 A2 ea eb, A, KA, C, KC =>
    match s with
    | .ite _ a b =>
      wk cfg n A [] A1 && embBX J P cfg own rv n Γ a ea A1 KA C KC && wk cfg n A [] A2 &&
        embBX J P cfg own rv n Γ b eb A2 KA C KC
    | _ => false
  | Γ, s, .while B H e, A, KA, C, KC =>
    match s with
    | .while _ s =>
      SZ.leB KA H && KC == H && wk cfg n A [] B && embBX J P cfg own rv n Γ s e B H A H &&
        wk cfg n A [] C
    | .loop s => SZ.leB KA H && wk cfg n A [] B && embBX J P cfg own rv n Γ s e B H A H
    | _ => false
  | Γ, s, .block e, A, KA, C, KC =>
    match s with
    | .block s => embBX J P cfg own rv n (⟨C, KC, []⟩ :: Γ) s e A KA C KC
    | _ => false
  | Γ, s, .exit q, A, KA, _, _ =>
    match s with
    | .exit k =>
      match tgt Γ k with
      | some (T, KT) => chunkB J cfg n A KA (exitOps own Γ k) q T KT
      | none => false
    | _ => false
  | _, s, .assign q, A, KA, C, KC =>
    match s with
    | .assignExpr _ _ => chunkB J cfg n A KA [] q C KC
    | .assignVar x y => chunkB J cfg n A KA (asgOps own x y) q C KC
    | _ => false

/-- **The check is sound**: positions it accepts embed the body. -/
theorem embBX_sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {n : Nat} :
    ∀ {e : EAE} {Γ : XS} {s : SK} {A C : Nat × Nat} {KA KC : SZ},
      embBX J P cfg own rv n Γ s e A KA C KC = true → EmbE J P cfg own rv Γ s A KA C KC := by
  intro e
  induction e with
  | skip =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    have h : (A == C && SZ.leB KA KC) = true := h
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨rfl, hle⟩ := h
    exact .skip (SZ.leB_sound hle)
  | seq B KB ea eb iha ihb =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i a b
    have h : (embBX J P cfg own rv n Γ a ea A KA B KB &&
        embBX J P cfg own rv n Γ b eb B KB C KC) = true := h
    simp only [Bool.and_eq_true] at h
    exact .seq (iha h.1) (ihb h.2)
  | bind q B KB e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case letNew x t b =>
      have h : (chunkB J cfg n A KA [.new x, .jpush x x] q B KB &&
          embBX J P cfg own rv n Γ (.scope x b) e B KB C KC) = true := h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letNew hw hs (ih h.2)
    case letExpr x e0 b =>
      have h : (chunkB J cfg n A KA [.put x] q B KB &&
          embBX J P cfg own rv n Γ (.scope x b) e B KB C KC) = true := h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letExpr hw hs (ih h.2)
    case letView x y b =>
      have h : (chunkB J cfg n A KA [.put x] q B KB &&
          embBX J P cfg own rv n Γ (.scope x b) e B KB C KC) = true := h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letView hw hs (ih h.2)
    case letVar x y b =>
      have h : (chunkB J cfg n A KA (varOps own x y) q B KB &&
          embBX J P cfg own rv n Γ (.scope x b) e B KB C KC) = true := h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letVar hw hs (ih h.2)
    case letcall x f args rs k =>
      cases hf : P[f]? with
      | none =>
        have h : (match P[f]? with
          | some fn => chunkB J cfg n A KA (callOps rv fn x args rs) q B KB &&
              embBX J P cfg own rv n Γ (.scope x (.seq .skip k)) e B KB C KC
          | none => false) = true := h
        rw [hf] at h; cases h
      | some fn =>
        have h : (match P[f]? with
          | some fn => chunkB J cfg n A KA (callOps rv fn x args rs) q B KB &&
              embBX J P cfg own rv n Γ (.scope x (.seq .skip k)) e B KB C KC
          | none => false) = true := h
        rw [hf] at h
        simp only [Bool.and_eq_true] at h
        obtain ⟨hw, hs⟩ := chunkB_sound h.1
        exact .letcall hf hw hs (ih h.2)
  | scope B KB q e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i x b
    have h : (if b.noNormal then embBX J P cfg own rv n (XS.push x Γ) b e A KA B KB
      else embBX J P cfg own rv n (XS.push x Γ) b e A KA B KB &&
        chunkB J cfg n B KB (endOps own x) q C KC) = true := h
    cases hn : b.noNormal
    · simp only [hn, Bool.false_eq_true, ite_false, Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.2
      exact .scope (ih h.1) hw hs
    · simp only [hn, ite_true] at h
      exact .scopeX hn (ih h)
  | ite A1 A2 ea eb iha ihb =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i c a b
    have h : (wk cfg n A [] A1 && embBX J P cfg own rv n Γ a ea A1 KA C KC && wk cfg n A [] A2 &&
        embBX J P cfg own rv n Γ b eb A2 KA C KC) = true := h
    simp only [Bool.and_eq_true] at h
    exact .ite (wk_sound h.1.1.1) (iha h.1.1.2) (wk_sound h.1.2) (ihb h.2)
  | «while» B H e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case «while» c b =>
      have h : (SZ.leB KA H && KC == H && wk cfg n A [] B && embBX J P cfg own rv n Γ b e B H A H &&
          wk cfg n A [] C) = true := h
      simp only [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨⟨⟨⟨hle, rfl⟩, h1⟩, h2⟩, h3⟩ := h
      exact .while (SZ.leB_sound hle) (wk_sound h1) (ih h2) (wk_sound h3)
    case loop b =>
      have h : (SZ.leB KA H && wk cfg n A [] B && embBX J P cfg own rv n Γ b e B H A H) = true := h
      simp only [Bool.and_eq_true] at h
      exact .loop (SZ.leB_sound h.1.1) (wk_sound h.1.2) (ih h.2)
  | block e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    exact .block (ih h)
  | exit q =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i k
    have h : (match tgt Γ k with
      | some (T, KT) => chunkB J cfg n A KA (exitOps own Γ k) q T KT
      | none => false) = true := h
    cases ht : tgt Γ k with
    | none => rw [ht] at h; cases h
    | some T =>
      obtain ⟨T, KT⟩ := T
      rw [ht] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .exit ht hw hs
  | assign q =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case assignExpr =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .assignExpr hw hs
    case assignVar =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .assignVar hw hs

/-- The emitted embedding of a whole body, checked against the positions,
    with `n` moves allowed per walk and per shadow: no block around it. -/
def embBE (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var)
    (n : Nat) (s : SK) (e : EAE) (A : Nat × Nat) (KA : SZ) (C : Nat × Nat) (KC : SZ) : Bool :=
  embBX J P cfg own rv n [] s e A KA C KC

/-- **The check is sound**: positions it accepts embed the body. -/
theorem embBE_sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {n : Nat} {s : SK} {e : EAE} {A C : Nat × Nat} {KA KC : SZ}
    (h : embBE J P cfg own rv n s e A KA C KC = true) : EmbE J P cfg own rv [] s A KA C KC :=
  embBX_sound h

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
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {cfg : D.CFG} {b0 : D.Block} (hb0 : cfg[0]? = some b0)
    (hchk : ∀ ops, D.PathPre cfg 0 ops → D.runJCPreF ops D.JState.init = true)
    {J : Bool} {s : SK} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ}
    (he : EmbE J P cfg own rv [] s (0, 0) ([], Z0) C KC) (hKC : ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2)
    (hJ : J = true ∨ ∀ ops, D.PathPre cfg 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P R own) (hS : ∀ x ∈ s.vars, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK own S R s m D.JState.init ownMap) :
    ∃ q b' ownMap' Dd, D.PathPre cfg 0 q ∧ runJOps q D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨p, a', ow', hlow, hpa, hra, -⟩ :=
    stepsK_low hP hrv I hI hstep hpres hrun s rfl hIs hwf hcl hS hr
  obtain ⟨q, hw, hsh⟩ := EmbE.sound hlow he
  have hpq : D.PathPre cfg 0 q := hw.toPathPre hb0
  obtain ⟨b', hqb⟩ := runJOps_of_runJCPreF (hchk q hpq)
  exact ⟨q, b', ow', dead R KC.1, hpq, hqb,
    fun d hd => by simpa using (List.mem_filter.mp hd).2,
    frameRelR_shRun hsh hKC valsMade_init (Ag.refl J [] _) (fun _ _ => rfl)
      (hJ.imp id (fun h => ⟨rfl, h q hpq⟩)) hpa hqb (hchk q hpq) hra⟩

/-! ## One check for a function

What a certificate decides for one function: the graph checker's verdict
(`checkCFG`), the positions (`embBE`, from the entry with no slot differing
and any slots promised off), the end (`endB`) and, where the
journal is not compared, that no block registers anything (`noJpushB`).
`stepsK_cert` takes these four booleans and nothing else about the graph. -/

/-- A slot that may differ at the end is a register or off on the ideal side. -/
def endB (R : List D.Slot) (KC : SZ) : Bool := KC.1.all fun x => R.contains x || KC.2.contains x

theorem endB_sound {R : List D.Slot} {KC : SZ} (h : endB R KC = true) :
    ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2 := by
  intro x hx
  have := List.all_eq_true.mp h x hx
  simpa [Bool.or_eq_true, List.contains_iff_mem] using this

/-- No block of the graph registers a slot in the journal. -/
def noJpushB (cfg : D.CFG) : Bool :=
  cfg.all fun b => b.ops.all fun o => match o with | .jpush _ _ => false | _ => true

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
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {n k : Nat} {cfg : D.CFG} {invs : List D.Abs} (hchk : D.checkCFG n cfg invs = true)
    {J : Bool} {s : SK} {e : EAE} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ}
    (he : embBE J P cfg own rv k s e (0, 0) ([], Z0) C KC = true) (hend : endB R KC = true)
    (hJ : (J || noJpushB cfg) = true)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P R own) (hS : ∀ x ∈ s.vars, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK own S R s m D.JState.init ownMap) :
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
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {n k : Nat} {cfg : D.CFG} {invs : List D.Abs} (hchk : D.checkCFG n cfg invs = true)
    {sm : D.SlotMap} (hl : D.Lowers sm = true)
    {J : Bool} {s : SK} {e : EAE} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ}
    (he : embBE J P (cfg.ren sm.φ) own rv k s e (0, 0) ([], Z0) C KC = true)
    (hend : endB R KC = true) (hJ : (J || noJpushB (cfg.ren sm.φ)) = true)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P R own) (hS : ∀ x ∈ s.vars, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK own S R s m D.JState.init ownMap) :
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

/-- The owning scope end below, on a graph whose extractor numbered the
    variable's slot `1` (slot `0` is another): through the map, the same
    positions are accepted; read without the map, they are not. -/
example : D.Lowers ⟨2, [7, 0]⟩ = true := by decide
example : embBE true []
    (D.CFG.ren (D.SlotMap.φ ⟨2, [7, 0]⟩) [⟨[.jpush 1 1, .new 1, .jforget 1, .dropForce 1], [], true⟩])
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 2) ([], []) [.jforget 0, .dropForce 0] .skip))
    (0, 0) ([], []) (0, 4) ([0], [0]) = true := by decide
example : embBE true [] [⟨[.jpush 1 1, .new 1, .jforget 1, .dropForce 1], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 2) ([], []) [.jforget 0, .dropForce 0] .skip))
    (0, 0) ([], []) (0, 4) ([0], [0]) = false := by decide

/-! ## Bodies checked against a graph

`let x = new; drop x` in one block, the emitted scope end `jforget x;
dropForce x` (the slot still owns), and the registration ahead of `new`. The
slot differs at the end, its flag set on the emitted side, off on the ideal
one: a dead slot, as `stepsK_emb` takes it. -/

example : embBE true [] [⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 2) ([], []) [.jforget 0, .dropForce 0] .skip))
    (0, 0) ([], []) (0, 4) ([0], [0]) = true := by decide

/-- A scope end that frees nothing where the slot still owns is refused. -/
example : embBE true [] [⟨[.jpush 0 0, .new 0, .jforget 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip)
    (.bind [.jpush 0 0, .new 0] (0, 2) ([], []) (.scope (0, 2) ([], []) [.jforget 0] .skip))
    (0, 0) ([], []) (0, 3) ([0], []) = false := by decide

/-- `let x = new; let y = x`: `y`'s scope end frees the block (`dropForce`),
    and `x`'s, the slot handed on, has no `drop`: its flag is off from the
    move on (`Shadow.gone`). -/
example : embBE true []
    [⟨[.jpush 0 0, .new 0, .copy 1 0, .off 0, .jpush 1 1, .jforget 1, .dropForce 1,
      .jforget 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) (.letVar 1 0 .skip))
    (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 7) ([1], [1, 0]) [.jforget 0]
        (.bind [.copy 1 0, .off 0, .jpush 1 1] (0, 5) ([], [0])
          (.scope (0, 5) ([], [0]) [.jforget 1, .dropForce 1] .skip))))
    (0, 0) ([], []) (0, 8) ([0, 1], [0, 1]) = true := by decide

/-- The same scope end where `y` is bound from another slot (`let y = z`) is
    refused: `x` was not handed on, so its flag may be set. -/
example : embBE true []
    [⟨[.jpush 0 0, .new 0, .copy 1 2, .off 2, .jpush 1 1, .jforget 1, .dropForce 1,
      .jforget 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) (.letVar 1 2 .skip))
    (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 7) ([1], [2]) [.jforget 0]
        (.bind [.copy 1 2, .off 2, .jpush 1 1] (0, 5) ([], [2])
          (.scope (0, 5) ([], [2]) [.jforget 1, .dropForce 1] .skip))))
    (0, 0) ([], []) (0, 8) ([0, 1], []) = false := by decide

/-- `while c { let x = new }`: the loop's head (block `0`) promises
    `([0], [0])`, slot `0` dead after each round (`dropForce` leaves its flag
    set, the ideal run's is off) and off before the first, as every flag
    starts. Each round makes `0` afresh and returns to the head's promise. -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [0], true⟩,
      ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.while (.lit 1) (.letNew 0 (.vec .int) .skip))
    (.while (1, 0) ([0], [0])
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [.jforget 0, .dropForce 0] .skip)))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = true := by decide

/-- The same loop entered with no promise that slot `0` is off is refused:
    with no round at all, the head's promise would not hold. -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [0], true⟩,
      ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.while (.lit 1) (.letNew 0 (.vec .int) .skip))
    (.while (1, 0) ([0], [0])
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [.jforget 0, .dropForce 0] .skip)))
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
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [.jforget 0, .dropForce 0] .skip))
      .skip)
    (0, 0) ([], [0]) (3, 0) ([0], [0]) = true := by decide

/-- The same branch entered with no promise that slot `0` is off is refused:
    the empty arm cannot promise it off at the join. -/
example : embBE true []
    [⟨[], [1, 2], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [3], true⟩,
      ⟨[], [3], true⟩, ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.ite (.lit 1) (.letNew 0 (.vec .int) .skip) .skip)
    (.ite (1, 0) (3, 0)
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [.jforget 0, .dropForce 0] .skip))
      .skip)
    (0, 0) ([], []) (3, 0) ([0], [0]) = false := by decide

/-! ## Blocks, exits and assignments

A function body as nurl-cert emits it is a block, left by an exit after the
result's assignment. The block's end is where the exit lands. -/

/-- `{ r = 0; ^ }`: the assignment and the exit run no operation. -/
example : embBE true [] [⟨[], [], true⟩]
    (fun _ => false) (fun _ => none) 8 (.block (.seq (.assignExpr 2 (.lit 0)) (.exit 0)))
    (.block (.seq (0, 0) ([], []) (.assign []) (.exit [])))
    (0, 0) ([], []) (0, 0) ([], []) = true := by decide

/-- `{ let x = new; r = 0; ^ }`: the exit leaves `x`'s scope, so its emitted
    operations shadow `x`'s end (`jforget x; dropForce x` against the ideal
    `jforget x; drop x; off x`) on the way to the block's end, which promises
    `x` dead. The scope's body cannot end normally (`SK.noNormal`), so its
    own end is never reached and is not checked. -/
example : embBE true [] [⟨[.jpush 0 0, .new 0, .jforget 0, .dropForce 0], [], true⟩]
    (fun x => x == 0) (fun _ => none) 8
    (.block (.letNew 0 (.vec .int) (.seq (.assignExpr 2 (.lit 0)) (.exit 0))))
    (.block (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 2) ([], []) [.jforget 0, .dropForce 0]
        (.seq (0, 2) ([], []) (.assign []) (.exit [.jforget 0, .dropForce 0])))))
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
    (.block (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 2) ([], []) [.jforget 0, .dropForce 0]
        (.ite (0, 2) (0, 2) (.seq (0, 2) ([], []) (.assign []) (.exit [.jforget 0, .dropForce 0]))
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
    (.block (.bind [.jpush 0 0, .new 0] (0, 2) ([], [])
      (.scope (0, 2) ([], []) [.jforget 0, .dropForce 0]
        (.ite (0, 2) (0, 2) (.seq (0, 2) ([], []) (.assign []) (.exit [.jforget 0]))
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
    (.block (.while (1, 0) ([0], [0]) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [.jforget 0, .dropForce 0]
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
    (.block (.while (1, 0) ([0], [0]) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [.jforget 0, .dropForce 0]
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
    (.block (.while (1, 0) ([0], [0]) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [] (.exit [.jforget 0, .dropForce 0]))))))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = true := by decide

/-- The same loop whose `break` does not drop `x` is refused. -/
example : embBE true []
    [⟨[], [1], true⟩, ⟨[.jpush 0 0, .new 0, .jforget 0], [2], true⟩, ⟨[], [], true⟩]
    (fun _ => true) (fun _ => none) 8
    (.block (.loop (.block (.letNew 0 (.vec .int) (.exit 1)))))
    (.block (.while (1, 0) ([0], [0]) (.block
      (.bind [.jpush 0 0, .new 0] (1, 2) ([], [])
        (.scope (1, 2) ([], []) [] (.exit [.jforget 0]))))))
    (0, 0) ([], [0]) (2, 0) ([0], [0]) = false := by decide

end D.Tie
