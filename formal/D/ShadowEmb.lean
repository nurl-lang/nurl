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

/-- `EmbE J P cfg own rv s A KA C KC`: the body `s` sits in the graph from
    `A` to `C`, each chunk's emitted operations along a walk shadowing its
    ideal chunk, from the slots `KA` that may differ at `A` to `KC` at `C`. -/
inductive EmbE (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var) :
    SK → Nat × Nat → SZ → Nat × Nat → SZ → Prop
  | skip {A : Nat × Nat} {K K' : SZ} : SZ.le K K' → EmbE J P cfg own rv .skip A K A K'
  | seq {a b : SK} {A B C : Nat × Nat} {KA KB KC : SZ} :
      EmbE J P cfg own rv a A KA B KB → EmbE J P cfg own rv b B KB C KC →
      EmbE J P cfg own rv (.seq a b) A KA C KC
  | letNew {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.new x, .jpush x x] q KB →
      EmbE J P cfg own rv (.scope x s) B KB C KC → EmbE J P cfg own rv (.letNew x t s) A KA C KC
  | letExpr {x : Var} {e : Expr} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.put x] q KB →
      EmbE J P cfg own rv (.scope x s) B KB C KC → EmbE J P cfg own rv (.letExpr x e s) A KA C KC
  | letVar {x y : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA (varOps own x y) q KB →
      EmbE J P cfg own rv (.scope x s) B KB C KC → EmbE J P cfg own rv (.letVar x y s) A KA C KC
  | scope {x : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      EmbE J P cfg own rv s A KA B KB → Walk cfg B q C → ShRun J KB (endOps own x) q KC →
      EmbE J P cfg own rv (.scope x s) A KA C KC
  | ite {c : Expr} {a b : SK} {A A1 A2 C : Nat × Nat} {K KC : SZ} :
      Walk cfg A [] A1 → EmbE J P cfg own rv a A1 K C KC →
      Walk cfg A [] A2 → EmbE J P cfg own rv b A2 K C KC →
      EmbE J P cfg own rv (.ite c a b) A K C KC
  | while {c : Expr} {s : SK} {A B C : Nat × Nat} {K H : SZ} :
      SZ.le K H → Walk cfg A [] B → EmbE J P cfg own rv s B H A H → Walk cfg A [] C →
      EmbE J P cfg own rv (.while c s) A K C H
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {A B C : Nat × Nat}
      {KA KB KC : SZ} {q : List D.JOp} :
      P[f]? = some fn → Walk cfg A q B → ShRun J KA (callOps rv fn x args rs) q KB →
      EmbE J P cfg own rv (.scope x (.seq .skip k)) B KB C KC →
      EmbE J P cfg own rv (.letcall x f args rs k) A KA C KC

/-- **The emitted embedding is sound**: every lowering of the body has a walk
    of the graph, from where the body starts to where it ends, whose
    operations shadow it. -/
theorem EmbE.sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {s : SK} {p : List D.JOp} (hl : LowK P own rv s p) :
    ∀ {A C : Nat × Nat} {KA KC : SZ}, EmbE J P cfg own rv s A KA C KC →
      ∃ q, Walk cfg A q C ∧ ShRun J KA p q KC := by
  induction hl with
  | skip =>
    intro A C KA KC he
    cases he with
    | skip hle => exact ⟨[], .refl, (ShRun.nil _ _).weaken (SZ.le_refl _) hle⟩
  | seq _ _ iha ihb =>
    intro A C KA KC he; cases he with
    | seq h1 h2 =>
      obtain ⟨q1, w1, s1⟩ := iha h1
      obtain ⟨q2, w2, s2⟩ := ihb h2
      exact ⟨q1 ++ q2, w1.trans w2, s1.append s2⟩
  | letNew _ ih =>
    intro A C KA KC he; cases he with
    | letNew hw hs h2 =>
      obtain ⟨q2, w2, s2⟩ := ih h2
      exact ⟨_, hw.trans w2, by simpa using hs.append s2⟩
  | letExpr _ ih =>
    intro A C KA KC he; cases he with
    | letExpr hw hs h2 =>
      obtain ⟨q2, w2, s2⟩ := ih h2
      exact ⟨_, hw.trans w2, by simpa using hs.append s2⟩
  | letVar ho _ ih =>
    intro A C KA KC he; cases he with
    | letVar hw hs h2 =>
      obtain ⟨q2, w2, s2⟩ := ih h2
      simp only [varOps, ho, ite_true] at hs
      exact ⟨_, hw.trans w2, by simpa using hs.append s2⟩
  | letVarB ho _ ih =>
    intro A C KA KC he; cases he with
    | letVar hw hs h2 =>
      obtain ⟨q2, w2, s2⟩ := ih h2
      simp only [varOps, ho, Bool.false_eq_true, ite_false] at hs
      exact ⟨_, hw.trans w2, by simpa using hs.append s2⟩
  | scope ho _ ih =>
    intro A C KA KC he; cases he with
    | scope h1 hw hs =>
      obtain ⟨q1, w1, s1⟩ := ih h1
      simp only [endOps, ho, ite_true] at hs
      exact ⟨_, w1.trans hw, s1.append hs⟩
  | scopeB ho _ ih =>
    intro A C KA KC he; cases he with
    | scope h1 hw hs =>
      obtain ⟨q1, w1, s1⟩ := ih h1
      simp only [endOps, ho, Bool.false_eq_true, ite_false] at hs
      exact ⟨_, w1.trans hw, s1.append hs⟩
  | iteT _ ih =>
    intro A C KA KC he; cases he with
    | ite w1 h1 _ _ =>
      obtain ⟨q, w, s⟩ := ih h1
      exact ⟨q, w1.trans w, s⟩
  | iteF _ ih =>
    intro A C KA KC he; cases he with
    | ite _ _ w2 h2 =>
      obtain ⟨q, w, s⟩ := ih h2
      exact ⟨q, w2.trans w, s⟩
  | whileExit =>
    intro A C KA KC he; cases he with
    | «while» hle _ _ w2 => exact ⟨[], w2, (ShRun.nil _ _).weaken hle (SZ.le_refl _)⟩
  | whileRound _ _ ihs ihw =>
    intro A C KA KC he
    cases he with
    | «while» hle w1 hs w2 =>
      obtain ⟨q1, wq1, s1⟩ := ihs hs
      obtain ⟨q2, wq2, s2⟩ := ihw (.while (SZ.le_refl _) w1 hs w2)
      exact ⟨q1 ++ q2, (w1.trans wq1).trans wq2,
        (s1.weaken hle (SZ.le_refl _)).append s2⟩
  | letcall hf _ ih =>
    intro A C KA KC he; cases he with
    | letcall hf' hw hs h2 =>
      rw [hf] at hf'; cases hf'
      obtain ⟨q2, w2, s2⟩ := ih h2
      refine ⟨_, hw.trans w2, ?_⟩
      have := hs.append s2
      simpa [callOps, List.append_assoc] using this
  | mid _ _ => intro A C KA KC he; cases he
  | dtor _ _ => intro A C KA KC he; cases he

/-! ## The check nurl-cert's emitted positions go through -/

/-- The positions of an emitted embedding, each with the slots that may differ
    there, and each chunk's emitted operations. -/
inductive EAE where
  | skip
  | seq (B : Nat × Nat) (KB : SZ) (a b : EAE)
  | bind (q : List D.JOp) (B : Nat × Nat) (KB : SZ) (body : EAE)
  | scope (B : Nat × Nat) (KB : SZ) (q : List D.JOp) (body : EAE)
  | ite (A1 A2 : Nat × Nat) (a b : EAE)
  | while (B : Nat × Nat) (H : SZ) (body : EAE)
deriving DecidableEq, Repr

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

/-- The emitted embedding, checked against the positions, with `n` moves
    allowed per walk and per shadow. -/
def embBE (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var)
    (n : Nat) : SK → EAE → Nat × Nat → SZ → Nat × Nat → SZ → Bool
  | .skip, .skip, A, KA, C, KC => A == C && SZ.leB KA KC
  | .seq a b, .seq B KB ea eb, A, KA, C, KC =>
    embBE J P cfg own rv n a ea A KA B KB && embBE J P cfg own rv n b eb B KB C KC
  | .letNew x _ s, .bind q B KB e, A, KA, C, KC =>
    chunkB J cfg n A KA [.new x, .jpush x x] q B KB && embBE J P cfg own rv n (.scope x s) e B KB C KC
  | .letExpr x _ s, .bind q B KB e, A, KA, C, KC =>
    chunkB J cfg n A KA [.put x] q B KB && embBE J P cfg own rv n (.scope x s) e B KB C KC
  | .letVar x y s, .bind q B KB e, A, KA, C, KC =>
    chunkB J cfg n A KA (varOps own x y) q B KB && embBE J P cfg own rv n (.scope x s) e B KB C KC
  | .scope x s, .scope B KB q e, A, KA, C, KC =>
    embBE J P cfg own rv n s e A KA B KB && chunkB J cfg n B KB (endOps own x) q C KC
  | .ite _ a b, .ite A1 A2 ea eb, A, KA, C, KC =>
    wk cfg n A [] A1 && embBE J P cfg own rv n a ea A1 KA C KC && wk cfg n A [] A2 &&
      embBE J P cfg own rv n b eb A2 KA C KC
  | .while _ s, .while B H e, A, KA, C, KC =>
    SZ.leB KA H && KC == H && wk cfg n A [] B && embBE J P cfg own rv n s e B H A H &&
      wk cfg n A [] C
  | .letcall x f args rs k, .bind q B KB e, A, KA, C, KC =>
    match P[f]? with
    | some fn =>
      chunkB J cfg n A KA (callOps rv fn x args rs) q B KB &&
        embBE J P cfg own rv n (.scope x (.seq .skip k)) e B KB C KC
    | none => false
  | _, _, _, _, _, _ => false

/-- **The check is sound**: positions it accepts embed the body. -/
theorem embBE_sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {n : Nat} :
    ∀ {s : SK} {e : EAE} {A C : Nat × Nat} {KA KC : SZ},
      embBE J P cfg own rv n s e A KA C KC = true → EmbE J P cfg own rv s A KA C KC
  | .skip, .skip, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨rfl, hle⟩ := h; exact .skip (SZ.leB_sound hle)
  | .seq a b, .seq B KB ea eb, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true] at h
    exact .seq (embBE_sound h.1) (embBE_sound h.2)
  | .letNew x t s, .bind q B KB e, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true] at h
    obtain ⟨hw, hs⟩ := chunkB_sound h.1
    exact .letNew hw hs (embBE_sound h.2)
  | .letExpr x ex s, .bind q B KB e, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true] at h
    obtain ⟨hw, hs⟩ := chunkB_sound h.1
    exact .letExpr hw hs (embBE_sound h.2)
  | .letVar x y s, .bind q B KB e, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true] at h
    obtain ⟨hw, hs⟩ := chunkB_sound h.1
    exact .letVar hw hs (embBE_sound h.2)
  | .scope x s, .scope B KB q e, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true] at h
    obtain ⟨hw, hs⟩ := chunkB_sound h.2
    exact .scope (embBE_sound h.1) hw hs
  | .ite c a b, .ite A1 A2 ea eb, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true] at h
    exact .ite (wk_sound h.1.1.1) (embBE_sound h.1.1.2) (wk_sound h.1.2) (embBE_sound h.2)
  | .while c s, .while B H e, A, C, KA, KC, h => by
    simp only [embBE, Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨⟨⟨hle, rfl⟩, h1⟩, h2⟩, h3⟩ := h
    exact .while (SZ.leB_sound hle) (wk_sound h1) (embBE_sound h2) (wk_sound h3)
  | .letcall x f args rs k, .bind q B KB e, A, C, KA, KC, h => by
    simp only [embBE] at h
    cases hf : P[f]? with
    | none => rw [hf] at h; cases h
    | some fn =>
      rw [hf] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letcall hf hw hs (embBE_sound h.2)
  | .skip, .seq .., _, _, _, _, h | .skip, .bind .., _, _, _, _, h
  | .skip, .scope .., _, _, _, _, h | .skip, .ite .., _, _, _, _, h
  | .skip, .while .., _, _, _, _, h => by simp [embBE] at h
  | .seq .., .skip, _, _, _, _, h | .seq .., .bind .., _, _, _, _, h
  | .seq .., .scope .., _, _, _, _, h | .seq .., .ite .., _, _, _, _, h
  | .seq .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .letNew .., .skip, _, _, _, _, h | .letNew .., .seq .., _, _, _, _, h
  | .letNew .., .scope .., _, _, _, _, h | .letNew .., .ite .., _, _, _, _, h
  | .letNew .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .letExpr .., .skip, _, _, _, _, h | .letExpr .., .seq .., _, _, _, _, h
  | .letExpr .., .scope .., _, _, _, _, h | .letExpr .., .ite .., _, _, _, _, h
  | .letExpr .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .letVar .., .skip, _, _, _, _, h | .letVar .., .seq .., _, _, _, _, h
  | .letVar .., .scope .., _, _, _, _, h | .letVar .., .ite .., _, _, _, _, h
  | .letVar .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .scope .., .skip, _, _, _, _, h | .scope .., .seq .., _, _, _, _, h
  | .scope .., .bind .., _, _, _, _, h | .scope .., .ite .., _, _, _, _, h
  | .scope .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .ite .., .skip, _, _, _, _, h | .ite .., .seq .., _, _, _, _, h
  | .ite .., .bind .., _, _, _, _, h | .ite .., .scope .., _, _, _, _, h
  | .ite .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .while .., .skip, _, _, _, _, h | .while .., .seq .., _, _, _, _, h
  | .while .., .bind .., _, _, _, _, h | .while .., .scope .., _, _, _, _, h
  | .while .., .ite .., _, _, _, _, h => by simp [embBE] at h
  | .letcall .., .skip, _, _, _, _, h | .letcall .., .seq .., _, _, _, _, h
  | .letcall .., .scope .., _, _, _, _, h | .letcall .., .ite .., _, _, _, _, h
  | .letcall .., .while .., _, _, _, _, h => by simp [embBE] at h
  | .mid .., _, _, _, _, _, h | .dtor .., _, _, _, _, _, h => by simp [embBE] at h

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
    (he : EmbE J P cfg own rv s (0, 0) ([], Z0) C KC) (hKC : ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2)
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

end D.Tie
