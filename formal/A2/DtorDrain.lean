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
* `ends_run`, `unwinds_run`: nested destructor frames (`nestD`, a struct's
  fields in its glue, say) end innermost first on the normal path. On a
  panic each frame that owns its value catches it (`scopeD_catches`),
  runs its end once and raises it again for the next frame out.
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

/-! ## Nested destructor frames: each runs once, innermost first

A binding's fields in their glue, the bindings of a block, the drain's
element under its `Vec`'s frame: destructor frames nest. `nestD fs s` is
`s` under the frames `fs`, innermost first. On the normal path, the
frames end innermost first, each running its destructor
(`ends_run`). On the panic path, the panic stops at the innermost frame,
which runs its end and raises it again, and so on outwards
(`unwinds_run`). No frame is skipped, and none runs twice: once its end
is taken the frame is gone. Each frame's own end is `scopeD_end_runs_dtor`
/ `scopeD_panic_runs_dtor` (a value) or `drain_runs` (a `Vec`). -/

/-- `s` under the destructor frames `fs`, the innermost first. -/
def nestD : List (Var × Nat) → Stmt → Stmt
  | [], s => s
  | (x, f) :: fs, s => nestD fs (.scopeD x f s)

/-- A step lifts through the frames. -/
theorem nestD_step {P : Prog} {m m' : Mem} :
    ∀ (fs : List (Var × Nat)) {s s' : Stmt}, Step P m s (.ok m' s') →
      Step P m (nestD fs s) (.ok m' (nestD fs s'))
  | [], _, _, h => h
  | (_, _) :: fs, _, _, h => nestD_step fs (Step.scopeDIn h)

/-- **A frame catches a panic out of its body** while its binding owns a
    value (a struct, an enum, or a `Vec` to drain). It is left at its end,
    and the panic is raised again after it. -/
theorem scopeD_catches {P : Prog} {x : Var} {f : Nat} {m m1 : Mem} {s : Stmt} {v : Val}
    (hs : Step P m s (.panic m1)) (hx : m1.st x = some ⟨true, some v⟩) :
    Step P m (.scopeD x f s) (.ok m1 (.seq (.scopeD x f .skip) .panic)) := by
  cases v with
  | node t c d es => exact Step.scopeDPDrain hs hx
  | _ => exact Step.scopeDP hs hx rfl

/-- The normal path: the frames' ends, innermost first, each a run of the
    frame `scopeD x f skip` to its end (its destructor's call, or its
    drain, and its binding's scope's end). -/
inductive EndRun (P : Prog) : List (Var × Nat) → Mem → Mem → Prop
  | nil {m : Mem} : EndRun P [] m m
  | cons {x : Var} {f : Nat} {fs : List (Var × Nat)} {m m1 m2 : Mem} :
      Steps P m (.scopeD x f .skip) (.ok m1 .skip) → EndRun P fs m1 m2 →
      EndRun P ((x, f) :: fs) m m2

/-- **The normal path through nested frames**: with the body done, the run
    is the frames' ends, innermost first, each once. -/
theorem ends_run {P : Prog} {fs : List (Var × Nat)} {m m' : Mem} (h : EndRun P fs m m') :
    Steps P m (nestD fs .skip) (.ok m' .skip) := by
  induction h with
  | nil => exact .refl
  | @cons x f fs _ _ _ hrun _ ih => exact Steps.trans (Steps.liftK (nestD_step fs) hrun) ih

/-- The panic path: a panic out of `s` under the frames, the innermost
    first. A frame whose binding owns a value catches it (`scopeD_catches`):
    after the sweep and the reaps (`Settle`), the frame's end runs (its
    destructor, or its drain), up to the panic raised again, which the next
    frame out catches in turn. A frame whose binding was moved out runs
    nothing and passes the panic on (`Step.scopeDPMoved`). The run stops
    at the statement left once every frame is passed (`s'`, the panic going
    on). -/
inductive UnwindRun (P : Prog) : List (Var × Nat) → Mem → Stmt → Mem → Stmt → Prop
  | nil {m : Mem} {s : Stmt} : UnwindRun P [] m s m s
  | dtor {x : Var} {f : Nat} {fs : List (Var × Nat)} {m m1 m2 m3 m4 : Mem} {s s2 s4 : Stmt} {v : Val} :
      Step P m s (.panic m1) → m1.st x = some ⟨true, some v⟩ →
      Settle P m1.sweepD (.seq (.scopeD x f .skip) .panic) m2 s2 →
      Steps P m2 s2 (.ok m3 .panic) →
      UnwindRun P fs m3 .panic m4 s4 → UnwindRun P ((x, f) :: fs) m s m4 s4
  | moved {x : Var} {f : Nat} {fs : List (Var × Nat)} {m m1 m2 : Mem} {s s2 : Stmt} :
      Step P m s (.panic m1) → m1.st x = some ⟨true, none⟩ →
      UnwindRun P fs m (.scopeD x f s) m2 s2 → UnwindRun P ((x, f) :: fs) m s m2 s2

/-- **The panic path through nested frames**: a panic out of the body is
    caught by each frame that still owns its binding's value, innermost
    first, and each runs its end once before the panic reaches the next
    frame out. -/
theorem unwinds_run {P : Prog} {fs : List (Var × Nat)} {m m' : Mem} {s s' : Stmt}
    (h : UnwindRun P fs m s m' s') : Steps P m (nestD fs s) (.ok m' s') := by
  induction h with
  | nil => exact .refl
  | @dtor x f fs _ _ _ _ _ _ _ _ _ hs hx hse hrun _ ih =>
    exact .step (nestD_step fs (scopeD_catches hs hx)) (Settle.liftK (nestD_step fs) hse)
      (Steps.trans (Steps.liftK (nestD_step fs) hrun) ih)
  | moved _ _ _ ih => exact ih

/-- …and a frame whose binding was moved out passes the panic on at once,
    its binding gone (`UnwindRun.moved`'s step). -/
theorem scopeD_moved_passes {P : Prog} {x : Var} {f : Nat} {m m1 : Mem} {s : Stmt}
    (hs : Step P m s (.panic m1)) (hx : m1.st x = some ⟨true, none⟩) :
    Step P m (.scopeD x f s) (.panic (m1.remove x)) :=
  Step.scopeDPMoved hs hx

/-! ## From a frame's end into its destructor's body -/

/-- The store after a call of a one-`sink`-parameter function `fn` takes
    `x`'s value `v` into its parameter (slot `m.nv`) and readies the
    result slot `r`. -/
def sinkCallMem (m : Mem) (fn : Fn) (x r : Var) (v : Val) : Mem :=
  { ((((m.set x ⟨true, none⟩).set (m.nv + 0) ⟨true, some v⟩)).set r ⟨fn.resOwn, none⟩).set
      (m.nv + 1) ⟨fn.resOwn, none⟩ with nv := m.nv + fn.nvars }

/-- **A call of a function with one `sink` parameter is forced.** From a
    store with no orphan, `x` owning `v` and the result slot free, the
    call's step moves `v` from `x` into the parameter's slot, the first of
    the callee's (`m.nv`), and starts the callee's body
    (`callStmt`, the parameter in a `scope` of its own: `wrapParams`). -/
theorem sink_call_binds {P : Prog} {f : Nat} {fn : Fn} {T : Ty} (hfn : P[f]? = some fn)
    (hps : fn.params = [(.sink, T)]) {m : Mem} {x r : Var} {v : Val} {s : Stmt}
    (hx : m.st x = some ⟨true, some v⟩) (hr : m.st r = none) (hno : ¬ Orphan m) :
    ∀ res, Step P m (.letcall r f [x] s) res ↔
      res = .ok (sinkCallMem m fn x r v) (callStmt fn [x] m.nv r s) := by
  intro res
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | letcall hf _ hb =>
      rw [hfn] at hf; cases hf
      rw [hps] at hb
      cases hb with
      | sink hx' hb' =>
        rw [hx] at hx'; cases hx'
        cases hb'
        simp [sinkCallMem, hps]
    | waitPanic hw => exact hw.elim
  · rintro rfl
    have hb : BindParams m fn.params [x] m.nv 0
        ((m.set x ⟨true, none⟩).set (m.nv + 0) ⟨true, some v⟩) := by
      rw [hps]; exact .sink hx .nil
    have := Step.letcall (P := P) (s := s) hfn hr hb
    simpa [sinkCallMem, hps] using this

/-- **A2-drop: from a frame's end into its destructor's body.** The end of
    a destructor frame whose binding owns a value that is no `Vec`
    (`Step.scopeDEnd`) calls the destructor with the value, and that call
    binds it to the destructor's one `sink` parameter, `x` left moved: a
    run of two steps, each with its marking sweep, from the frame's end to
    the destructor's body. (Where no orphan waits at either step.) -/
theorem glue_end_calls {P : Prog} {f : Nat} {fn : Fn} {T : Ty} (hfn : P[f]? = some fn)
    (hps : fn.params = [(.sink, T)]) {m : Mem} {x : Var} {v : Val}
    (hx : m.st x = some ⟨true, some v⟩) (hv : v.isNode = false) (hr : m.st m.nv = none)
    (hno1 : ¬ Orphan { m with nv := m.nv + 1 }.sweepD)
    (hno2 : ¬ Orphan (sinkCallMem { m with nv := m.nv + 1 }.sweepD fn x m.nv v).sweepD) :
    Steps P m (.scopeD x f .skip)
      (.ok (sinkCallMem { m with nv := m.nv + 1 }.sweepD fn x m.nv v).sweepD
        (.scope x (callStmt fn [x] (m.nv + 1) m.nv .skip))) := by
  have h2 := (sink_call_binds (P := P) (s := .skip) hfn hps (m := { m with nv := m.nv + 1 }.sweepD)
    (x := x) (r := m.nv) (v := v) (by simpa using hx) (by simpa using hr) hno1 _).2 rfl
  exact .step (Step.scopeDEnd hx hv) (.done hno1)
    (.step (Step.scopeIn h2) (.done hno2) .refl)

/-- Every glue (a struct's, an enum's, a closure environment's, an
    `impl Drop`'s) takes its value as its one `sink` parameter, so
    `glue_end_calls` is the run from its frame's end into its body. -/
theorem glue_kinds_end_calls {P : Prog} {f : Nat} {t : Ty}
    (hg : GlueOK P f t ∨ (∃ h i, ImplGlueOK P f t h i) ∨ EnumGlueOK P f t ∨ ClosureGlueOK P f t)
    {m : Mem} {x : Var} {v : Val}
    (hx : m.st x = some ⟨true, some v⟩) (hv : v.isNode = false) (hr : m.st m.nv = none) :
    ∃ fn, P[f]? = some fn ∧ fn.params = [(.sink, .dtor f t)] ∧
      (¬ Orphan { m with nv := m.nv + 1 }.sweepD →
       ¬ Orphan (sinkCallMem { m with nv := m.nv + 1 }.sweepD fn x m.nv v).sweepD →
       Steps P m (.scopeD x f .skip)
        (.ok (sinkCallMem { m with nv := m.nv + 1 }.sweepD fn x m.nv v).sweepD
          (.scope x (callStmt fn [x] (m.nv + 1) m.nv .skip)))) := by
  obtain ⟨fn, hfn, hps, _, _⟩ := sinkOf hg
  exact ⟨fn, hfn, hps, fun h1 h2 => glue_end_calls hfn hps hx hv hr h1 h2⟩

/-! ## An enum's glue: the arm of the variant that is there -/

/-- **The test on the variant takes the arm of the variant that is there.**
    From a store with no orphan, where `p` holds a left value, the step of
    `ite (isl p) a b` is to `a`, and nothing else. -/
theorem isl_arm {P : Prog} {m : Mem} {p : Var} {o : Bool} {v : Val} {a b : Stmt}
    (hp : m.st p = some ⟨o, some (.inl v)⟩) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.ite (.isl p) a b) r ↔ r = .ok m a := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | iteT he _ => rfl
    | iteF he =>
      cases he with
      | isr hp' => rw [hp] at hp'; cases hp'
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.iteT (Eval.isl hp) (by decide)

/-- Where `p` holds a right value, the step is to `b`, and nothing else. -/
theorem isr_arm {P : Prog} {m : Mem} {p : Var} {o : Bool} {v : Val} {a b : Stmt}
    (hp : m.st p = some ⟨o, some (.inr v)⟩) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.ite (.isl p) a b) r ↔ r = .ok m b := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | iteT he hn =>
      cases he with
      | isl hp' => rw [hp] at hp'; cases hp'
      | isr _ => exact absurd rfl hn
    | iteF he => rfl
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.iteF (Eval.isr hp)

/-- **An enum's glue runs the arm of the variant its value is** (AGORA-1172).
    The glue's body tests its parameter's tag (`EnumGlueOK`: `ite (isl 0)
    sa sb`). Under any renaming a call applies, from a store with no
    orphan, its first step is to `sa` where the parameter holds a left
    value, to `sb` where it holds a right one, and nothing else. -/
theorem enum_glue_arm {P : Prog} {f : Nat} {a b : Ty} (h : EnumGlueOK P f (.sum a b)) :
    ∃ fn sa sb, P[f]? = some fn ∧ fn.body = .ite (.isl 0) sa sb ∧
      ∀ (ρ : Var → Var) (m : Mem) (o : Bool) (v : Val), ¬ Orphan m →
        (m.st (ρ 0) = some ⟨o, some (.inl v)⟩ →
          ∀ r, Step P m (fn.body.rename ρ) r ↔ r = .ok m (sa.rename ρ)) ∧
        (m.st (ρ 0) = some ⟨o, some (.inr v)⟩ →
          ∀ r, Step P m (fn.body.rename ρ) r ↔ r = .ok m (sb.rename ρ)) := by
  obtain ⟨fn, sa, sb, hfn, _, hb, _⟩ := enum_glue_body h
  refine ⟨fn, sa, sb, hfn, hb, fun ρ m o v hno => ⟨fun hp => ?_, fun hp => ?_⟩⟩
  · rw [hb]; exact isl_arm hp hno
  · rw [hb]; exact isr_arm hp hno

/-! ## A struct's glue: its fields, each a binding of its own -/

/-- **Taking a struct apart is forced.** From a store with no orphan, where
    `y` owns a pair and the two fresh slots are free and distinct, the step
    of `unpair y x z s` moves the fields into `x` and `z`, `y` left moved,
    and nothing else. -/
theorem unpair_forced {P : Prog} {m : Mem} {y x z : Var} {s : Stmt} {v w : Val}
    (hy : m.st y = some ⟨true, some (.pair v w)⟩) (hx : m.st x = none) (hz : m.st z = none)
    (hxz : x ≠ z) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.unpair y x z s) r ↔
      r = .ok (((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).set z ⟨w.owns, some w⟩)
        (.scope x (.scope z s)) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | unpair hy' _ _ _ => rw [hy] at hy'; cases hy'; rfl
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.unpair hy hx hz hxz

/-- **A struct's glue takes its value apart first thing** (AGORA-1172). The
    glue's body is `unpair 0 x z s` (`GlueOK`). Under any renaming a call
    applies, from a store with no orphan where the parameter owns the
    struct, its first step binds each field to a binding of its own, and
    nothing else: the fields' `letd` frames in `s` run from there
    (`ends_run`, `unwinds_run`). -/
theorem struct_glue_unpairs {P : Prog} {f : Nat} {t : Ty} (h : GlueOK P f t) :
    ∃ fn x z s, P[f]? = some fn ∧ fn.body = .unpair 0 x z s ∧ s.pureGlue = true ∧
      ∀ (ρ : Var → Var) (m : Mem) (v w : Val), ¬ Orphan m →
        m.st (ρ 0) = some ⟨true, some (.pair v w)⟩ → m.st (ρ x) = none → m.st (ρ z) = none →
        ρ x ≠ ρ z →
        ∀ r, Step P m (fn.body.rename ρ) r ↔
          r = .ok (((m.set (ρ 0) ⟨true, none⟩).set (ρ x) ⟨v.owns, some v⟩).set (ρ z) ⟨w.owns, some w⟩)
            (.scope (ρ x) (.scope (ρ z) (s.rename ρ))) := by
  obtain ⟨fn, _, _, hfn, _, _, _, _, _, _, _, _, x, z, s, hb, hg⟩ := h
  refine ⟨fn, x, z, s, hfn, hb, hg, fun ρ m v w hno hy hx hz hxz => ?_⟩
  rw [hb]
  exact unpair_forced hy hx hz hxz hno

/-- The inside of a call of a glue (one `sink` parameter, an integer
    result not owned) on a frame's end, its result slot `n`, around the
    glue's body `s` renamed to its frame (`callStmt`, `callIn`). -/
def glueIn (n : Var) (s : Stmt) : Stmt :=
  .scope n (.seq (.scope (n + 2) (.seq (.frozen (List.range (n + 1)) []
    (.scope (n + 1) s)) (.assign n (.var (n + 2))))) .skip)

/-- A step lifts through the call's frames. -/
theorem glueIn_step {P : Prog} {m m' : Mem} {n : Var} {s s' : Stmt}
    (h : Step P m s (.ok m' s')) : Step P m (glueIn n s) (.ok m' (glueIn n s')) :=
  Step.scopeIn (Step.seqL (Step.scopeIn (Step.seqL (Step.frozenIn (Step.scopeIn h)))))

/-- A glue's call on a frame's end is `glueIn` of its body, its variables
    placed from the frame's base. -/
theorem callStmt_glue {fn : Fn} {T : Ty} (hps : fn.params = [(.sink, T)]) (hres : fn.resOwn = false)
    (x n : Var) :
    callStmt fn [x] (n + 1) n .skip = glueIn n (fn.body.rename (fun v => n + 1 + v)) := by
  have hton : fn.thruOn = [] := Fn.thruOn_nil (by simp [hps])
  simp [callStmt, callIn, resFrame, glueIn, hres, hps, inoutArgs, wrapParams, Fn.wps, Fn.inB_nil hton, Fn.ownArgs_nil hton]
  congr 1; funext v; unfold callRen
  rcases v with _ | v <;> simp

/-- The store a glue's body starts from, after a frame's end called it on
    `x`'s value `v` (`glue_end_calls`). -/
noncomputable def glueMem (m : Mem) (fn : Fn) (x : Var) (v : Val) : Mem :=
  (sinkCallMem { m with nv := m.nv + 1 }.sweepD fn x m.nv v).sweepD

/-- **A struct's destructor, from its frame's end to its fields bound**
    (AGORA-1172). The end of a destructor frame whose binding owns a struct
    calls the struct's glue, which binds it to its `sink` parameter and
    takes it apart, each field to a binding of its own: a run of three
    steps, each with its marking sweep (`glue_end_calls`,
    `struct_glue_unpairs`). From there the fields' `letd` frames in the
    glue's tail run (`ends_run`, `unwinds_run`). Where no orphan waits at
    any step. -/
theorem struct_end_unpairs {P : Prog} {f : Nat} {t : Ty} (h : GlueOK P f t) :
    ∃ fn y z s, P[f]? = some fn ∧ fn.body = .unpair 0 y z s ∧ s.pureGlue = true ∧
      ∀ (m : Mem) (x : Var) (a b : Val),
        m.st x = some ⟨true, some (.pair a b)⟩ → m.st m.nv = none →
        (glueMem m fn x (.pair a b)).st (m.nv + 1 + y) = none →
        (glueMem m fn x (.pair a b)).st (m.nv + 1 + z) = none → y ≠ z →
        ¬ Orphan { m with nv := m.nv + 1 }.sweepD → ¬ Orphan (glueMem m fn x (.pair a b)) →
        ¬ Orphan ((((glueMem m fn x (.pair a b)).set (m.nv + 1) ⟨true, none⟩).set (m.nv + 1 + y)
            ⟨a.owns, some a⟩).set (m.nv + 1 + z) ⟨b.owns, some b⟩).sweepD →
        Steps P m (.scopeD x f .skip)
          (.ok ((((glueMem m fn x (.pair a b)).set (m.nv + 1) ⟨true, none⟩).set (m.nv + 1 + y)
              ⟨a.owns, some a⟩).set (m.nv + 1 + z) ⟨b.owns, some b⟩).sweepD
            (.scope x (glueIn m.nv (.scope (m.nv + 1 + y) (.scope (m.nv + 1 + z)
              (s.rename (fun v => m.nv + 1 + v))))))) := by
  obtain ⟨fn, a0, b0, hfn, ht, hps, _, hres, _, _, _, _, y, z, s, hb, hg⟩ := h
  refine ⟨fn, y, z, s, hfn, hb, hg, fun m x a b hx hr hy hz hyz hno1 hno2 hno3 => ?_⟩
  have h1 := glue_end_calls (P := P) hfn hps hx rfl hr hno1 hno2
  rw [callStmt_glue hps hres] at h1
  have hp : (glueMem m fn x (.pair a b)).st (m.nv + 1 + 0) = some ⟨true, some (.pair a b)⟩ := by
    simp [glueMem, sinkCallMem, Mem.set, upd]
  have h2 := (unpair_forced (P := P) (s := s.rename (fun v => m.nv + 1 + v)) hp hy hz
    (fun h => hyz (Nat.add_left_cancel h)) hno2 _).2 rfl
  rw [hb] at h1
  exact Steps.trans h1 (.step (Step.scopeIn (glueIn_step h2)) (.done hno3) .refl)

/-! ## A glue's tail: each hand-over to a `letd` is forced

A glue's tail (`Stmt.pureGlue`) is `letd`s of a binding (`var`), of an
enum's payload (`takel` / `taker`) and `unpair`s, ending in an `assign`
of an expression or `skip`. From a store with no orphan each of its
hand-overs has one step, into the `letd`'s destructor frame; `unpair`'s
is `unpair_forced`. -/

/-- A `letd` of an owned binding moves its value into the frame, and
    nothing else. -/
theorem letd_var_forced {P : Prog} {m : Mem} {x y : Var} {f : Nat} {s : Stmt} {v : Val}
    (hy : m.st y = some ⟨true, some v⟩) (hx : m.st x = none) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.letd x f (.var y) s) r ↔
      r = .ok ((m.set y ⟨true, none⟩).set x ⟨true, some v⟩) (.scopeD x f s) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | letd _ he =>
      cases he with
      | moveOwn hy' => rw [hy] at hy'; cases hy'; rfl
      | copy hy' => rw [hy] at hy'; cases hy'
    | letdP he => cases he
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.letd hx (EvalR.moveOwn hy)

/-- A `letd` of a left payload moves it into the frame, and nothing else
    (the panic of the other variant is refuted by the value there). -/
theorem letd_takel_forced {P : Prog} {m : Mem} {x y : Var} {f : Nat} {s : Stmt} {v : Val}
    (hy : m.st y = some ⟨true, some (.inl v)⟩) (hx : m.st x = none) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.letd x f (.takel y) s) r ↔
      r = .ok ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩) (.scopeD x f s) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | letd _ he =>
      cases he with
      | takel hy' => rw [hy] at hy'; cases hy'; rfl
    | letdP he =>
      cases he with
      | takelP hy' => rw [hy] at hy'; cases hy'
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.letd hx (EvalR.takel hy)

/-- …and of a right payload. -/
theorem letd_taker_forced {P : Prog} {m : Mem} {x y : Var} {f : Nat} {s : Stmt} {v : Val}
    (hy : m.st y = some ⟨true, some (.inr v)⟩) (hx : m.st x = none) (hno : ¬ Orphan m) :
    ∀ r, Step P m (.letd x f (.taker y) s) r ↔
      r = .ok ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩) (.scopeD x f s) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | letd _ he =>
      cases he with
      | taker hy' => rw [hy] at hy'; cases hy'; rfl
    | letdP he =>
      cases he with
      | takerP hy' => rw [hy] at hy'; cases hy'
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.letd hx (EvalR.taker hy)

/-! ## A glue's tail and a struct's destructor, each as one run -/

/-- A frame a glue's tail enters: a `letd`'s destructor frame, or one of
    `unpair`'s two field scopes. -/
inductive Fr
  | dtor (x : Var) (f : Nat)
  | bind (x : Var)

/-- The frame around a statement. -/
def Fr.wrap : Fr → Stmt → Stmt
  | .dtor x f, b => .scopeD x f b
  | .bind x, b => .scope x b

/-- A step lifts through a frame. -/
theorem Fr.wrap_step {P : Prog} {m m' : Mem} (a : Fr) {s s' : Stmt}
    (h : Step P m s (.ok m' s')) : Step P m (a.wrap s) (.ok m' (a.wrap s')) := by
  cases a with
  | dtor x f => exact Step.scopeDIn h
  | bind x => exact Step.scopeIn h

/-- `s` under the frames `fs`, the innermost first. -/
def nestF : List Fr → Stmt → Stmt
  | [], s => s
  | a :: fs, s => nestF fs (a.wrap s)

/-- A step lifts through the frames. -/
theorem nestF_step {P : Prog} {m m' : Mem} :
    ∀ (fs : List Fr) {s s' : Stmt}, Step P m s (.ok m' s') →
      Step P m (nestF fs s) (.ok m' (nestF fs s'))
  | [], _, _, h => h
  | a :: fs, _, _, h => nestF_step fs (a.wrap_step h)

/-- Frames entered later are outer ones. -/
theorem nestF_append : ∀ (fs gs : List Fr) (s : Stmt), nestF (fs ++ gs) s = nestF gs (nestF fs s)
  | [], _, _ => rfl
  | _ :: fs, gs, _ => nestF_append fs gs _

/-- The entry of a glue's tail: its hand-overs, each a step with its
    marking sweep and no orphan after it, down to its last statement `u`,
    under the frames they enter. -/
inductive EntryRun (P : Prog) : Mem → Stmt → List Fr → Mem → Stmt → Prop
  | fin {m : Mem} {u : Stmt} : EntryRun P m u [] m u
  | var {m m' : Mem} {x y : Var} {g : Nat} {k u : Stmt} {v : Val} {fs : List Fr} :
      m.st y = some ⟨true, some v⟩ → m.st x = none →
      ¬ Orphan ((m.set y ⟨true, none⟩).set x ⟨true, some v⟩).sweepD →
      EntryRun P ((m.set y ⟨true, none⟩).set x ⟨true, some v⟩).sweepD k fs m' u →
      EntryRun P m (.letd x g (.var y) k) (fs ++ [.dtor x g]) m' u
  | takel {m m' : Mem} {x y : Var} {g : Nat} {k u : Stmt} {v : Val} {fs : List Fr} :
      m.st y = some ⟨true, some (.inl v)⟩ → m.st x = none →
      ¬ Orphan ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).sweepD →
      EntryRun P ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).sweepD k fs m' u →
      EntryRun P m (.letd x g (.takel y) k) (fs ++ [.dtor x g]) m' u
  | taker {m m' : Mem} {x y : Var} {g : Nat} {k u : Stmt} {v : Val} {fs : List Fr} :
      m.st y = some ⟨true, some (.inr v)⟩ → m.st x = none →
      ¬ Orphan ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).sweepD →
      EntryRun P ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).sweepD k fs m' u →
      EntryRun P m (.letd x g (.taker y) k) (fs ++ [.dtor x g]) m' u
  | unpair {m m' : Mem} {y x z : Var} {k u : Stmt} {v w : Val} {fs : List Fr} :
      m.st y = some ⟨true, some (.pair v w)⟩ → m.st x = none → m.st z = none → x ≠ z →
      ¬ Orphan (((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).set z ⟨w.owns, some w⟩).sweepD →
      EntryRun P (((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).set z ⟨w.owns, some w⟩).sweepD
        k fs m' u →
      EntryRun P m (.unpair y x z k) (fs ++ [.bind z, .bind x]) m' u

/-- **A glue tail's entry is a run** into its last statement, under the
    frames its hand-overs entered. -/
theorem entry_runs {P : Prog} {m m' : Mem} {t u : Stmt} {fs : List Fr}
    (h : EntryRun P m t fs m' u) : Steps P m t (.ok m' (nestF fs u)) := by
  induction h with
  | fin => exact .refl
  | @var _ _ x _ g _ _ _ fs hy hx hno _ ih =>
    rw [nestF_append]
    exact .step (Step.letd hx (EvalR.moveOwn hy)) (.done hno)
      (Steps.liftK (K := fun b => Stmt.scopeD x g b) (fun h => Step.scopeDIn h) ih)
  | @takel _ _ x _ g _ _ _ fs hy hx hno _ ih =>
    rw [nestF_append]
    exact .step (Step.letd hx (EvalR.takel hy)) (.done hno)
      (Steps.liftK (K := fun b => Stmt.scopeD x g b) (fun h => Step.scopeDIn h) ih)
  | @taker _ _ x _ g _ _ _ fs hy hx hno _ ih =>
    rw [nestF_append]
    exact .step (Step.letd hx (EvalR.taker hy)) (.done hno)
      (Steps.liftK (K := fun b => Stmt.scopeD x g b) (fun h => Step.scopeDIn h) ih)
  | @unpair _ _ _ x z _ _ _ _ fs hy hx hz hxz hno _ ih =>
    rw [nestF_append]
    exact .step (Step.unpair hy hx hz hxz) (.done hno)
      (Steps.liftK (K := fun s => Stmt.scope x (Stmt.scope z s))
        (fun h => Step.scopeIn (Step.scopeIn h)) ih)

/-- The frames' ends, innermost first: a destructor frame's run to its
    end (its destructor, or its drain), a field scope's end. -/
inductive EndRunF (P : Prog) : List Fr → Mem → Mem → Prop
  | nil {m : Mem} : EndRunF P [] m m
  | cons {a : Fr} {fs : List Fr} {m m1 m2 : Mem} :
      Steps P m (a.wrap .skip) (.ok m1 .skip) → EndRunF P fs m1 m2 → EndRunF P (a :: fs) m m2

/-- **The frames end innermost first**, each once. -/
theorem endsF_run {P : Prog} {fs : List Fr} {m m' : Mem} (h : EndRunF P fs m m') :
    Steps P m (nestF fs .skip) (.ok m' .skip) := by
  induction h with
  | nil => exact .refl
  | @cons a fs _ _ _ hrun _ ih => exact Steps.trans (Steps.liftK (nestF_step fs) hrun) ih

/-- **A glue's tail, as one run** (AGORA-1172): its hand-overs, each into a
    frame of its own (`entry_runs`; each forced: `letd_var_forced`,
    `letd_takel_forced`, `letd_taker_forced`, `unpair_forced`), its last
    statement, then the frames' ends, innermost first, each once
    (`endsF_run`). -/
theorem glue_tail_runs {P : Prog} {m m1 m2 m3 : Mem} {t u : Stmt} {fs : List Fr}
    (he : EntryRun P m t fs m1 u) (hu : Steps P m1 u (.ok m2 .skip)) (hend : EndRunF P fs m2 m3) :
    Steps P m t (.ok m3 .skip) :=
  Steps.trans (entry_runs he) (Steps.trans (Steps.liftK (nestF_step fs) hu) (endsF_run hend))

/-- **A struct's destructor, as one run** (AGORA-1172): from its frame's
    end, through the glue's call and its taking the struct apart
    (`struct_end_unpairs`), through the glue's tail with every field's
    frame entered and ended once (`glue_tail_runs`), to the glue's body
    done, its field scopes and its call's frames left to close. -/
theorem struct_dtor_runs {P : Prog} {f : Nat} {t : Ty} (h : GlueOK P f t) :
    ∃ fn y z s, P[f]? = some fn ∧ fn.body = .unpair 0 y z s ∧ s.pureGlue = true ∧
      ∀ (m : Mem) (x : Var) (a b : Val) {m1 m2 m3 : Mem} {u : Stmt} {fs : List Fr},
        m.st x = some ⟨true, some (.pair a b)⟩ → m.st m.nv = none →
        (glueMem m fn x (.pair a b)).st (m.nv + 1 + y) = none →
        (glueMem m fn x (.pair a b)).st (m.nv + 1 + z) = none → y ≠ z →
        ¬ Orphan { m with nv := m.nv + 1 }.sweepD → ¬ Orphan (glueMem m fn x (.pair a b)) →
        ¬ Orphan ((((glueMem m fn x (.pair a b)).set (m.nv + 1) ⟨true, none⟩).set (m.nv + 1 + y)
            ⟨a.owns, some a⟩).set (m.nv + 1 + z) ⟨b.owns, some b⟩).sweepD →
        EntryRun P ((((glueMem m fn x (.pair a b)).set (m.nv + 1) ⟨true, none⟩).set (m.nv + 1 + y)
            ⟨a.owns, some a⟩).set (m.nv + 1 + z) ⟨b.owns, some b⟩).sweepD
          (s.rename (fun v => m.nv + 1 + v)) fs m1 u →
        Steps P m1 u (.ok m2 .skip) → EndRunF P fs m2 m3 →
        Steps P m (.scopeD x f .skip)
          (.ok m3 (.scope x (glueIn m.nv (.scope (m.nv + 1 + y) (.scope (m.nv + 1 + z) .skip))))) := by
  obtain ⟨fn, y, z, s, hfn, hb, hg, hrun⟩ := struct_end_unpairs h
  refine ⟨fn, y, z, s, hfn, hb, hg, fun m x a b _ _ _ _ _ hx hr hy hz hyz h1 h2 h3 he hu hend => ?_⟩
  exact Steps.trans (hrun m x a b hx hr hy hz hyz h1 h2 h3)
    (Steps.liftK (K := fun c => Stmt.scope x (glueIn m.nv (.scope (m.nv + 1 + y) (.scope (m.nv + 1 + z) c))))
      (fun h => Step.scopeIn (glueIn_step (Step.scopeIn (Step.scopeIn h))))
      (glue_tail_runs he hu hend))

/-! ### A closure's drop method: from the hand-over into the code

A call through a closure package whose code takes its first argument as a
sink (a drop method) hands the environment over (`Step.callcD`). The two
lemmas below show that this step is the only one the redex has, and trace the
run on from it into the code's body. -/

/-- A drop-method call through a package steps only by the hand-over:
`callcE` is refuted by its own head premise, `reap` by `¬ Orphan m`. -/
theorem hand_drop_forced {P : Prog} {m : Mem} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt}
    {fs : List Nat} {te : Ty} {ms : List Nat} {env : Val} {f : Nat} {fn : Fn} {pt : Ty}
    (hc : m.st c = some ⟨true, some (.pkg fs te ms env [])⟩) (hj : fs[j]? = some f)
    (hfn : P[f]? = some fn) (hx : m.st x = none) (hp : fn.params.head? = some (.sink, pt))
    (hno : ¬ Orphan m) :
    ∀ r, Step P m (.callcE x c j zs k) r ↔
      r = .ok (handMem m c x env fn.resOwn) (handStmtD x f zs m.nv k) := by
  intro r
  constructor
  · intro h
    cases h with
    | reap _ hb _ => exact (hno ⟨_, _, _, _, _, hb⟩).elim
    | callcE hc' hj' hf' _ hns =>
      rw [hc] at hc'; cases hc'
      rw [hj] at hj'; cases hj'
      rw [hfn] at hf'; cases hf'
      exact (hns pt hp).elim
    | callcD hc' hj' hf' _ _ =>
      rw [hc] at hc'; cases hc'
      rw [hj] at hj'; cases hj'
      rw [hfn] at hf'; cases hf'
      rfl
    | waitPanic hw => exact hw.elim
  · rintro rfl
    exact Step.callcD hc hj hfn hx hp

/-- The run from a drop-method call through the hand-over, into the scope of
the fresh environment slot and on into the code's body, with the environment
bound as the code's sink parameter (`sink_call_binds`). -/
theorem hand_drop_calls {P : Prog} {m : Mem} {x c : Var} {j : Nat} {k : Stmt}
    {fs : List Nat} {te : Ty} {ms : List Nat} {env : Val} {f : Nat} {fn : Fn} {pt : Ty}
    (hc : m.st c = some ⟨true, some (.pkg fs te ms env [])⟩) (hj : fs[j]? = some f)
    (hfn : P[f]? = some fn) (hx : m.st x = none) (hxn : x ≠ m.nv)
    (hps : fn.params = [(.sink, pt)])
    (hr : (handMem m c x env fn.resOwn).st (m.nv + 1) = none)
    (hno1 : ¬ Orphan (handMem m c x env fn.resOwn).sweepD)
    (hno2 : ¬ Orphan (sinkCallMem (handMem m c x env fn.resOwn).sweepD fn m.nv (m.nv + 1) env).sweepD) :
    Steps P m (.callcE x c j [] k)
      (.ok (sinkCallMem (handMem m c x env fn.resOwn).sweepD fn m.nv (m.nv + 1) env).sweepD
        (.scope x (.seq (.scope m.nv (callStmt fn [m.nv] (m.nv + 2) (m.nv + 1)
          (.assign x (.var (m.nv + 1))))) k))) := by
  have hhead : fn.params.head? = some (.sink, pt) := by rw [hps]; rfl
  have hy : (handMem m c x env fn.resOwn).sweepD.st m.nv = some ⟨true, some env⟩ := by
    simp only [Mem.sweepD_st, handMem, Mem.set, upd, Ne.symm hxn, ↓reduceIte]
  have h2 := (sink_call_binds (P := P) (s := .assign x (.var (m.nv + 1))) hfn hps
    (m := (handMem m c x env fn.resOwn).sweepD) (x := m.nv) (r := m.nv + 1) (v := env) hy
    (by simpa using hr) hno1 _).2 rfl
  exact .step (Step.callcD hc hj hfn hx hhead) (.done hno1)
    (.step (Step.scopeIn (Step.seqL (Step.scopeIn h2))) (.done hno2) .refl)

end A2.Dtor
