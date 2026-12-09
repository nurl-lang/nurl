module

public import A2.DropCode
public import A2.DtorDrain

@[expose] public section

/-! # A2-drop.3b: dropping a `Vec` of destructor values in place, the runs

`A2/DropCode.lean` writes `vec_truncate`, `vec_clear` and `vec_set` of a
`Vec` of destructor values as code the calculus types: a loop moving one
element at a time out to a destructor binding whose scope is empty
(`Stmt.vecTruncD`; `vec_clear` is the truncation to 0, `vecClearD_eq`),
and one element moved out before the new one goes in (`Stmt.vecSetD`).
This file proves what their steps add up to over a run, as
`A2/DtorDrain.lean` does for a frame's drain.

* `while_runs`: a `WhileRun` is a run of `while c B`: the loop's own steps
  (the unfolding, the test, the step past a finished body), each with its
  marking sweep, and between them whole runs of the body. A body's run
  that panics ends the loop's run there.
* `trunc_runs`: a `TruncRun` is the run of the truncation's loop, one
  element at a time. Each time round, the index evaluates to `k` and the
  `Vec` holds more than `k` elements; element `k` of the `Vec` as it is
  then moves to the fresh destructor binding (`bind_step`), whose frame
  runs (`Steps`, the reaps `Settle` does included) to its end. The list
  of a `TruncRun` is the elements dropped, in the order their frames
  run; it stops when the `Vec` is no longer than the index, or at the
  first frame whose run panics, the elements not reached still in the
  `Vec`.
* `remove_binds_next`: where the index has one value (a literal, so
  `vec_clear`'s 0), the binding step is forced: element `k` and nothing
  else is moved out, the rest left in order.
* `set_runs`: `vec_set`'s old element's frame runs to its end before the
  new value is inserted.

The loop's own steps change no slot. The runs are stated where no
orphan is waiting at them (`¬ Orphan`), so the sweep after each of
those steps reaps nothing. Reaps inside an element's frame are part of
that frame's run.
-/

namespace A2.Dtor

/-- The marking sweep only frees: what is allocated after it was before. -/
theorem alloc_of_sweepD {m : Mem} {i : Nat} (h : m.sweepD.alloc i = true) : m.alloc i = true :=
  (sweepAllocD_true.1 h).1

/-- A node found after the marking sweep is there before it: a block the
    sweep marks reads as no node. -/
theorem NodeAt.of_sweepD {m : Mem} {c : Nat} {n : Val} (h : NodeAt m.sweepD c n) : NodeAt m c n := by
  rcases h with ⟨x, t, hx, hs, hn⟩ | ⟨k, bl, hk, hs, hn⟩
  · exact Or.inl ⟨x, t, by simpa using hx, hs, hn⟩
  · right
    simp only [Mem.sweepD, sweepBlkD] at hk
    split at hk
    · exact ⟨k, bl, hk, hs, hn⟩
    · split at hk
      · obtain ⟨bl0, _, rfl⟩ := Option.map_eq_some_iff.1 hk
        obtain ⟨ty, d, es, rfl⟩ := hn
        simp [Blk.rd, Blk.mark] at hs
        cases hs
      · cases hk

/-- A `Vec` named after the marking sweep is named before it. -/
theorem VecOf.of_sweepD {m : Mem} {x : Var} {t : Ty} {c d : Nat} {es : List Val}
    (h : VecOf m.sweepD x t c d es) : VecOf m x t c d es := by
  obtain ⟨hc, hd, h3⟩ := h
  refine ⟨alloc_of_sweepD hc, alloc_of_sweepD hd, ?_⟩
  rcases h3 with h3 | ⟨h3, hn⟩
  · exact Or.inl (by simpa using h3)
  · exact Or.inr ⟨by simpa using h3, NodeAt.of_sweepD hn⟩

/-- A value read after the marking sweep is read before it. -/
theorem Eval.of_sweepD {m : Mem} {e : Expr} {k : Nat} (h : Eval m.sweepD e k) : Eval m e k := by
  induction h with
  | lit => exact .lit
  | var hx => exact .var (by simpa using hx)
  | add _ _ ih1 ih2 => exact .add ih1 ih2
  | lt _ _ ih1 ih2 => exact .lt ih1 ih2
  | dec _ ih => exact .dec ih
  | len hv => exact .len (VecOf.of_sweepD hv)
  | slen hx => exact .slen (by simpa using hx)
  | isl hx => exact .isl (by simpa using hx)
  | isr hx => exact .isr (by simpa using hx)
  | any => exact .any

/-- A run that panics lifts through a context whose steps, and panics,
    are its hole's. -/
theorem Steps.liftKP {P : Prog} {K : Stmt → Stmt}
    (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
    (hKP : ∀ {m m' : Mem} {s : Stmt}, Step P m s (.panic m') → Step P m (K s) (.panic m'))
    {m m' : Mem} {s : Stmt} (h : Steps P m s (.panic m')) : Steps P m (K s) (.panic m') := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step hst hse _ ih => exact .step (hK hst) (Settle.liftK hK hse) (ih hr)
  | panic hp => cases hr; exact .panic (hKP hp)

/-- **A run of `while c B`** from store `m` to `r`: the test (after the
    loop's unfolding and its sweep) reads `0` and the loop ends; or it
    reads another number, the body runs to its end, and the loop goes on
    from where it ends (after the step past it and its sweep); or the
    body's run panics, and so does the loop's. -/
inductive WhileRun (P : Prog) (c : Expr) (B : Stmt) : Mem → Res → Prop
  | done {m : Mem} :
      ¬ Orphan m.sweepD → Eval m.sweepD c 0 → ¬ Orphan m.sweepD.sweepD →
      WhileRun P c B m (.ok m.sweepD.sweepD .skip)
  | ok {m m1 : Mem} {n : Nat} {r : Res} :
      ¬ Orphan m.sweepD → Eval m.sweepD c n → n ≠ 0 → ¬ Orphan m.sweepD.sweepD →
      Steps P m.sweepD.sweepD B (.ok m1 .skip) → ¬ Orphan m1.sweepD →
      WhileRun P c B m1.sweepD r → WhileRun P c B m r
  | panic {m m1 : Mem} {n : Nat} :
      ¬ Orphan m.sweepD → Eval m.sweepD c n → n ≠ 0 → ¬ Orphan m.sweepD.sweepD →
      Steps P m.sweepD.sweepD B (.panic m1) → WhileRun P c B m (.panic m1)

/-- A `WhileRun` is a run of the loop. -/
theorem while_runs {P : Prog} {c : Expr} {B : Stmt} {m : Mem} {r : Res}
    (h : WhileRun P c B m r) : Steps P m (.while c B) r := by
  induction h with
  | done h1 he h2 => exact .step Step.while (.done h1) (.step (Step.iteF he) (.done h2) .refl)
  | ok h1 he hn h2 hB h3 _ ih =>
    exact .step Step.while (.done h1) (.step (Step.iteT he hn) (.done h2)
      (Steps.trans (Steps.liftK (K := fun s => .seq s (.while c B)) Step.seqL hB)
        (.step Step.seqSkip (.done h3) ih)))
  | panic h1 he hn h2 hB =>
    exact .step Step.while (.done h1) (.step (Step.iteT he hn) (.done h2)
      (Steps.liftKP (K := fun s => .seq s (.while c B)) Step.seqL Step.seqP hB))

/-- The store after element `k` of `x` moved out to the binding `y`, the
    others left in order. -/
def bindOut (m : Mem) (x y : Var) (t : Ty) (c d : Nat) (es : List Val) (k : Nat) (hk : k < es.length) : Mem :=
  (m.set x ⟨true, some (.node t c d (es.eraseIdx k))⟩).set y ⟨es[k].owns, some es[k]⟩

/-- **A run of `vec_truncate x n`** of a `Vec` of destructor values (`f`;
    `t`, `c`, `d` the `Vec`), dropping the elements of the list in that
    order. At the loop's head the `Vec` holds `es` and the index reads
    `k`:
    * `nil`: `es` is no longer than `k`; the loop ends;
    * `ok`: element `k` moves out to `y` (`bindOut`), whose frame runs to
      its end; the run goes on from there;
    * `panic`: element `k` moves out to `y`, whose frame's run panics,
      and the loop's with it. -/
inductive TruncRun (P : Prog) (y : Var) (f : Nat) (x : Var) (n : Expr) (t : Ty) (c d : Nat) :
    Mem → List Val → Res → Prop
  | nil {m : Mem} {k : Nat} {es : List Val} :
      ¬ Orphan m.sweepD → ¬ Orphan m.sweepD.sweepD →
      m.st x = some ⟨true, some (.node t c d es)⟩ →
      m.sweepD.alloc c = true → m.sweepD.alloc d = true → Eval m.sweepD n k → es.length ≤ k →
      TruncRun P y f x n t c d m [] (.ok m.sweepD.sweepD .skip)
  | ok {m m4 m5 : Mem} {s4 : Stmt} {k : Nat} {es ds : List Val} {r : Res} (hk : k < es.length) :
      ¬ Orphan m.sweepD → ¬ Orphan m.sweepD.sweepD →
      m.st x = some ⟨true, some (.node t c d es)⟩ →
      m.sweepD.sweepD.alloc c = true → m.sweepD.sweepD.alloc d = true →
      Eval m.sweepD.sweepD n k → m.st y = none →
      Settle P (bindOut m.sweepD.sweepD x y t c d es k hk).sweepD (.scopeD y f .skip) m4 s4 →
      Steps P m4 s4 (.ok m5 .skip) → ¬ Orphan m5.sweepD →
      TruncRun P y f x n t c d m5.sweepD ds r → TruncRun P y f x n t c d m (es[k] :: ds) r
  | panic {m m4 m5 : Mem} {s4 : Stmt} {k : Nat} {es : List Val} (hk : k < es.length) :
      ¬ Orphan m.sweepD → ¬ Orphan m.sweepD.sweepD →
      m.st x = some ⟨true, some (.node t c d es)⟩ →
      m.sweepD.sweepD.alloc c = true → m.sweepD.sweepD.alloc d = true →
      Eval m.sweepD.sweepD n k → m.st y = none →
      Settle P (bindOut m.sweepD.sweepD x y t c d es k hk).sweepD (.scopeD y f .skip) m4 s4 →
      Steps P m4 s4 (.panic m5) → TruncRun P y f x n t c d m [es[k]] (.panic m5)

/-- The binding step that moves element `k` out. -/
theorem bind_step {P : Prog} {y : Var} {f : Nat} {x : Var} {n : Expr} {t : Ty} {c d k : Nat}
    {es : List Val} {m : Mem} (hk : k < es.length) (hx : m.st x = some ⟨true, some (.node t c d es)⟩)
    (hc : m.alloc c = true) (hd : m.alloc d = true) (hn : Eval m n k) (hy : m.st y = none) :
    Step P m (.letd y f (.remove x n) .skip) (.ok (bindOut m x y t c d es k hk) (.scopeD y f .skip)) :=
  Step.letd hy (EvalR.remove hk hx hc hd hn)

/-- **The element moved out is element `k`.** From a store with no orphan,
    where the index has the one value `k`, the binding's step is forced. -/
theorem remove_binds_next {P : Prog} {y : Var} {f : Nat} {x : Var} {n : Expr} {t : Ty} {c d k : Nat}
    {es : List Val} {m : Mem} (hk : k < es.length) (hx : m.st x = some ⟨true, some (.node t c d es)⟩)
    (hc : m.alloc c = true) (hd : m.alloc d = true) (hn : Eval m n k)
    (hdet : ∀ k', Eval m n k' → k' = k) (hy : m.st y = none) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.letd y f (.remove x n) .skip) r ↔
      r = .ok (bindOut m x y t c d es k hk) (.scopeD y f .skip) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | letd _ hev =>
      cases hev with
      | remove _ hx' _ _ hi =>
        rw [hx] at hx'; cases hx'
        cases hdet _ hi; rfl
    | letdP hev =>
      cases hev with
      | removeOOB hx' hi hle =>
        rw [hx] at hx'; cases hx'
        cases hdet _ hi; omega
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact bind_step hk hx hc hd hn hy

/-- A `TruncRun` is a `WhileRun` of the truncation's loop. -/
theorem TruncRun.whileRun {P : Prog} {y : Var} {f : Nat} {x : Var} {n : Expr} {t : Ty} {c d : Nat}
    {m : Mem} {ds : List Val} {r : Res} (h : TruncRun P y f x n t c d m ds r) :
    WhileRun P (.lt n (.len x)) (.letd y f (.remove x n) .skip) m r := by
  induction h with
  | @nil m k es h1 h2 hx hc hd hn hle =>
    have he := Eval.lt (b := .len x) hn (Eval.len (x := x) ⟨hc, hd, Or.inl (by simpa using hx)⟩)
    simp only [Nat.not_lt.2 hle, ↓reduceIte] at he
    exact .done h1 he h2
  | @ok m m4 m5 s4 k es ds r hk h1 h2 hx hc hd hn hy hse hrun h5 _ ih =>
    have he := Eval.lt (b := .len x) (Eval.of_sweepD hn)
      (Eval.len (x := x) ⟨alloc_of_sweepD hc, alloc_of_sweepD hd, Or.inl (by simpa using hx)⟩)
    exact .ok h1 he (by simp [hk]) h2
      (.step (bind_step hk (by simpa using hx) hc hd hn (by simpa using hy)) hse hrun) h5 ih
  | @panic m m4 m5 s4 k es hk h1 h2 hx hc hd hn hy hse hrun =>
    have he := Eval.lt (b := .len x) (Eval.of_sweepD hn)
      (Eval.len (x := x) ⟨alloc_of_sweepD hc, alloc_of_sweepD hd, Or.inl (by simpa using hx)⟩)
    exact .panic h1 he (by simp [hk]) h2
      (.step (bind_step hk (by simpa using hx) hc hd hn (by simpa using hy)) hse hrun)

/-- **A2-drop.3b: `vec_truncate` of a `Vec` of destructor values, as a
    run.** The elements' frames run one after the other, each element's
    once, element `k` of the `Vec` as it is each time. -/
theorem trunc_runs {P : Prog} {y : Var} {f : Nat} {x : Var} {n : Expr} {t : Ty} {c d : Nat}
    {m : Mem} {ds : List Val} {r : Res} (h : TruncRun P y f x n t c d m ds r) :
    Steps P m (Stmt.vecTruncD y f x n) r :=
  while_runs h.whileRun

/-- `vec_clear` is the truncation to 0, so `trunc_runs` is its run too. -/
theorem vecClearD_eq (y : Var) (f : Nat) (x : Var) :
    Stmt.vecClearD y f x = Stmt.vecTruncD y f x (.lit 0) := rfl

/-- **`vec_set` over a `Vec` of destructor values, as a run.** Element `k`
    moves out to `y`, whose frame runs to its end, and then the insert of
    the new value is next. -/
theorem set_runs {P : Prog} {y : Var} {f : Nat} {x : Var} {i : Expr} {z : Var} {t : Ty}
    {c d k : Nat} {es : List Val} {m m4 m5 : Mem} {s4 : Stmt} (hk : k < es.length)
    (hx : m.st x = some ⟨true, some (.node t c d es)⟩) (hc : m.alloc c = true) (hd : m.alloc d = true)
    (hi : Eval m i k) (hy : m.st y = none)
    (hse : Settle P (bindOut m x y t c d es k hk).sweepD (.scopeD y f .skip) m4 s4)
    (hrun : Steps P m4 s4 (.ok m5 .skip)) (h5 : ¬ Orphan m5.sweepD) :
    Steps P m (Stmt.vecSetD y f x i z) (.ok m5.sweepD (.insert x i z)) :=
  .step (Step.seqL (bind_step hk hx hc hd hi hy)) (Settle.liftK Step.seqL hse)
    (Steps.trans (Steps.liftK (K := fun s => .seq s (.insert x i z)) Step.seqL hrun)
      (.step Step.seqSkip (.done h5) .refl))

end A2.Dtor
