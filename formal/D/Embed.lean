module

public import D.CallStep
public import D.EmbDefs
public import D.EmbCheck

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

`LowK P own rv s o p` is one way through a source body `s` in an ideal
lowering's order; `Emb` covers the ways that end normally (`o = none`). A `sink` argument is loaded into its register ahead of the call and
sunk at the call (`loadsR`, `sinksR`, D/HandOver.lean). The own bit of each
binding is the one `own` gives it, the compiler's drop flag. An owning
binding is registered in the panic journal and forgotten before its drop;
a borrowing one is neither.

`Emb cfg own s P Q` places `s` in the graph: each binding's operations
along a walk, each branch's arms from the branch, each loop's body from its
head back to it. `Emb.sound`: every way through `s` in that order is
a walk from `P` to `Q`.

`embB` checks positions for a body (`EA`) by evaluation, searching
each walk within a bound (`wk`); what it accepts is an embedding
(`embB_sound`). A2's invariant fixes the own bit by the typing (`ownBit_iff_mode`):
a slot is an owning one exactly when its binding's mode owns its slot. Still
to come in step 2c-iv (AGORA-1130): relating this lowering to the graph
nurl-cert emits, which differs from it (a call's sinks back to back with its
registers cleared later, a panic point only at a call that may panic, a
borrowed argument read through its register, no journal operations where
the journal is off, `jpush` before `new`, `dropForce` only on a slot that
still owns), so `embB` accepts no extracted function yet; then nurl-cert
emitting the positions, and that a binding keeps its mode through its scope.
D/Shadow.lean relates the emitted order to this one (`Shadow.run`,
`frameRelR_shadow`), and D/ShadowEmb.lean places the emitted chunks in the
graph (`EmbE`, `stepsK_emb`).

A call's owned result may come through a register `v` (`rv x = some v`):
the extractor makes its block there and copies it into the binding
(`resOpsV`: `new v; copy x v; off v`). Up to the register, which
`FrameRelR` wipes, that leaves the frame as the result's `new` on its
binding does (`resOpsV_run`, `resOpsO_run`).
-/

namespace D.Tie

open A2 A3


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
  | letUndef {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.jpush x x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letUndef x t s) A C
  | letExpr {x : Var} {e : Expr} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letExpr x e s) A C
  | letLend {x : Var} {l : Lend} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letLend x l s) A C
  | letMake {x : Var} {mk : Make} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letMake x mk s) A C
  | letChanNew {q k p x : Var} {el : Ty} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put q, .put k, .put p, .new x, .jpush x x] B →
      Emb P cfg own rv (.scope q (.scope k (.scope p (.scope x s)))) B C →
      Emb P cfg own rv (.letChanNew q k p x el s) A C
  | letChanSend {x a y : Var} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letChanSend x a y s) A C
  | letChanRecv {x : Var} {w : Bool} {a : Var} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A (if own x then [.new x, .jpush x x] else [.put x]) B →
      Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letChanRecv x w a s) A C
  | letChanClose {x a : Var} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A [.put x] B → Emb P cfg own rv (.scope x s) B C →
      Emb P cfg own rv (.letChanClose x a s) A C
  | letdMake {x : Var} {f : Nat} {mk : Make} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A (if own x then [.new x, .jpush x x] else [.put x]) B →
      Emb P cfg own rv (.scopeD x f s) B C →
      Emb P cfg own rv (.letdMake x f mk s) A C
  | letdVar {x : Var} {f : Nat} {y : Var} {s : SK} {A B C : Nat × Nat} :
      Walk cfg A (dvarOps own x y) B →
      Emb P cfg own rv (.scopeD x f s) B C →
      Emb P cfg own rv (.letdVar x f y s) A C
  | scopeD {x : Var} {f : Nat} {s : SK} {A B C : Nat × Nat} :
      Emb P cfg own rv s A B →
      Walk cfg B (endOps own x) C →
      Emb P cfg own rv (.scopeD x f s) A C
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
        .panicPt :: (resOpsO rv (own x) x ++ resJ (own x) x))) B →
      Emb P cfg own rv (.scope x (.seq .skip k)) B C → Emb P cfg own rv (.letcall x f args rs k) A C
  /-- a call through a closure package (AGORA-1248), keyed on its
      interface `P[σ]`: as a call's, over the interface's parameters after
      the receiver -/
  | callc {x c : Var} {j σ : Nat} {zs rs : List Var} {k : SK} {sig : Fn} {A B C : Nat × Nat} :
      P[σ]? = some sig →
      Walk cfg A (loadsR sig.params.tail zs rs ++ (sinksR sig.params.tail zs rs ++
        .panicPt :: (resOpsO rv sig.resOwn x ++ resJ sig.resOwn x))) B →
      Emb P cfg own rv (.scope x (.seq .skip k)) B C → Emb P cfg own rv (.callc x c j σ zs rs k) A C

/-- **The embedding is sound**: every way through the body in the graph's
    order, with the bindings' own bits `own` gives, is a walk of the graph
    from where the body starts to where it ends. -/
theorem Emb.sound {P : Prog} {cfg : D.CFG} {own : Var → Bool} {rv : Var → Option Var} {s : SK} {p : List D.JOp}
    (hl : LowK P own rv s none p) : ∀ {A C : Nat × Nat}, Emb P cfg own rv s A C → Walk cfg A p C := by
  generalize hn : (none : Option Nat) = o at hl
  induction hl with
  | skip => intro A C he; cases he; exact .refl
  | seq _ _ iha ihb =>
    intro A C he; cases he with
    | seq h1 h2 => exact (iha rfl h1).trans (ihb hn h2)
  | letNew _ ih =>
    intro A C he; cases he with
    | letNew hw h2 => exact hw.trans (ih hn h2)
  | letUndef _ ih =>
    intro A C he; cases he with
    | letUndef hw h2 => exact hw.trans (ih hn h2)
  | letExpr _ ih =>
    intro A C he; cases he with
    | letExpr hw h2 => exact hw.trans (ih hn h2)
  | letLend _ ih =>
    intro A C he; cases he with
    | letLend hw h2 => exact hw.trans (ih hn h2)
  | letMake _ ih =>
    intro A C he; cases he with
    | letMake hw h2 => exact hw.trans (ih hn h2)
  | letChanNew _ ih =>
    intro A C he; cases he with
    | letChanNew hw h2 => exact hw.trans (ih hn h2)
  | letChanSend _ ih =>
    intro A C he; cases he with
    | letChanSend hw h2 => exact hw.trans (ih hn h2)
  | letChanRecv _ ih =>
    intro A C he; cases he with
    | letChanRecv hw h2 => exact hw.trans (ih hn h2)
  | letChanClose _ ih =>
    intro A C he; cases he with
    | letChanClose hw h2 => exact hw.trans (ih hn h2)
  | letdMake _ ih =>
    intro A C he; cases he with
    | letdMake hw h2 => exact hw.trans (ih hn h2)
  | letdVar _ ih =>
    intro A C he; cases he with
    | letdVar hw h2 => exact hw.trans (ih hn h2)
  | scopeD _ ih =>
    intro A C he; cases he with
    | scopeD h1 hw => exact (ih hn h1).trans hw
  | dtorEnd => intro A C he; cases he
  | letVar ho _ ih =>
    intro A C he; cases he with
    | letVar hw h2 => rw [ho] at hw; exact hw.trans (ih hn h2)
  | letVarB ho _ ih =>
    intro A C he; cases he with
    | letVar hw h2 => rw [ho] at hw; exact hw.trans (ih hn h2)
  | scope ho _ ih =>
    intro A C he; cases he with
    | scope h1 hw => rw [ho] at hw; exact (ih hn h1).trans hw
  | scopeB ho _ ih =>
    intro A C he; cases he with
    | scope h1 hw => rw [ho] at hw; exact (ih hn h1).trans hw
  | iteT _ _ ih =>
    intro A C he; cases he with
    | ite w1 h1 _ _ => exact w1.trans (ih hn h1)
  | iteF _ _ ih =>
    intro A C he; cases he with
    | ite _ _ w2 h2 => exact w2.trans (ih hn h2)
  | whileExit =>
    intro A C he; cases he with
    | «while» _ _ w2 => exact w2
  | whileRound _ _ ihs ihw =>
    intro A C he
    cases he with
    | «while» w1 hs w2 =>
      have := (w1.trans (ihs rfl hs)).trans (ihw hn (.while w1 hs w2))
      simpa using this
  | letcall hf _ ih =>
    intro A C he; cases he with
    | letcall hf' hw h2 =>
      rw [hf] at hf'; cases hf'
      have := hw.trans (ih hn h2)
      simpa [List.append_assoc] using this
  | callc hσ _ ih =>
    intro A C he; cases he with
    | callc hσ' hw h2 =>
      rw [hσ] at hσ'; cases hσ'
      have := hw.trans (ih hn h2)
      simpa [List.append_assoc] using this
  | seqX _ _ | whileX _ _ | blockX _ _ | exit | loopX _ _ => cases hn
  | mid _ _ | dtor _ _ | chanNewMid _ _ | block _ _ | blockX0 _ _ | assignExpr | assignVar _ | assignVarB _ | push | free _ | edit
  | loopRound _ _ _ _ | rbind _ _ | wrapEnd _ => intro A C he; cases he

/-- **A run's lowering is an execution of the graph**: a way through a body
    placed in the graph from a block's start (`stepsK_low` gives the run's) is
    a finite execution of the graph from that block, one of those
    `D.checkCFG_prefix_sound` proves safe. -/
theorem LowK.pathPre {P : Prog} {cfg : D.CFG} {own : Var → Bool} {rv : Var → Option Var}
    {s : SK} {p : List D.JOp} {i : Nat} {b : D.Block} {C : Nat × Nat}
    (hl : LowK P own rv s none p) (he : Emb P cfg own rv s (i, 0) C) (hb : cfg[i]? = some b) :
    D.PathPre cfg i p :=
  (Emb.sound hl he).toPathPre hb

/-! ## The check nurl-cert's positions go through

`wk` decides a walk (`wk_sound`, D/EmbCheck.lean). -/

/-- The positions in the graph for a body: after each binding's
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
  | .letUndef x _ s, .bind B e, A, C =>
    wk cfg n A [.jpush x x] B && embB P cfg own rv n (.scope x s) e B C
  | .letExpr x _ s, .bind B e, A, C => wk cfg n A [.put x] B && embB P cfg own rv n (.scope x s) e B C
  | .letLend x _ s, .bind B e, A, C => wk cfg n A [.put x] B && embB P cfg own rv n (.scope x s) e B C
  | .letMake x _ s, .bind B e, A, C => wk cfg n A [.put x] B && embB P cfg own rv n (.scope x s) e B C
  | .letChanNew q k p x _ s, .bind B e, A, C =>
    wk cfg n A [.put q, .put k, .put p, .new x, .jpush x x] B &&
      embB P cfg own rv n (.scope q (.scope k (.scope p (.scope x s)))) e B C
  | .letChanSend x _ _ s, .bind B e, A, C => wk cfg n A [.put x] B && embB P cfg own rv n (.scope x s) e B C
  | .letChanRecv x _ _ s, .bind B e, A, C =>
    wk cfg n A (if own x then [.new x, .jpush x x] else [.put x]) B && embB P cfg own rv n (.scope x s) e B C
  | .letChanClose x _ s, .bind B e, A, C => wk cfg n A [.put x] B && embB P cfg own rv n (.scope x s) e B C
  | .letdMake x f _ s, .bind B e, A, C =>
    wk cfg n A (if own x then [.new x, .jpush x x] else [.put x]) B && embB P cfg own rv n (.scopeD x f s) e B C
  | .letdVar x f y s, .bind B e, A, C =>
    wk cfg n A (dvarOps own x y) B && embB P cfg own rv n (.scopeD x f s) e B C
  | .scopeD x _ s, .scope B e, A, C =>
    embB P cfg own rv n s e A B && wk cfg n B (endOps own x) C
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
        .panicPt :: (resOpsO rv (own x) x ++ resJ (own x) x))) B &&
        embB P cfg own rv n (.scope x (.seq .skip k)) e B C
    | none => false
  | _, _, _, _ => false

/-- **The check is sound**: positions it accepts place the body in the graph. -/
theorem embB_sound {P : Prog} {cfg : D.CFG} {own : Var → Bool} {rv : Var → Option Var} {n : Nat} :
    ∀ {s : SK} {e : EA} {A C : Nat × Nat}, embB P cfg own rv n s e A C = true → Emb P cfg own rv s A C := by
  intro s e
  induction e generalizing s with
  | skip =>
    intro A C h
    cases s <;> try exact (Bool.false_ne_true h).elim
    have h : (A == C) = true := h
    simp only [beq_iff_eq] at h; subst h; exact .skip
  | seq B ea eb iha ihb =>
    intro A C h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i a b
    have h : (embB P cfg own rv n a ea A B && embB P cfg own rv n b eb B C) = true := h
    simp only [Bool.and_eq_true] at h
    exact .seq (iha h.1) (ihb h.2)
  | bind B e ih =>
    intro A C h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case letNew x t b =>
      have h : (wk cfg n A [.new x, .jpush x x] B &&
          embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letNew (wk_sound h.1) (ih h.2)
    case letUndef x t b =>
      have h : (wk cfg n A [.jpush x x] B &&
          embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letUndef (wk_sound h.1) (ih h.2)
    case letExpr x ex b =>
      have h : (wk cfg n A [.put x] B && embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letExpr (wk_sound h.1) (ih h.2)
    case letLend x y b =>
      have h : (wk cfg n A [.put x] B && embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letLend (wk_sound h.1) (ih h.2)
    case letMake x mk b =>
      have h : (wk cfg n A [.put x] B && embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letMake (wk_sound h.1) (ih h.2)
    case letChanNew q k p x el b =>
      have h : (wk cfg n A [.put q, .put k, .put p, .new x, .jpush x x] B &&
          embB P cfg own rv n (.scope q (.scope k (.scope p (.scope x b)))) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letChanNew (wk_sound h.1) (ih h.2)
    case letChanSend x a y b =>
      have h : (wk cfg n A [.put x] B && embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letChanSend (wk_sound h.1) (ih h.2)
    case letChanRecv x w a b =>
      have h : (wk cfg n A (if own x then [.new x, .jpush x x] else [.put x]) B &&
          embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letChanRecv (wk_sound h.1) (ih h.2)
    case letChanClose x a b =>
      have h : (wk cfg n A [.put x] B && embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letChanClose (wk_sound h.1) (ih h.2)
    case letdMake x f mk b =>
      have h : (wk cfg n A (if own x then [.new x, .jpush x x] else [.put x]) B &&
          embB P cfg own rv n (.scopeD x f b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letdMake (wk_sound h.1) (ih h.2)
    case letdVar x f y b =>
      have h : (wk cfg n A (dvarOps own x y) B &&
          embB P cfg own rv n (.scopeD x f b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letdVar (wk_sound h.1) (ih h.2)
    case letVar x y b =>
      have h : (wk cfg n A (if own x then [.copy x y, .off y, .jpush x x] else [.copy x y, .off y]) B &&
          embB P cfg own rv n (.scope x b) e B C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .letVar (wk_sound h.1) (ih h.2)
    case letcall x f args rs k =>
      have h : (match P[f]? with
        | some fn =>
          wk cfg n A (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
            .panicPt :: (resOpsO rv (own x) x ++ resJ (own x) x))) B &&
            embB P cfg own rv n (.scope x (.seq .skip k)) e B C
        | none => false) = true := h
      cases hf : P[f]? with
      | none => rw [hf] at h; cases h
      | some fn =>
        rw [hf] at h
        simp only [Bool.and_eq_true] at h
        exact .letcall hf (wk_sound h.1) (ih h.2)
  | scope B e ih =>
    intro A C h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case scopeD x f b =>
      have h : (embB P cfg own rv n b e A B && wk cfg n B (endOps own x) C) = true := h
      simp only [Bool.and_eq_true] at h
      exact .scopeD (ih h.1) (wk_sound h.2)
    rename_i x b
    have h : (embB P cfg own rv n b e A B &&
        wk cfg n B (if own x then [.jforget x, .drop x, .off x] else [.drop x, .off x]) C) = true := h
    simp only [Bool.and_eq_true] at h
    exact .scope (ih h.1) (wk_sound h.2)
  | ite A1 A2 ea eb iha ihb =>
    intro A C h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i c a b
    have h : (wk cfg n A [] A1 && embB P cfg own rv n a ea A1 C && wk cfg n A [] A2 &&
        embB P cfg own rv n b eb A2 C) = true := h
    simp only [Bool.and_eq_true] at h
    exact .ite (wk_sound h.1.1.1) (iha h.1.1.2) (wk_sound h.1.2) (ihb h.2)
  | «while» B e ih =>
    intro A C h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i c b
    have h : (wk cfg n A [] B && embB P cfg own rv n b e B A && wk cfg n A [] C) = true := h
    simp only [Bool.and_eq_true] at h
    exact .while (wk_sound h.1.1) (ih h.1.2) (wk_sound h.2)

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
  have ho : o = E.mode.ownSlot := hok (hi.noDyn x E hx)
  constructor
  · rintro ⟨w, hw⟩
    rw [hsl] at hw
    simp only [Option.some.injEq, A2.Slot.mk.injEq] at hw
    rw [← ho, hw.1]
  · intro he
    exact ⟨v, by rw [hsl, ho, he]⟩

/-! ## A body read off A2's term

`SK.ofStmt_sound` (D/EmbCheck.lean): the body read off a statement is that
statement, with nothing in flight. -/

/-- A `void` function's body as nurl-cert's `tolean.nu` emits it: a block
    around the result's assignment and the exit of the block. -/
example : SK.ofStmt (fun _ => []) (fun _ => none) (.block (.seq (.assign 2 (.expr (.lit 0))) (.exit 0))) =
    some (.block (.seq (.assignExpr 2 (.lit 0)) (.exit 0))) := rfl

/-- An early return from inside a scope: the result from a variable, then the
    exit; what follows it is read too. -/
example : (SK.ofStmt (fun _ => []) (fun _ => none)
    (.block (.seq (.letv 3 (.new .int) (.seq (.assign 2 (.var 3)) (.exit 0))) (.exit 0)))).isSome =
      true := rfl

/-- A view bound for the body after it (a for loop's `slice_from_vec`), an
    element of a view (`sat`, lent), and a binding of a kind the body read
    does not take (`pop`, an element moved out). -/
example : SK.ofStmt (fun _ => []) (fun _ => none) (.letv 4 (.view 3) .skip) = some (.letLend 4 (.view 3) .skip) := rfl
example : SK.ofStmt (fun _ => []) (fun _ => none) (.letv 4 (.sat 3 (.lit 0)) .skip) =
    some (.letLend 4 (.sat 3 (.lit 0)) .skip) := rfl
example : SK.ofStmt (fun _ => []) (fun _ => none) (.letv 4 (.pop 3) .skip) = none := rfl

/-- A match arm's payload, lent from the enum it matches (`getl`, `getr`,
    AGORA-1196): a lent binding, as a field read is; the other variant
    panics. -/
example : SK.ofStmt (fun _ => []) (fun _ => none) (.letv 4 (.getr 3) .skip) = some (.letLend 4 (.getr 3) .skip) := rfl
example : SK.ofStmt (fun _ => []) (fun _ => none) (.letv 4 (.getl 3) .skip) = some (.letLend 4 (.getl 3) .skip) := rfl

/-- `vec_free x` (AGORA-1196): the slot's block is handed over through the
    register the graph loads it into, the slot owns nothing after it; with no
    register listed for it, the body is not read. -/
example : SK.ofStmt (fun _ => []) (fun x => if x = 3 then some 9 else none) (.seq (.free 3) .skip) =
    some (.seq (.free 3 9) .skip) := rfl
example : SK.ofStmt (fun _ => []) (fun _ => none) (.seq (.free 3) .skip) = none := rfl

/-- `while T` as `tolean.nu` emits it, a loop in a block whose round is a
    block: `continue` leaves the round's block (`exit 0`), `break` the loop's
    (`exit 1`). -/
example : SK.ofStmt (fun _ => []) (fun _ => none)
    (.block (.loop (.block (.ite (.lit 1) (.exit 1) (.exit 0))))) =
    some (.block (.loop (.block (.ite (.lit 1) (.exit 1) (.exit 0))))) := rfl

end D.Tie
