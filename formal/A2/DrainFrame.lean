module

public import A2.RunFrame
public import A2.Soundness
public import A2.DtorDrain

@[expose] public section

/-! AGORA-1175, part 3: the drain's frame, from typing.

`DrainRun` (A2/DtorDrain.lean) takes, at each element, the fact that the
element's run leaves the draining slot `x` as the drain step left it: the
`Vec` without its first element. Here that fact is a theorem for a `Vec`
whose element type holds no view (the unarmed drain), read off the typed
configuration the drain runs in:

* the drain step reaps nothing before the element's `letd`: a store the
  marking sweep left with no orphan, swept again, has none
  (`Mem.sweepD_twice`);
* the `letd` moves the first element out of `x` into the fresh slot
  `m.nv`, and the run from there keeps `RunFrame` at `N0 = m.nv`: the
  element owns nothing of an older slot's tree (`HeapOK`'s disjointness
  and the tree's `Nodup`), holds no borrow handle (`WFv`), no view (its
  type holds none) and no package that captures a name (`MInv.noPkg`);
* every step of the run, and the reaps after it, keep `RunFrame`, the
  typed configuration around it giving `MInv` at each store
  (`Steps.runFrame`), so no slot below `N0`, `x` among them, changes
  (`drain_elem_frame`).

An armed drain (Agora #782: elements that hold views of other bindings) is
not covered: the element's destructor reads other owned trees through those
views, and no fact of `MInv` rules out such a tree reaching back to `x`. -/

namespace A2

open Dtor

/-! ### No reap before the element's `letd` -/

/-- AGORA-1175: a store the marking sweep left with no orphan, swept again,
    has none. Its sweep's roots are the slots' values alone (a `dead`
    payload or a top orphan would have been left marked, an orphan), and
    every block it kept is reached from them, so in it no block is a
    candidate. -/
theorem sweepBlkD_roots {R : Val → Prop} {B : Nat → Option Blk}
    (hn : ∀ k n f u p, sweepBlkD R B k ≠ some ⟨Ty.nest n (.dtor f u), .dead, some p⟩) :
    ∀ v, RootsD R B v → R v := by
  rintro v ((hv | ⟨k, n, f, u, hk⟩) | ⟨k, n, f, u, kd, ht, hk⟩)
  · exact hv
  · exfalso
    by_cases hr : Reached (RootsD R B) B k
    · exact hn k n f u v (sweepBlkD_reached hk hr)
    · exact hn k n f u v (by rw [sweepBlkD_pinned hk hr (Or.inr ⟨n, f, u, v, hk⟩)]; rfl)
  · exact absurd (by rw [sweepBlkD_pinned hk ht.not_reached (Or.inl ht)]; rfl) (hn k n f u v)

theorem Mem.sweepD_twice {m : Mem} (hn : ¬ Orphan m.sweepD) : ¬ Orphan m.sweepD.sweepD := by
  rintro ⟨k, n, f, u, p, hk⟩
  have hn' : ∀ k n f u p, sweepBlkD m.vals m.blk k ≠ some ⟨Ty.nest n (.dtor f u), .dead, some p⟩ :=
    fun k n f u p h => hn ⟨k, n, f, u, p, h⟩
  have hR := sweepBlkD_roots hn'
  change sweepBlkD m.vals (sweepBlkD m.vals m.blk) k = _ at hk
  rcases sweepBlkD_some hk with ⟨hk1, _⟩ | ⟨bl0, hk1, _, hp, hbl⟩
  · exact hn' _ _ _ _ _ hk1
  · rcases sweepBlkD_some hk1 with ⟨_, hr0⟩ | ⟨bl1, _, _, _, rfl⟩
    · have hr : Reached m.vals (sweepBlkD m.vals m.blk) k :=
        Reached.sweepBlkD (fun v hv => Or.inl (Or.inl hv)) (hr0.roots hR)
      rcases hp with ⟨⟨_, hnr⟩, _⟩ | ⟨n', f', u', p', hd⟩
      · exact hnr (hr.roots fun v hv => Or.inl hv)
      · exact hn' _ _ _ _ _ hd
    · exact hn' k n f u p (by rw [hk1, hbl]; rfl)

/-- A store a run reaches with no reap pending, swept again, leaves none. -/
def Settled (m : Mem) : Prop := ∃ W : Mem, m = W.sweepD ∧ ¬ Orphan m

theorem Settled.sweepD {m : Mem} (h : Settled m) : ¬ Orphan m.sweepD := by
  obtain ⟨W, rfl, hn⟩ := h; exact Mem.sweepD_twice hn

/-- A run that ends normally from a settled store ends at one. -/
theorem Steps.settled {P : Prog} {m m' : Mem} {s s' : Stmt} (hs : Steps P m s (.ok m' s'))
    (h : Settled m) : Settled m' := by
  rcases Steps.ok_swept hs with rfl | ⟨⟨W, rfl⟩, hn⟩
  · exact h
  · exact ⟨W, rfl, hn⟩

/-! ### The typed configuration along a run -/

/-- A well-typed configuration: what `reach_ok` keeps. -/
def CfgOK (P : Prog) (m : Mem) (s : Stmt) : Prop :=
  ∃ (ξ : Exits) (Γ : Ctx) (F : List Var) (Δ : Ctx),
    StmtT P ξ Γ F s Δ ∧ Inv m Γ F s ∧ Closed Γ s ∧ MemCodes P m ∧ s.codesOK P ∧ HZ m Γ s

theorem CfgOK.step {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {m m' : Mem} {s s' : Stmt}
    (h : CfgOK P m s) (hst : Step P m s (.ok m' s')) : CfgOK P m' s' := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz⟩ := h
  obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  exact ⟨ξ, Γ', F, Δ, ht', hi', hc.step hk, hcd', hsc', hz'⟩

theorem CfgOK.sweepD {P : Prog} {m : Mem} {s : Stmt} (h : CfgOK P m s) : CfgOK P m.sweepD s := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz⟩ := h
  exact ⟨ξ, Γ, F, Δ, ht, hi.sweepD, hc, hcd.sweepD, hsc, hz.sweepD⟩

theorem CfgOK.minv {P : Prog} {m : Mem} {s : Stmt} (h : CfgOK P m s) : ∃ Γ, MInv m Γ := by
  obtain ⟨_, Γ, _, _, _, hi, _⟩ := h; exact ⟨Γ, hi.toMInv⟩

/-- The marking sweep keeps the run's frame: it changes no slot and no name. -/
theorem RunFrame.sweepD {m : Mem} {s : Stmt} {N0 : Nat} (h : RunFrame m s N0) : RunFrame m.sweepD s N0 :=
  ⟨h.kv, h.nv, (h.good.of_st rfl).congr fun _ _ => rfl⟩

section
variable {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {K : Stmt → Stmt}
  (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
include hP hPc hK

/-- **The reaps after a step of the run keep its frame**, in a typed
    context whose steps are its hole's. -/
theorem Settle.runFrame {m m' : Mem} {s s' : Stmt} {N0 : Nat} (h : Settle P m s m' s')
    (hT : CfgOK P m (K s)) (hf : RunFrame m s N0) :
    CfgOK P m' (K s') ∧ RunFrame m' s' N0 ∧ ∀ u, u < N0 → m'.st u = m.st u := by
  induction h with
  | done _ => exact ⟨hT, hf, fun _ _ => rfl⟩
  | reap hst _ _ ih =>
    obtain ⟨Γ, hi⟩ := hT.minv
    obtain ⟨hT2, hf2, he2⟩ := ih (hT.step hP hPc (hK hst)).sweepD (Step.runFrame hi hf hst).sweepD
    exact ⟨hT2, hf2, fun u hu => (he2 u hu).trans (hf.st_eq hst u hu)⟩

/-- **A run that keeps its frame changes no slot below it**: each step
    keeps `RunFrame` (`Step.runFrame`), the typed configuration around the
    run giving `MInv` at its every store, and so do the reaps after it. -/
theorem Steps.runFrame {m m' : Mem} {s s' : Stmt} {N0 : Nat} (h : Steps P m s (.ok m' s'))
    (hT : CfgOK P m (K s)) (hf : RunFrame m s N0) :
    CfgOK P m' (K s') ∧ RunFrame m' s' N0 ∧ ∀ u, u < N0 → m'.st u = m.st u := by
  generalize hr : (Res.ok m' s') = r at h
  induction h with
  | refl => cases hr; exact ⟨hT, hf, fun _ _ => rfl⟩
  | step hst hse _ ih =>
    obtain ⟨Γ, hi⟩ := hT.minv
    obtain ⟨hT2, hf2, he2⟩ := Settle.runFrame hP hPc hK hse (hT.step hP hPc (hK hst)).sweepD
      (Step.runFrame hi hf hst).sweepD
    obtain ⟨hT3, hf3, he3⟩ := ih hT2 hf2 hr
    exact ⟨hT3, hf3, fun u hu => (he3 u hu).trans ((he2 u hu).trans (hf.st_eq hst u hu))⟩
  | panic _ => cases hr

end

/-! ### The element's frame -/

/-- A value that holds no borrow handle, no view, and no package that
    captures a name: what an owned `Vec` whose type holds no view holds. -/
def Plain (v : Val) : Prop :=
  (∀ a, ¬ AddrIn a v) ∧ ∀ fs te ms env cs, Sub (.pkg fs te ms env cs) v → cs = []

theorem Plain.sub {v w : Val} (h : Plain v) (hs : Sub w v) : Plain w :=
  ⟨fun a ha => h.1 a (ha.sub hs), fun fs te ms env cs hp => h.2 fs te ms env cs (hp.trans hs)⟩

/-- An owned slot's value whose binding's type holds no view is plain: an
    owned tree holds no borrow handle (`WFv`), the type no view, and (it
    holds no closure that captures by name, `Ty.noFn_of_noView`) no package
    there captures a name (`MInv.noPkg`). -/
theorem MInv.plain {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {E : Entry} (hE : Γ x = some E)
    (hv : E.ty.holdsView = false) {T : Val} (hx : m.st x = some ⟨true, some T⟩) : Plain T := by
  obtain ⟨sl, hsl, _, hok⟩ := hi.slot x E hE
  rw [hx] at hsl; cases hsl
  have hw : WFv E.ty T := (hok.2.1 hok.1.symm).2.1 _ rfl
  refine ⟨fun a ha => ?_, fun fs te ms env cs hs => hi.noPkg x E _ _ hE hx rfl (Ty.noFn_of_noView hv) fs te ms env cs hs⟩
  rcases ha with h | ⟨o, l, h⟩
  · exact hw.noHref h
  · exact hw.noView hv h

/-- The first element of an owned plain `Vec`, moved out of it, is good
    for the run that starts at the fresh name: it owns nothing of an older
    slot's tree (the tree's addresses are distinct, `HeapOK.nodup`, and no
    other owned tree's, `HeapOK.disj`), holds no borrow handle or view and
    no package that captures a name. -/
theorem elem_good {m : Mem} (hh : HeapOK m) {x : Var} {t : Ty} {c d : Nat} {e : Val} {es : List Val}
    (hx : m.st x = some ⟨true, some (.node t c d (e :: es))⟩) (hp : Plain (.node t c d (e :: es))) {M : Mem}
    (hM : ∀ u, u < m.nv → M.st u = upd m.st x (some ⟨true, some (.node t c d es)⟩) u) :
    Good M m.nv e := by
  have hsub : Sub e (.node t c d (e :: es)) := .child (List.mem_cons_self ..) (.refl e)
  refine ⟨fun i hie ⟨u, T, hu, hT, hiu⟩ => ?_, fun a ha => absurd ha ((hp.sub hsub).1 a),
    fun fs te ms env cs hs z hz => ?_⟩
  · rw [hM u hu] at hT
    by_cases hux : u = x
    · subst hux
      unfold upd at hT; rw [if_pos rfl] at hT; cases hT
      have hnd := hh.nodup u _ hx
      simp only [Val.ids, idsL, List.nodup_cons, List.mem_cons, List.mem_append, not_or,
        List.nodup_append] at hnd
      simp only [Val.ids, List.mem_cons] at hiu
      rcases hiu with rfl | rfl | hiu
      · exact hnd.1.2.1 hie
      · exact hnd.2.1.1 hie
      · exact hnd.2.2.2.2 i hie i hiu rfl
    · rw [upd_ne _ _ hux] at hT
      exact hh.disj x u _ T (Ne.symm hux) hx hT i (hsub.ids i hie) hiu
  · have := (hp.sub hsub).2 fs te ms env cs hs
    subst this; cases hz

/-- The element's `letd`, from a store with no orphan: `x` loses its first
    element, bound at `N`. -/
theorem letd_drain {P : Prog} {m : Mem} (hno : ¬ Orphan m) {x N : Var} {f : Nat} {t : Ty} {c d : Nat}
    {e : Val} {es : List Val} (hx : m.st x = some ⟨true, some (.node t c d (e :: es))⟩) {m' : Mem}
    {s' : Stmt} (hs : Step P m (.letd N f (.remove x (.lit 0)) .skip) (.ok m' s')) :
    m' = (m.set x ⟨true, some (.node t c d es)⟩).set N ⟨e.owns, some e⟩ ∧ s' = .scopeD N f .skip := by
  cases hs with
  | letd _ hev =>
    cases hev with
    | remove _ hy _ _ hn0 =>
      cases hn0
      rw [hx] at hy; cases hy
      exact ⟨rfl, rfl⟩
  | reap _ hk _ => exact absurd ⟨_, _, _, _, _, hk⟩ hno

/-- **AGORA-1175: an element's run leaves the draining slot as the drain
    step left it.** In a typed configuration `K (scopeD x f skip)` with no
    reap pending, whose `x` owns a plain `Vec` (`MInv.plain`: its type
    holds no view), the drain step's element run (`DrainRun`'s premises):
    the reaps before its `letd` are none, and at every store the run
    reaches past the `letd` (its every other store), the configuration is typed, the run keeps its
    frame at the element's name, and `x` holds the `Vec` without its first
    element; so does the store a panic out of the run leaves. -/
theorem drain_elem_frame {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {K : Stmt → Stmt}
    (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
    {m : Mem} {x : Var} {f : Nat} (hT0 : CfgOK P m (K (.scopeD x f .skip))) (hno : Settled m)
    {t : Ty} {c d : Nat} {e : Val} {es : List Val}
    (hx : m.st x = some ⟨true, some (.node t c d (e :: es))⟩) (hp : Plain (.node t c d (e :: es)))
    {m1 : Mem} {s1 : Stmt}
    (hse : Settle P { m with nv := m.nv + 1 }.sweepD (.letd m.nv f (.remove x (.lit 0)) .skip) m1 s1) :
    m1 = { m with nv := m.nv + 1 }.sweepD ∧ s1 = .letd m.nv f (.remove x (.lit 0)) .skip ∧
    ∀ m2 s2, Steps P m1 s1 (.ok m2 s2) → (m2 = m1 ∧ s2 = s1) ∨
      CfgOK P m2 (K (.scopeD x f s2)) ∧ RunFrame m2 s2 m.nv ∧ x < m.nv ∧
      m2.st x = some ⟨true, some (.node t c d es)⟩ := by
  have hno1 : ¬ Orphan { m with nv := m.nv + 1 }.sweepD := hno.sweepD
  cases hse with
  | reap _ hr _ => obtain ⟨k, n, g, u, p, hk, _⟩ := hr; exact absurd ⟨k, n, g, u, p, hk⟩ hno1
  | done _ =>
  refine ⟨rfl, rfl, fun m2 s2 hrun => ?_⟩
  obtain ⟨Γ, hi⟩ := hT0.minv
  have hxn : x < m.nv := hi.nvSt x (by rw [hx]; rfl)
  -- the configuration after the drain step
  have hT1 := (hT0.step hP hPc (hK (Step.scopeDDrain hx))).sweepD
  have hK' : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') →
      Step P m (K (.scopeD x f s)) (.ok m' (K (.scopeD x f s'))) := fun h => hK (Step.scopeDIn h)
  cases hrun with
  | refl => exact Or.inl ⟨rfl, rfl⟩
  | step hst hse' hrest =>
  obtain ⟨rfl, rfl⟩ := letd_drain hno1 (by exact hx) hst
  -- the run of the element, from its `letd`
  obtain ⟨M, hMdef⟩ : ∃ M, M = (({ m with nv := m.nv + 1 }.sweepD.set x
      ⟨true, some (.node t c d es)⟩).set m.nv ⟨e.owns, some e⟩) := ⟨_, rfl⟩
  rw [← hMdef] at hse' hst
  have hMst : ∀ u, u < m.nv → M.st u = upd m.st x (some ⟨true, some (.node t c d es)⟩) u := by
    intro u hu
    simp only [hMdef, Mem.set, upd, if_neg (Nat.ne_of_lt hu)]
    rfl
  have hge : Good M m.nv e := elem_good hi.heap hx hp hMst
  have hf0 : RunFrame M (.scopeD m.nv f .skip) m.nv := by
    refine ⟨fun v hv' => ?_, ?_, fun w hw o val hs => ?_⟩
    · simp only [Stmt.killVars, List.mem_cons] at hv'
      rcases hv' with rfl | hv'
      · exact Nat.le_refl _
      · cases hv'
    · simp [hMdef, Mem.set]
    · by_cases hwn : w = m.nv
      · subst hwn
        simp only [hMdef, Mem.set, upd] at hs
        obtain ⟨-, rfl⟩ := hs; exact hge
      · exfalso
        simp only [hMdef, Mem.set, upd, if_neg hwn] at hs
        by_cases hwx : w = x
        · exact absurd (hwx ▸ hw) (Nat.not_le.mpr hxn)
        · simp only [if_neg hwx] at hs
          have := hi.nvSt w (by
            show (m.st w).isSome = true
            rw [show m.st w = { m with nv := m.nv + 1 }.sweepD.st w from rfl, hs]; rfl)
          exact absurd hw (Nat.not_le.mpr this)
  have hT2 := (hT1.step hP hPc (hK' hst)).sweepD
  obtain ⟨hT3, hf3, he3⟩ := Settle.runFrame hP hPc hK' hse' hT2 hf0.sweepD
  obtain ⟨hT4, hf4, he4⟩ := Steps.runFrame hP hPc hK' hrest hT3 hf3
  have hx2 : m2.st x = some ⟨true, some (.node t c d es)⟩ := by
    rw [he4 x hxn, he3 x hxn, Mem.sweepD_st, hMst x hxn]; simp [upd]
  exact Or.inr ⟨by assumption, hf4, hxn, hx2⟩

/-- The element's `letd` does not panic: the `Vec` has a first element. -/
theorem letd_drain_noPanic {P : Prog} {m : Mem} {x N : Var} {f : Nat} {t : Ty} {c d : Nat}
    {e : Val} {es : List Val} (hx : m.st x = some ⟨true, some (.node t c d (e :: es))⟩) {m3 : Mem}
    (hs : Step P m (.letd N f (.remove x (.lit 0)) .skip) (.panic m3)) : False := by
  cases hs with
  | letdP hev =>
    cases hev with
    | removeOOB hy hn0 hle =>
      cases hn0
      rw [hx] at hy; cases hy
      simp at hle
  | waitPanic hw => exact hw

/-- A plain `Vec` without its first element is plain. -/
theorem Plain.tail {t : Ty} {c d : Nat} {e : Val} {es : List Val} (h : Plain (.node t c d (e :: es))) :
    Plain (.node t c d es) := by
  have hs : ∀ w, Sub w (.node t c d es) → w = .node t c d es ∨ Sub w (.node t c d (e :: es)) :=
    fun w hw => (Sub.node_inv hw).imp id fun ⟨e', he', h'⟩ => .child (List.mem_cons_of_mem _ he') h'
  refine ⟨fun a ha => ?_, fun fs te ms env cs hp => ?_⟩
  · rcases ha with h' | ⟨o, l, h'⟩
    · rcases hs _ h' with h'' | h''
      · cases h''
      · exact h.1 a (.inl h'')
    · rcases hs _ h' with h'' | h''
      · cases h''
      · exact h.1 a (.inr ⟨o, l, h''⟩)
  · rcases hs _ hp with h'' | h''
    · cases h''
    · exact h.2 fs te ms env cs h''

/-- `DrainRun` with no slot premises: the elements' runs as the semantics
    takes them, one per element, each from the drain step that moves it
    out (`Step.scopeDDrain`), and on a panic out of it, the frame's catch
    (`Step.scopeDPDrain`) and the reaps after it. -/
inductive DrainRun' (P : Prog) (x : Var) (f : Nat) : Mem → List Val → Nat → Mem → Prop
  | nil {m : Mem} : DrainRun' P x f m [] 0 m
  | ok {m m1 m2 m3 : Mem} {s1 : Stmt} {e : Val} {es : List Val} {k : Nat} :
      Settle P { m with nv := m.nv + 1 }.sweepD (.letd m.nv f (.remove x (.lit 0)) .skip) m1 s1 →
      Steps P m1 s1 (.ok m2 .skip) →
      DrainRun' P x f m2 es k m3 → DrainRun' P x f m (e :: es) k m3
  | panic {m m1 m2 m3 m4 m5 m6 : Mem} {s1 s2 s4 : Stmt} {e : Val} {es : List Val} {k : Nat} :
      Settle P { m with nv := m.nv + 1 }.sweepD (.letd m.nv f (.remove x (.lit 0)) .skip) m1 s1 →
      Steps P m1 s1 (.ok m2 s2) → Step P m2 s2 (.panic m3) →
      Settle P m3.sweepD .skip m4 s4 → Steps P m4 s4 (.ok m5 .skip) →
      DrainRun' P x f m5 es k m6 → DrainRun' P x f m (e :: es) (k + 1) m6

/-- A store with no slot from `nv` on is the start of a run's frame at
    `nv`, for a statement that kills nothing. -/
theorem RunFrame.skip {m : Mem} {Γ : Ctx} (hi : MInv m Γ) : RunFrame m .skip m.nv := by
  refine ⟨fun v hv => by simp [Stmt.killVars] at hv, Nat.le_refl _, fun w hw o val hs => ?_⟩
  exact absurd hw (Nat.not_le.mpr (hi.nvSt w (by rw [hs]; rfl)))

/-- **AGORA-1175: the drain's frame, from typing.** In a typed
    configuration whose `x` owns a plain `Vec` (`MInv.plain`: its type
    holds no view), with no reap pending, the elements' runs as the
    semantics takes them are `DrainRun`'s: every slot premise `DrainRun`
    takes, `x` holding the `Vec` without the elements already drained,
    before an element's run, after it and after a panic out of it, holds.
    With `drain_runs`, the drain's run is the elements' runs in index
    order, the `Vec` given up one element at a time. -/
theorem DrainRun'.drainRun {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {K : Stmt → Stmt}
    (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
    {x : Var} {f : Nat} {t : Ty} {c d : Nat} {m m' : Mem} {es : List Val} {k : Nat}
    (h : DrainRun' P x f m es k m') :
    ∀ j, CfgOK P m (K (wrapP j (.scopeD x f .skip))) → Settled m →
      m.st x = some ⟨true, some (.node t c d es)⟩ → Plain (.node t c d es) →
      DrainRun P x f t c d m es k m' := by
  induction h with
  | nil => intro _ _ _ hx _; exact .nil hx
  | @ok m m1 m2 m3 s1 e es k hse hrun _ ih =>
    intro j hT hno hx hp
    have hKj : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') →
        Step P m (K (wrapP j s)) (.ok m' (K (wrapP j s'))) := fun h => hK (wrapP_step j h)
    obtain ⟨rfl, rfl, hall⟩ := drain_elem_frame hP hPc hKj hT hno hx hp hse
    rcases hall m2 .skip hrun with ⟨_, he⟩ | ⟨hT2, _, _, hx2⟩
    · cases he
    · have hno1 : Settled { m with nv := m.nv + 1 }.sweepD := ⟨_, rfl, hno.sweepD⟩
      exact .ok hx hse hrun (ih j hT2 (hrun.settled hno1) hx2 hp.tail)
  | @panic m m1 m2 m3 m4 m5 m6 s1 s2 s4 e es k hse hrun hpn hse3 hrun3 _ ih =>
    intro j hT hno hx hp
    have hKj : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') →
        Step P m (K (wrapP j s)) (.ok m' (K (wrapP j s'))) := fun h => hK (wrapP_step j h)
    obtain ⟨rfl, rfl, hall⟩ := drain_elem_frame hP hPc hKj hT hno hx hp hse
    rcases hall m2 s2 hrun with ⟨rfl, rfl⟩ | ⟨hT2, hf2, hxn, hx2⟩
    · exact (letd_drain_noPanic (m := { m with nv := m.nv + 1 }.sweepD) hx hpn).elim
    have hx3 : m3.st x = some ⟨true, some (.node t c d es)⟩ := by
      rw [← hx2]; exact hf2.st_eq hpn x hxn
    -- the frame catches the panic, one more pending
    have hcatch : Step P m2 (K (wrapP j (.scopeD x f s2)))
        (.ok m3 (K (wrapP (j + 1) (.scopeD x f .skip)))) :=
      hK (wrapP_step j (Step.scopeDPDrain hpn hx3))
    have hT3 := hT2.step hP hPc hcatch
    obtain ⟨Γ3, hi3⟩ := hT3.minv
    have hxn3 : x < m3.nv := hi3.nvSt x (by rw [hx3]; rfl)
    -- the reaps the panic left, and their runs, keep `x` too
    have hKj1 : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') →
        Step P m (K (wrapP (j + 1) (.scopeD x f s))) (.ok m' (K (wrapP (j + 1) (.scopeD x f s')))) :=
      fun h => hK (frame_step (j + 1) h)
    obtain ⟨hT4, hf4, he4⟩ := Settle.runFrame hP hPc hKj1 hse3 hT3.sweepD (RunFrame.skip hi3).sweepD
    obtain ⟨hT5, _, he5⟩ := Steps.runFrame hP hPc hKj1 hrun3 hT4 hf4
    have hx5 : m5.st x = some ⟨true, some (.node t c d es)⟩ := by
      rw [he5 x hxn3, he4 x hxn3, Mem.sweepD_st, hx3]
    have hno4 : Settled m4 := by
      rcases hse3.swept with rfl | ⟨W, rfl⟩
      · exact ⟨_, rfl, hse3.noOrphan⟩
      · exact ⟨_, rfl, hse3.noOrphan⟩
    have hrest := ih (j + 1) hT5 (hrun3.settled hno4) hx5 hp.tail
    exact .panic hx hse hrun hpn hx3 hse3 hrun3 hrest

/-- **AGORA-1175, the drain as a run, from typing**: the elements' runs as
    the semantics takes them make up the run of `x`'s frame, from the
    `Vec` with every element to the empty one, each panic out of an
    element's run pending once (`drain_runs`). -/
theorem drain_runs_typed {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {K : Stmt → Stmt}
    (hK : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (K s) (.ok m' (K s')))
    {x : Var} {f : Nat} {t : Ty} {c d : Nat} {m m' : Mem} {es : List Val} {k j : Nat}
    (h : DrainRun' P x f m es k m') (hT : CfgOK P m (K (wrapP j (.scopeD x f .skip)))) (hno : Settled m)
    (hx : m.st x = some ⟨true, some (.node t c d es)⟩) (hp : Plain (.node t c d es)) :
    Steps P m (wrapP j (.scopeD x f .skip)) (.ok m' (wrapP (j + k) (.scopeD x f .skip))) :=
  drain_runs (h.drainRun hP hPc hK j hT hno hx hp) j

end A2
