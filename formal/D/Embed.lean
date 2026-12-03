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

`LowKO P own s p` is one way through a source body `s` in the graph's order.
A `sink` argument is loaded into its register where the IR loads it and
sunk at the call (`loadsR`, `sinksR`, D/HandOver.lean). The own bit of each
binding is the one `own` gives it, the compiler's drop flag. An owning
binding is registered in the panic journal and forgotten before its drop;
a borrowing one is neither.

`Emb cfg own s P Q` places `s` in the graph: each binding's operations
along a walk, each branch's arms from the branch, each loop's body from its
head back to it. `Emb.sound`: every way through `s` in the graph's order is
a walk from `P` to `Q`.

Still to come: emitting `Emb`'s positions from nurl-cert, with a decidable
check of them; an owned result's `new` that the extractor puts on a virtual
slot; and that the run's own bits are `own`'s.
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

/-- `p` is one way through the source body `s` in the graph's order, with the
    own bit `own` gives each binding. -/
inductive LowKO (P : Prog) (own : Var → Bool) : SK → List D.JOp → Prop
  | skip : LowKO P own .skip []
  | seq {a b : SK} {p q : List D.JOp} :
      LowKO P own a p → LowKO P own b q → LowKO P own (.seq a b) (p ++ q)
  | letNew {x : Var} {t : Ty} {s : SK} {q : List D.JOp} : own x = true →
      LowKO P own (.scope x s) q → LowKO P own (.letNew x t s) (.new x :: .jpush x x :: q)
  | letExpr {x : Var} {e : Expr} {s : SK} {q : List D.JOp} : own x = false →
      LowKO P own (.scope x s) q → LowKO P own (.letExpr x e s) (.put x :: q)
  | letVar {x y : Var} {s : SK} {q : List D.JOp} : own x = true →
      LowKO P own (.scope x s) q →
      LowKO P own (.letVar x y s) (.copy x y :: .off y :: .jpush x x :: q)
  | letVarB {x y : Var} {s : SK} {q : List D.JOp} : own x = false →
      LowKO P own (.scope x s) q → LowKO P own (.letVar x y s) (.copy x y :: .off y :: q)
  | scope {x : Var} {s : SK} {p : List D.JOp} : own x = true →
      LowKO P own s p → LowKO P own (.scope x s) (p ++ [.jforget x, .drop x, .off x])
  | scopeB {x : Var} {s : SK} {p : List D.JOp} : own x = false →
      LowKO P own s p → LowKO P own (.scope x s) (p ++ [.drop x, .off x])
  | iteT {c : Expr} {a b : SK} {p : List D.JOp} : LowKO P own a p → LowKO P own (.ite c a b) p
  | iteF {c : Expr} {a b : SK} {p : List D.JOp} : LowKO P own b p → LowKO P own (.ite c a b) p
  | whileExit {c : Expr} {s : SK} : LowKO P own (.while c s) []
  | whileRound {c : Expr} {s : SK} {p q : List D.JOp} :
      LowKO P own s p → LowKO P own (.while c s) q → LowKO P own (.while c s) (p ++ q)
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {q : List D.JOp} :
      P[f]? = some fn → own x = fn.resOwn → LowKO P own (.scope x (.seq .skip k)) q →
      LowKO P own (.letcall x f args rs k)
        (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
          .panicPt :: (resOps fn.resOwn x ++ (resJ fn.resOwn x ++ q))))

/-- `Emb cfg own s P Q`: the source body `s`, its bindings' own bits read off
    `own`, sits in the graph from `P` to `Q`. -/
inductive Emb (P : Prog) (cfg : D.CFG) (own : Var → Bool) : SK → Nat × Nat → Nat × Nat → Prop
  | skip {A : Nat × Nat} : Emb P cfg own .skip A A
  | seq {a b : SK} {A B C : Nat × Nat} :
      Emb P cfg own a A B → Emb P cfg own b B C → Emb P cfg own (.seq a b) A C
  /-- a binding's operations along a walk, then its scope -/
  | letNew {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.new x, .jpush x x] B → Emb P cfg own (.scope x s) B C →
      Emb P cfg own (.letNew x t s) A C
  | letExpr {x : Var} {e : Expr} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own (.scope x s) B C →
      Emb P cfg own (.letExpr x e s) A C
  | letVar {x y : Var} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A (if own x then [.copy x y, .off y, .jpush x x] else [.copy x y, .off y]) B →
      Emb P cfg own (.scope x s) B C → Emb P cfg own (.letVar x y s) A C
  /-- a scope's body, then the drop of its slot -/
  | scope {x : Var} {s : SK} {A B C : Nat × Nat} :
      Emb P cfg own s A B →
      Walk cfg B (if own x then [.jforget x, .drop x, .off x] else [.drop x, .off x]) C →
      Emb P cfg own (.scope x s) A C
  /-- a branch: both arms from the branch point, to the same join -/
  | ite {c : Expr} {a b : SK} {A A1 A2 C : Nat × Nat} :
      Walk cfg A [] A1 → Emb P cfg own a A1 C → Walk cfg A [] A2 → Emb P cfg own b A2 C →
      Emb P cfg own (.ite c a b) A C
  /-- a loop: from its head the body back to the head, or the exit -/
  | while {c : Expr} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [] B → Emb P cfg own s B A → Walk cfg A [] C → Emb P cfg own (.while c s) A C
  /-- a call: the loads, the sinks, the panic point and the result's
      operations along a walk, then the result's scope -/
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {A B C : Nat × Nat} :
      P[f]? = some fn →
      Walk cfg A (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
        .panicPt :: (resOps fn.resOwn x ++ resJ fn.resOwn x))) B →
      Emb P cfg own (.scope x (.seq .skip k)) B C → Emb P cfg own (.letcall x f args rs k) A C

/-- **The embedding is sound**: every way through the body in the graph's
    order, with the bindings' own bits `own` gives, is a walk of the graph
    from where the body starts to where it ends. -/
theorem Emb.sound {P : Prog} {cfg : D.CFG} {own : Var → Bool} {s : SK} {p : List D.JOp}
    (hl : LowKO P own s p) : ∀ {A C : Nat × Nat}, Emb P cfg own s A C → Walk cfg A p C := by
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

end D.Tie
