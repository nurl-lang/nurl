module

public import A2.Dtor

@[expose] public section

/-! # A2-drop.3b: the drain's run, a theorem

`A2.Dtor`'s drain lemmas are one step each: at its end a destructor frame
`scopeD x f skip` whose `x` owns a `Vec` with an element hands element 0 to
a fresh destructor binding of its own (`scopeD_end_drains`, and nothing
else), whose frame calls `f` on it (`scopeD_end_runs_dtor`).  This file
proves what those steps add up to over a whole run.

* `scopeD_waits`: while the frame's body is not done, every step of the
  frame is a step of its body, or the frame catching a panic out of it.
  The frame takes no step of its own, so it starts no other element's
  destructor and does not end, until the element's frame (and the reaps
  that run inside it) is done.
* `drain_runs`: a `DrainRun` is the run of the drain, one element at a
  time from the front of the `Vec`: element 0 moves to a fresh `letd` of
  `f` (`.letd y f (.remove x (.lit 0)) .skip`), and that binding's run
  ends (normally, or with a panic). The frame's run is these runs in
  index order, each element's once, and stops at the frame's end with the
  `Vec` empty. A panic out of an element's run stops at the frame
  (`Step.scopeDPDrain`), and the drain goes on with the elements after
  it, the panic raised again after the frame (`wrapP`: one pending panic
  for each).  The runs it composes are the real ones (`Steps`, with the
  marking sweep and the reaps `Settle` does between steps), lifted
  through the frame and the pending panics (`Steps.liftK`).
* `drain_binds_next`: in such a run, from a store with no orphan, the
  step after the drain step is forced. It binds the `Vec`'s first element,
  in a destructor frame of its own, and leaves the rest in the `Vec` in
  their order.
-/

namespace A2.Dtor

/-- `s`, then `k` panics raised again: the frame's end after `k` element
    destructors panicked (`Step.scopeDPDrain` leaves `.seq · .panic`
    around the frame, one more for each). -/
def wrapP : Nat → Stmt → Stmt
  | 0, s => s
  | k + 1, s => wrapP k (.seq s .panic)

/-- A step lifts through the pending panics. -/
theorem wrapP_step {P : Prog} {m m' : Mem} {s s' : Stmt} :
    ∀ k, Step P m s (.ok m' s') → Step P m (wrapP k s) (.ok m' (wrapP k s'))
  | 0, h => h
  | k + 1, h => wrapP_step k (Step.seqL h)

/-- The reaps that end a step lift through a context whose steps are its
    hole's. -/
theorem Settle.liftK {P : Prog} {K : Stmt → Stmt}
    (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
    {m m2 : Mem} {s s2 : Stmt} (h : Settle P m s m2 s2) : Settle P m (K s) m2 (K s2) := by
  induction h with
  | done hn => exact .done hn
  | reap hs hr _ ih => exact .reap (hK hs) hr ih

/-- A run that ends normally lifts through such a context. -/
theorem Steps.liftK {P : Prog} {K : Stmt → Stmt}
    (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
    {m m' : Mem} {s s' : Stmt} (h : Steps P m s (.ok m' s')) : Steps P m (K s) (.ok m' (K s')) := by
  generalize hr : (Res.ok m' s') = r at h
  induction h with
  | refl => cases hr; exact .refl
  | step hst hse _ ih => exact .step (hK hst) (Settle.liftK hK hse) (ih hr)
  | panic _ => cases hr

/-- Runs compose: one that ends normally, then any run from where it ends. -/
theorem Steps.trans {P : Prog} {m m1 : Mem} {s s1 : Stmt} {r : Res}
    (h1 : Steps P m s (.ok m1 s1)) (h2 : Steps P m1 s1 r) : Steps P m s r := by
  generalize hr : (Res.ok m1 s1) = r1 at h1
  induction h1 with
  | refl => cases hr; exact h2
  | step hst hse _ ih => exact .step hst hse (ih hr)
  | panic _ => cases hr

/-- The drain's context: `x`'s frame, under `j` pending panics. -/
theorem frame_step {P : Prog} {x : Var} {f : Nat} (j : Nat) {m m' : Mem} {s s' : Stmt}
    (h : Step P m s (.ok m' s')) :
    Step P m (wrapP j (.scopeD x f s)) (.ok m' (wrapP j (.scopeD x f s'))) :=
  wrapP_step j (Step.scopeDIn h)

/-- **The frame waits for its body.** While a destructor frame's body is
    not done, the frame's every step is one of its body, or (a panic out
    of the body) the frame catching it. The frame's own steps, its
    destructor's call, the drain's next element, its end, are taken only
    at `skip`. A frame is no source statement, so no reap fires at it
    either (`Step.reap` fires at the redex inside). -/
theorem scopeD_waits {P : Prog} {x : Var} {f : Nat} {m : Mem} {B : Stmt} {r : Res}
    (hB : B ≠ .skip) (h : Step P m (.scopeD x f B) r) :
    (∃ m' B', Step P m B (.ok m' B') ∧ r = .ok m' (.scopeD x f B')) ∨
      ∃ m1, Step P m B (.panic m1) ∧
        (r = .ok m1 (.seq (.scopeD x f .skip) .panic) ∨ r = .panic (m1.remove x)) := by
  cases h with
  | reap hrs _ _ => cases hrs
  | scopeDIn hs => exact Or.inl ⟨_, _, hs, rfl⟩
  | scopeDEnd _ _ => exact absurd rfl hB
  | scopeDMoved _ => exact absurd rfl hB
  | scopeDDrain _ => exact absurd rfl hB
  | scopeDEmpty _ => exact absurd rfl hB
  | scopeDP hs _ _ => exact Or.inr ⟨_, hs, Or.inl rfl⟩
  | scopeDPDrain hs _ => exact Or.inr ⟨_, hs, Or.inl rfl⟩
  | scopeDPMoved hs _ => exact Or.inr ⟨_, hs, Or.inr rfl⟩
  | waitPanic hw => exact hw.elim

/-- **A run of the drain** of `x`'s frame (destructor `f`) from store `m`,
    `x` owning a `Vec` (`t`, `c`, `d`) of the elements `es`, to store `m'`,
    the `Vec` empty, `k` of the elements' destructors having panicked.
    Each element in turn, from the front: the frame's drain step
    (`Step.scopeDDrain`, from `m`) leaves element 0's binding to run,
    `.letd y f (.remove x (.lit 0)) .skip` with `y` fresh (`m.nv`); after
    the marking sweep and the reaps that end that step (`Settle`) it runs
    (`Steps`) to its end:
    * `ok`: normally, to `skip`, with the next run starting from where it
      ends;
    * `panic`: to a step that panics, with `x` still owning the rest. The
      frame catches the panic (`Step.scopeDPDrain`), and after that step's
      sweep and reaps (whose frames run to their ends, `Steps` to `skip`)
      the drain goes on, the panic pending. -/
inductive DrainRun (P : Prog) (x : Var) (f : Nat) (t : Ty) (c d : Nat) :
    Mem → List Val → Nat → Mem → Prop
  | nil {m : Mem} : m.st x = some ⟨true, some (.node t c d [])⟩ → DrainRun P x f t c d m [] 0 m
  | ok {m m1 m2 m3 : Mem} {s1 : Stmt} {e : Val} {es : List Val} {k : Nat} :
      m.st x = some ⟨true, some (.node t c d (e :: es))⟩ →
      Settle P { m with nv := m.nv + 1 }.sweepD (.letd m.nv f (.remove x (.lit 0)) .skip) m1 s1 →
      Steps P m1 s1 (.ok m2 .skip) →
      DrainRun P x f t c d m2 es k m3 → DrainRun P x f t c d m (e :: es) k m3
  | panic {m m1 m2 m3 m4 m5 m6 : Mem} {s1 s2 s4 : Stmt} {e : Val} {es : List Val} {k : Nat} :
      m.st x = some ⟨true, some (.node t c d (e :: es))⟩ →
      Settle P { m with nv := m.nv + 1 }.sweepD (.letd m.nv f (.remove x (.lit 0)) .skip) m1 s1 →
      Steps P m1 s1 (.ok m2 s2) → Step P m2 s2 (.panic m3) →
      m3.st x = some ⟨true, some (.node t c d es)⟩ →
      Settle P m3.sweepD .skip m4 s4 → Steps P m4 s4 (.ok m5 .skip) →
      DrainRun P x f t c d m5 es k m6 → DrainRun P x f t c d m (e :: es) (k + 1) m6

/-- **A2-drop.3b: the drain, as a run.** The run of `x`'s frame (under `j`
    panics already pending) is the elements' runs in index order, each
    element's once. It reaches the frame's end with the `Vec` empty and
    one more panic pending for each destructor that panicked. The step
    from there frees the empty `Vec` (`scopeD_end_empty`) and raises the
    first pending panic. -/
theorem drain_runs {P : Prog} {x : Var} {f : Nat} {t : Ty} {c d : Nat} {m m' : Mem}
    {es : List Val} {k : Nat} (h : DrainRun P x f t c d m es k m') :
    ∀ j, Steps P m (wrapP j (.scopeD x f .skip)) (.ok m' (wrapP (j + k) (.scopeD x f .skip))) := by
  induction h with
  | nil _ => intro j; exact .refl
  | ok hx hse hrun _ ih =>
    intro j
    exact .step (wrapP_step j (Step.scopeDDrain hx)) (Settle.liftK (frame_step j) hse)
      (Steps.trans (Steps.liftK (frame_step j) hrun) (ih j))
  | @panic m m1 m2 m3 m4 m5 m6 s1 s2 s4 e es k hx hse hrun hp hx3 hse3 hrun3 _ ih =>
    intro j
    have hcatch : Step P m2 (wrapP j (.scopeD x f s2)) (.ok m3 (wrapP (j + 1) (.scopeD x f .skip))) :=
      wrapP_step j (Step.scopeDPDrain hp hx3)
    have hrest := ih (j + 1)
    rw [show j + 1 + k = j + (k + 1) by omega] at hrest
    exact .step (wrapP_step j (Step.scopeDDrain hx)) (Settle.liftK (frame_step j) hse)
      (Steps.trans (Steps.liftK (frame_step j) hrun)
        (.step hcatch (Settle.liftK (frame_step (j + 1)) hse3)
          (Steps.trans (Steps.liftK (frame_step (j + 1)) hrun3) hrest)))

/-- **The element a drain step hands out is the `Vec`'s first.** After the
    frame's drain step, from a store with no orphan (no reap first), the
    binding's step is forced: it moves element 0 into the fresh binding
    `y`, in a destructor frame of its own, and leaves the elements after
    it in the `Vec`, in their order. Run after run, the elements' frames
    therefore come in index order. -/
theorem drain_binds_next {P : Prog} {x y : Var} {f : Nat} {m : Mem} {t : Ty} {c d : Nat}
    {e : Val} {es : List Val} (hx : m.st x = some ⟨true, some (.node t c d (e :: es))⟩)
    (hy : m.st y = none) (hc : m.alloc c = true) (hd : m.alloc d = true) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.letd y f (.remove x (.lit 0)) .skip) r ↔
      r = .ok ((m.set x ⟨true, some (.node t c d es)⟩).set y ⟨e.owns, some e⟩) (.scopeD y f .skip) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hk _ => exact (hno ⟨_, _, _, _, _, hk⟩).elim
    | letd _ hev =>
      cases hev with
      | remove _ hx' _ _ hi =>
        rw [hx] at hx'; cases hx'
        cases hi; rfl
    | letdP hev =>
      cases hev with
      | removeOOB hx' hi hle => rw [hx] at hx'; cases hx'; cases hi; simp at hle
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.letd hy (EvalR.remove (n := 0) (by simp) hx hc hd Eval.lit)

end A2.Dtor
