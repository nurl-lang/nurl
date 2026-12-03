module

public import D.HandOver

@[expose] public section

/-!
# A body's lowering inside an extracted graph (AGORA-1100, step 2c-iv)

The extracted graph is the compiler's, not a lowering Lean builds, so it is
related to the body by an embedding the extractor will emit.

`Walk cfg P os Q`: from the position `P` (a block and an offset in its
operations) the graph runs exactly `os` and stands at `Q`. It steps over
one operation, or, at a block's end, takes an edge to a successor's start.
A walk from a block's start is a finite execution of the graph
(`Walk.toPathPre`), the paths `D.checkCFG_prefix_sound` covers.

`LowKO P own rv s p` is one way through a source body `s` in the graph's order.
A `sink` argument is loaded into its register where the IR loads it and
sunk at the call (`loadsR`, `sinksR`, D/HandOver.lean). The own bit of each
binding is the one `own` gives it, the compiler's drop flag. An owning
binding is registered in the panic journal and forgotten before its drop;
a borrowing one is neither.

`Emb cfg own s P Q` places `s` in the graph: each binding's operations
along a walk, each branch's arms from the branch, each loop's body from its
head back to it. `Emb.sound`: every way through `s` in the graph's order is
a walk from `P` to `Q`.

`embB` checks the positions nurl-cert emits (`EA`) by evaluation, searching
each walk within a bound (`wk`); what it accepts is an embedding
(`embB_sound`). A2's invariant fixes the own bit by the typing (`ownBit_iff_mode`):
a slot is an owning one exactly when its binding's mode owns its slot. Still
to come: nurl-cert emitting the positions, and that a binding keeps its mode
through its scope, so the run's own bits are `own`'s.

A call's owned result may come through a register `v` (`rv x = some v`):
the extractor makes its block there and copies it into the binding
(`resOpsV`: `new v; copy x v; off v`). Up to the register, which
`FrameRelR` wipes, that leaves the frame as the result's `new` on its
binding does (`resOpsV_run`, `resOpsO_run`).
-/

namespace D.Tie

open A2 A3

/-- `Walk cfg P os Q`: from `P` the graph runs exactly `os` and stands at `Q`. -/
inductive Walk (cfg : D.CFG) : Nat × Nat → List D.JOp → Nat × Nat → Prop
  | refl {p : Nat × Nat} : Walk cfg p [] p
  | op {i k : Nat} {b : D.Block} {o : D.JOp} {os : List D.JOp} {q : Nat × Nat} :
      cfg[i]? = some b → b.ops[k]? = some o → Walk cfg (i, k + 1) os q →
      Walk cfg (i, k) (o :: os) q
  | edge {i k j : Nat} {b bj : D.Block} {os : List D.JOp} {q : Nat × Nat} :
      cfg[i]? = some b → k = b.ops.length → j ∈ b.succs → cfg[j]? = some bj →
      Walk cfg (j, 0) os q → Walk cfg (i, k) os q

theorem Walk.trans {cfg : D.CFG} {p q r : Nat × Nat} {a b : List D.JOp}
    (h1 : Walk cfg p a q) (h2 : Walk cfg q b r) : Walk cfg p (a ++ b) r := by
  induction h1 with
  | refl => exact h2
  | op hi hk _ ih => exact .op hi hk (ih h2)
  | edge hi hk hj hbj _ ih => exact .edge hi hk hj hbj (ih h2)

/-- A walk from inside a block, after the first `k` operations of it, is the
    rest of a finite execution from the block's start. -/
theorem Walk.toPathPre' {cfg : D.CFG} {p q : Nat × Nat} {os : List D.JOp}
    (h : Walk cfg p os q) :
    ∀ {b : D.Block}, cfg[p.1]? = some b → p.2 ≤ b.ops.length →
      D.PathPre cfg p.1 (b.ops.take p.2 ++ os) := by
  induction h with
  | @refl p =>
    intro b hb _
    rw [List.append_nil]
    exact .stop hb (List.take_prefix _ _)
  | @op i k b o os q hi hk _ ih =>
    intro b' hb' _
    rw [hi] at hb'; cases hb'
    have hlt : k < b.ops.length := (List.getElem?_eq_some_iff.mp hk).1
    have h := ih hi hlt
    rw [List.take_add_one, hk] at h
    simpa using h
  | @edge i k j b bj os q hi hk hj hbj _ ih =>
    intro b' hb' _
    rw [hi] at hb'; cases hb'
    have h := ih hbj (Nat.zero_le _)
    simp only [List.take_zero, List.nil_append] at h
    simp only at hk ⊢
    rw [hk, List.take_length]
    exact .edge hi hj h

/-- **A walk from a block's start is a finite execution of the graph.** -/
theorem Walk.toPathPre {cfg : D.CFG} {i : Nat} {b : D.Block} (hb : cfg[i]? = some b)
    {os : List D.JOp} {q : Nat × Nat} (h : Walk cfg (i, 0) os q) : D.PathPre cfg i os := by
  simpa using h.toPathPre' hb (Nat.zero_le _)

/-- The extractor's shape for an owned call result put into a binding: a
    block made on the register `v`, copied into `x`, the register's flag
    then off. -/
def resOpsV (resOwn : Bool) (x v : Var) : List D.JOp :=
  if resOwn then [.new v, .copy x v, .off v] else []

/-- **An owned result through a register** leaves the frame as the result's
    `new` on its binding does, up to the register, which `FrameRelR` wipes. -/
theorem resOpsV_run {S R : List Var} {m : Mem} {st st1 : D.JState} {ownMap : Nat → List Nat}
    {resOwn : Bool} {x v : Var} (hv : v ∈ R)
    (h1 : runJOps (resOps resOwn x) st = some st1) (hr1 : FrameRelR S R m st1 ownMap)
    (hxv : x ≠ v) :
    ∃ st2, runJOps (resOpsV resOwn x v) st = some st2 ∧ st2.jr = st1.jr ∧
      st2.lentB = st1.lentB ∧ FrameRelR S R m st2 ownMap := by
  cases hro : resOwn
  · simp only [resOps, resOpsV, hro, Bool.false_eq_true, ite_false, runJOps,
      Option.some.injEq] at h1 ⊢
    subst h1; exact ⟨st, rfl, rfl, rfl, hr1⟩
  · simp only [resOps, resOpsV, hro, ite_true, runJOps, D.stepJC, Option.bind_some,
      Option.some.injEq] at h1 ⊢
    subst h1
    obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
    have hfv : flg v = false := by
      have := hr1.regFlg v hv
      simpa [D.upd, Ne.symm hxv] using this
    refine ⟨_, rfl, rfl, rfl, ?_⟩
    have hfl : D.upd (D.upd (D.upd flg v true) x (D.upd flg v true v)) v false =
        D.upd flg x true := by
      funext t; simp only [D.upd]
      by_cases htv : t = v <;> by_cases htx : t = x <;> simp_all
    have hsc : scrub R ⟨D.upd (D.upd val v (some next)) x (D.upd val v (some next) v),
        D.upd (D.upd (D.upd flg v true) x (D.upd flg v true v)) v false, next + 1⟩ =
        scrub R ⟨D.upd val x (some next), D.upd flg x true, next + 1⟩ := by
      simp only [scrub, hfl, D.Fr.mk.injEq, and_true]
      funext t
      by_cases htR : t ∈ R
      · simp [htR]
      · have htv : t ≠ v := fun e => htR (e ▸ hv)
        simp only [htR, ite_false, D.upd]
        by_cases htx : t = x <;> simp [htx, htv]
    exact
      { disj := hr1.disj
        regFlg := fun r hr => by
          simp only at hr1 ⊢; rw [hfl]; exact hr1.regFlg r hr
        regMade := fun r hr b hb => by
          simp only [D.upd] at hb ⊢
          by_cases hrx : r = x
          · subst hrx; simp at hb; omega
          · by_cases hrv : r = v
            · subst hrv; simp [hrx] at hb; omega
            · have := hr1.regMade r hr b (by simpa [D.upd, hrx, hrv] using hb)
              simpa using this
        lentMade := hr1.lentMade
        jrIn := hr1.jrIn
        jrNodup := hr1.jrNodup
        rel := by simp only at hr1 ⊢; rw [hsc]; exact hr1.rel }

/-- A call's result operations: on the binding, or through the register
    `rv x` names. -/
def resOpsO (rv : Var → Option Var) (resOwn : Bool) (x : Var) : List D.JOp :=
  match rv x with
  | none => resOps resOwn x
  | some v => resOpsV resOwn x v

/-- Either shape of a call's result operations leaves the frame as `resOps`
    does, when the register is one of `R` and not the binding. -/
theorem resOpsO_run {S R : List Var} {m : Mem} {st st1 : D.JState} {ownMap : Nat → List Nat}
    {rv : Var → Option Var} {resOwn : Bool} {x : Var}
    (hv : ∀ v, rv x = some v → v ∈ R ∧ x ≠ v)
    (h1 : runJOps (resOps resOwn x) st = some st1) (hr1 : FrameRelR S R m st1 ownMap) :
    ∃ st2, runJOps (resOpsO rv resOwn x) st = some st2 ∧ st2.jr = st1.jr ∧
      st2.lentB = st1.lentB ∧ FrameRelR S R m st2 ownMap := by
  unfold resOpsO
  cases hx : rv x with
  | none => exact ⟨st1, h1, rfl, rfl, hr1⟩
  | some v =>
    obtain ⟨hvR, hxv⟩ := hv v hx
    exact resOpsV_run hvR h1 hr1 hxv

/-- `p` is one way through the source body `s` in the graph's order, with the
    own bit `own` gives each binding. -/
inductive LowKO (P : Prog) (own : Var → Bool) (rv : Var → Option Var) : SK → List D.JOp → Prop
  | skip : LowKO P own rv .skip []
  | seq {a b : SK} {p q : List D.JOp} :
      LowKO P own rv a p → LowKO P own rv b q → LowKO P own rv (.seq a b) (p ++ q)
  | letNew {x : Var} {t : Ty} {s : SK} {q : List D.JOp} : own x = true →
      LowKO P own rv (.scope x s) q → LowKO P own rv (.letNew x t s) (.new x :: .jpush x x :: q)
  | letExpr {x : Var} {e : Expr} {s : SK} {q : List D.JOp} : own x = false →
      LowKO P own rv (.scope x s) q → LowKO P own rv (.letExpr x e s) (.put x :: q)
  | letVar {x y : Var} {s : SK} {q : List D.JOp} : own x = true →
      LowKO P own rv (.scope x s) q →
      LowKO P own rv (.letVar x y s) (.copy x y :: .off y :: .jpush x x :: q)
  | letVarB {x y : Var} {s : SK} {q : List D.JOp} : own x = false →
      LowKO P own rv (.scope x s) q → LowKO P own rv (.letVar x y s) (.copy x y :: .off y :: q)
  | scope {x : Var} {s : SK} {p : List D.JOp} : own x = true →
      LowKO P own rv s p → LowKO P own rv (.scope x s) (p ++ [.jforget x, .drop x, .off x])
  | scopeB {x : Var} {s : SK} {p : List D.JOp} : own x = false →
      LowKO P own rv s p → LowKO P own rv (.scope x s) (p ++ [.drop x, .off x])
  | iteT {c : Expr} {a b : SK} {p : List D.JOp} : LowKO P own rv a p → LowKO P own rv (.ite c a b) p
  | iteF {c : Expr} {a b : SK} {p : List D.JOp} : LowKO P own rv b p → LowKO P own rv (.ite c a b) p
  | whileExit {c : Expr} {s : SK} : LowKO P own rv (.while c s) []
  | whileRound {c : Expr} {s : SK} {p q : List D.JOp} :
      LowKO P own rv s p → LowKO P own rv (.while c s) q → LowKO P own rv (.while c s) (p ++ q)
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {q : List D.JOp} :
      P[f]? = some fn → own x = fn.resOwn → LowKO P own rv (.scope x (.seq .skip k)) q →
      LowKO P own rv (.letcall x f args rs k)
        (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
          .panicPt :: (resOpsO rv fn.resOwn x ++ (resJ fn.resOwn x ++ q))))

/-- `Emb cfg own s P Q`: the source body `s`, its bindings' own bits read off
    `own`, sits in the graph from `P` to `Q`. -/
inductive Emb (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var) : SK → Nat × Nat → Nat × Nat → Prop
  | skip {A : Nat × Nat} : Emb P cfg own rv .skip A A
  | seq {a b : SK} {A B C : Nat × Nat} :
      Emb P cfg own rv a A B → Emb P cfg own rv b B C → Emb P cfg own rv (.seq a b) A C
  /-- a binding's operations along a walk, then its scope -/
  | letNew {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.new x, .jpush x x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letNew x t s) A C
  | letExpr {x : Var} {e : Expr} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letExpr x e s) A C
  | letVar {x y : Var} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A (if own x then [.copy x y, .off y, .jpush x x] else [.copy x y, .off y]) B →
      Emb P cfg own rv (.scope x s) B C → Emb P cfg own rv (.letVar x y s) A C
  /-- a scope's body, then the drop of its slot -/
  | scope {x : Var} {s : SK} {A B C : Nat × Nat} :
      Emb P cfg own rv s A B →
      Walk cfg B (if own x then [.jforget x, .drop x, .off x] else [.drop x, .off x]) C →
      Emb P cfg own rv (.scope x s) A C
  /-- a branch: both arms from the branch point, to the same join -/
  | ite {c : Expr} {a b : SK} {A A1 A2 C : Nat × Nat} :
      Walk cfg A [] A1 → Emb P cfg own rv a A1 C → Walk cfg A [] A2 → Emb P cfg own rv b A2 C →
      Emb P cfg own rv (.ite c a b) A C
  /-- a loop: from its head the body back to the head, or the exit -/
  | while {c : Expr} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [] B → Emb P cfg own rv s B A → Walk cfg A [] C → Emb P cfg own rv (.while c s) A C
  /-- a call: the loads, the sinks, the panic point and the result's
      operations along a walk, then the result's scope -/
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {A B C : Nat × Nat} :
      P[f]? = some fn →
      Walk cfg A (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
        .panicPt :: (resOpsO rv fn.resOwn x ++ resJ fn.resOwn x))) B →
      Emb P cfg own rv (.scope x (.seq .skip k)) B C → Emb P cfg own rv (.letcall x f args rs k) A C

/-- **The embedding is sound**: every way through the body in the graph's
    order, with the bindings' own bits `own` gives, is a walk of the graph
    from where the body starts to where it ends. -/
theorem Emb.sound {P : Prog} {cfg : D.CFG} {own : Var → Bool} {rv : Var → Option Var} {s : SK} {p : List D.JOp}
    (hl : LowKO P own rv s p) : ∀ {A C : Nat × Nat}, Emb P cfg own rv s A C → Walk cfg A p C := by
  induction hl with
  | skip => intro A C he; cases he; exact .refl
  | seq _ _ iha ihb =>
    intro A C he; cases he with
    | seq h1 h2 => exact (iha h1).trans (ihb h2)
  | letNew _ _ ih =>
    intro A C he; cases he with
    | letNew hw h2 => exact hw.trans (ih h2)
  | letExpr _ _ ih =>
    intro A C he; cases he with
    | letExpr hw h2 => exact hw.trans (ih h2)
  | letVar ho _ ih =>
    intro A C he; cases he with
    | letVar hw h2 => rw [ho] at hw; exact hw.trans (ih h2)
  | letVarB ho _ ih =>
    intro A C he; cases he with
    | letVar hw h2 => rw [ho] at hw; exact hw.trans (ih h2)
  | scope ho _ ih =>
    intro A C he; cases he with
    | scope h1 hw => rw [ho] at hw; exact (ih h1).trans hw
  | scopeB ho _ ih =>
    intro A C he; cases he with
    | scope h1 hw => rw [ho] at hw; exact (ih h1).trans hw
  | iteT _ ih =>
    intro A C he; cases he with
    | ite w1 h1 _ _ => exact w1.trans (ih h1)
  | iteF _ ih =>
    intro A C he; cases he with
    | ite _ _ w2 h2 => exact w2.trans (ih h2)
  | whileExit =>
    intro A C he; cases he with
    | «while» _ _ w2 => exact w2
  | whileRound _ _ ihs ihw =>
    intro A C he
    cases he with
    | «while» w1 hs w2 =>
      have := (w1.trans (ihs hs)).trans (ihw (.while w1 hs w2))
      simpa using this
  | letcall hf _ _ ih =>
    intro A C he; cases he with
    | letcall hf' hw h2 =>
      rw [hf] at hf'; cases hf'
      have := hw.trans (ih h2)
      simpa [List.append_assoc] using this

/-! ## The check nurl-cert's positions go through -/

/-- A walk, checked: from `P` the graph runs exactly `os` and can stand at
    `Q`, within `n` moves. At a block's end it tries each successor. -/
def wk (cfg : D.CFG) : Nat → Nat × Nat → List D.JOp → Nat × Nat → Bool
  | 0, p, os, q => os.isEmpty && p == q
  | n + 1, (i, k), os, q =>
    (os.isEmpty && (i, k) == q) ||
    match cfg[i]? with
    | none => false
    | some b =>
      if k < b.ops.length then
        match os with
        | [] => false
        | o :: os' => b.ops[k]? == some o && wk cfg n (i, k + 1) os' q
      else
        k == b.ops.length && b.succs.any (fun j => (cfg[j]?).isSome && wk cfg n (j, 0) os q)

theorem wk_sound {cfg : D.CFG} :
    ∀ {n : Nat} {p : Nat × Nat} {os : List D.JOp} {q : Nat × Nat},
      wk cfg n p os q = true → Walk cfg p os q
  | 0, p, os, q, h => by
    simp only [wk, Bool.and_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    obtain ⟨rfl, rfl⟩ := h; exact .refl
  | n + 1, (i, k), os, q, h => by
    simp only [wk, Bool.or_eq_true, Bool.and_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    rcases h with ⟨rfl, rfl⟩ | h
    · exact .refl
    · cases hb : cfg[i]? with
      | none => rw [hb] at h; cases h
      | some b =>
        rw [hb] at h
        simp only at h
        split at h
        · cases os with
          | nil => cases h
          | cons o os' =>
            simp only [Bool.and_eq_true, beq_iff_eq] at h
            exact .op hb h.1 (wk_sound h.2)
        · simp only [Bool.and_eq_true, beq_iff_eq, List.any_eq_true] at h
          obtain ⟨hk, j, hj, hjs, hw⟩ := h
          obtain ⟨bj, hbj⟩ := Option.isSome_iff_exists.mp hjs
          exact .edge hb hk hj hbj (wk_sound hw)

/-- The positions nurl-cert emits for a body: after each binding's
    operations, after each scope's body, each branch's arms, each loop's body. -/
inductive EA where
  | skip
  | seq (B : Nat × Nat) (a b : EA)
  | bind (B : Nat × Nat) (body : EA)
  | scope (B : Nat × Nat) (body : EA)
  | ite (A1 A2 : Nat × Nat) (a b : EA)
  | while (B : Nat × Nat) (body : EA)
deriving DecidableEq, Repr

/-- The embedding, checked against the emitted positions, with `n` moves
    allowed per walk. -/
def embB (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var) (n : Nat) :
    SK → EA → Nat × Nat → Nat × Nat → Bool
  | .skip, .skip, A, C => A == C
  | .seq a b, .seq B ea eb, A, C => embB P cfg own rv n a ea A B && embB P cfg own rv n b eb B C
  | .letNew x _ s, .bind B e, A, C =>
    wk cfg n A [.new x, .jpush x x] B && embB P cfg own rv n (.scope x s) e B C
  | .letExpr x _ s, .bind B e, A, C => wk cfg n A [.put x] B && embB P cfg own rv n (.scope x s) e B C
  | .letVar x y s, .bind B e, A, C =>
    wk cfg n A (if own x then [.copy x y, .off y, .jpush x x] else [.copy x y, .off y]) B &&
      embB P cfg own rv n (.scope x s) e B C
  | .scope x s, .scope B e, A, C =>
    embB P cfg own rv n s e A B &&
      wk cfg n B (if own x then [.jforget x, .drop x, .off x] else [.drop x, .off x]) C
  | .ite _ a b, .ite A1 A2 ea eb, A, C =>
    wk cfg n A [] A1 && embB P cfg own rv n a ea A1 C && wk cfg n A [] A2 && embB P cfg own rv n b eb A2 C
  | .while _ s, .while B e, A, C =>
    wk cfg n A [] B && embB P cfg own rv n s e B A && wk cfg n A [] C
  | .letcall x f args rs k, .bind B e, A, C =>
    match P[f]? with
    | some fn =>
      wk cfg n A (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
        .panicPt :: (resOpsO rv fn.resOwn x ++ resJ fn.resOwn x))) B &&
        embB P cfg own rv n (.scope x (.seq .skip k)) e B C
    | none => false
  | _, _, _, _ => false

/-- **The check is sound**: positions it accepts place the body in the graph. -/
theorem embB_sound {P : Prog} {cfg : D.CFG} {own : Var → Bool} {rv : Var → Option Var} {n : Nat} :
    ∀ {s : SK} {e : EA} {A C : Nat × Nat}, embB P cfg own rv n s e A C = true → Emb P cfg own rv s A C
  | .skip, .skip, A, C, h => by
    simp only [embB, beq_iff_eq] at h; subst h; exact .skip
  | .seq a b, .seq B ea eb, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .seq (embB_sound h.1) (embB_sound h.2)
  | .letNew x t s, .bind B e, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .letNew (wk_sound h.1) (embB_sound h.2)
  | .letExpr x ex s, .bind B e, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .letExpr (wk_sound h.1) (embB_sound h.2)
  | .letVar x y s, .bind B e, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .letVar (wk_sound h.1) (embB_sound h.2)
  | .scope x s, .scope B e, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .scope (embB_sound h.1) (wk_sound h.2)
  | .ite c a b, .ite A1 A2 ea eb, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .ite (wk_sound h.1.1.1) (embB_sound h.1.1.2) (wk_sound h.1.2) (embB_sound h.2)
  | .while c s, .while B e, A, C, h => by
    simp only [embB, Bool.and_eq_true] at h
    exact .while (wk_sound h.1.1) (embB_sound h.1.2) (wk_sound h.2)
  | .letcall x f args rs k, .bind B e, A, C, h => by
    simp only [embB] at h
    cases hf : P[f]? with
    | none => rw [hf] at h; cases h
    | some fn =>
      rw [hf] at h
      simp only [Bool.and_eq_true] at h
      exact .letcall hf (wk_sound h.1) (embB_sound h.2)
  | .skip, .seq .., _, _, h | .skip, .bind .., _, _, h | .skip, .scope .., _, _, h
  | .skip, .ite .., _, _, h | .skip, .while .., _, _, h => by simp [embB] at h
  | .seq .., .skip, _, _, h | .seq .., .bind .., _, _, h | .seq .., .scope .., _, _, h
  | .seq .., .ite .., _, _, h | .seq .., .while .., _, _, h => by simp [embB] at h
  | .letNew .., .skip, _, _, h | .letNew .., .seq .., _, _, h | .letNew .., .scope .., _, _, h
  | .letNew .., .ite .., _, _, h | .letNew .., .while .., _, _, h => by simp [embB] at h
  | .letExpr .., .skip, _, _, h | .letExpr .., .seq .., _, _, h | .letExpr .., .scope .., _, _, h
  | .letExpr .., .ite .., _, _, h | .letExpr .., .while .., _, _, h => by simp [embB] at h
  | .letVar .., .skip, _, _, h | .letVar .., .seq .., _, _, h | .letVar .., .scope .., _, _, h
  | .letVar .., .ite .., _, _, h | .letVar .., .while .., _, _, h => by simp [embB] at h
  | .scope .., .skip, _, _, h | .scope .., .seq .., _, _, h | .scope .., .bind .., _, _, h
  | .scope .., .ite .., _, _, h | .scope .., .while .., _, _, h => by simp [embB] at h
  | .ite .., .skip, _, _, h | .ite .., .seq .., _, _, h | .ite .., .bind .., _, _, h
  | .ite .., .scope .., _, _, h | .ite .., .while .., _, _, h => by simp [embB] at h
  | .while .., .skip, _, _, h | .while .., .seq .., _, _, h | .while .., .bind .., _, _, h
  | .while .., .scope .., _, _, h | .while .., .ite .., _, _, h => by simp [embB] at h
  | .letcall .., .skip, _, _, h | .letcall .., .seq .., _, _, h | .letcall .., .scope .., _, _, h
  | .letcall .., .ite .., _, _, h | .letcall .., .while .., _, _, h => by simp [embB] at h
  | .mid .., _, _, _, h | .dtor .., _, _, _, h => by simp [embB] at h

/-- A small graph and body, checked by evaluation: `let x = new; drop x`
    in one block. -/
example : embB [] [⟨[.new 0, .jpush 0 0, .jforget 0, .drop 0, .off 0], [], true⟩]
    (fun _ => true) (fun _ => none) 8 (.letNew 0 (.vec .int) .skip) (.bind (0, 2) (.scope (0, 2) .skip)) (0, 0) (0, 5) =
    true := by decide

/-! ## The own bit is the binding's mode -/

/-- **A2's invariant fixes the own bit by the typing**: a slot whose
    binding's entry is `E` is an owning slot exactly when `E`'s mode owns its
    slot. So the drop-flag map `own` is the mode's `ownSlot`, read off the
    typing; what is left is that a binding keeps its mode through its scope. -/
theorem ownBit_iff_mode {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {E : Entry}
    (hx : Γ x = some E) : OwnBit m x ↔ E.mode.ownSlot = true := by
  obtain ⟨sl, hsl, -, hok, -⟩ := hi.slot x E hx
  obtain ⟨o, v⟩ := sl
  have ho : o = E.mode.ownSlot := hok
  constructor
  · rintro ⟨w, hw⟩
    rw [hsl] at hw
    simp only [Option.some.injEq, A2.Slot.mk.injEq] at hw
    rw [← ho, hw.1]
  · intro he
    exact ⟨v, by rw [hsl, ho, he]⟩

end D.Tie
