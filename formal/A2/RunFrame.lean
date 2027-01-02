module

public import A2.SlotFrame
public import A2.Rhs

@[expose] public section

/-! AGORA-1175, part 2: a run that reaches no slot but its own.

A destructor's run on an element moved out of a draining `Vec` starts at the
name the element is bound to: a fresh one in the drain, the loop's binding
in `vec_truncate`. `O` is the run's own names: that one and every name from
`nv` on. `RunFrame` says the run reaches nothing of the other slots: every
name its statement may kill is its own, no borrow handle or view any of its
slots holds points into the tree of an owned slot not its own (`Outer`), and
every package any of them holds captures only names of its own. With part 1
(`Step.st_frame`), no step of such a run writes a slot not its own
(`RunFrame.st_eq`). -/

namespace A2

/-- Address `i` lies in the tree of an owned slot not the run's own. -/
def Outer (m : Mem) (O : Var → Prop) (i : Nat) : Prop :=
  ∃ u T, ¬ O u ∧ m.st u = some ⟨true, some T⟩ ∧ i ∈ T.ids

/-- `v` holds a borrow handle to, or a view into the buffer of, address `c`. -/
def AddrIn (c : Nat) (v : Val) : Prop := Sub (.href c) v ∨ ∃ o l, Sub (.view c o l) v

/-- A value of the run: it owns no older address, reaches no older tree and
    captures no older name. -/
structure Good (m : Mem) (O : Var → Prop) (v : Val) : Prop where
  ids  : ∀ i ∈ v.ids, ¬ Outer m O i
  addr : ∀ c, AddrIn c v → ¬ Outer m O c
  caps : ∀ fs te ms e cs, Sub (.pkg fs te ms e cs) v → ∀ z ∈ cs.map (·.1), O z

theorem AddrIn.sub {c : Nat} {v w : Val} (h : AddrIn c w) (hs : Sub w v) : AddrIn c v := by
  rcases h with h | ⟨o, l, h⟩
  · exact Or.inl (h.trans hs)
  · exact Or.inr ⟨o, l, h.trans hs⟩

theorem Good.sub {m : Mem} {O : Var → Prop} {v w : Val} (h : Good m O v) (hs : Sub w v) : Good m O w :=
  ⟨fun i hi => h.ids i (hs.ids i hi), fun c hc => h.addr c (hc.sub hs),
   fun fs te ms e cs hp => h.caps fs te ms e cs (hp.trans hs)⟩

theorem Good.congr {m m' : Mem} {O : Var → Prop} (he : ∀ u, ¬ O u → m'.st u = m.st u) {v : Val}
    (h : Good m O v) : Good m' O v := by
  have ho : ∀ i, Outer m' O i → Outer m O i := fun i ⟨u, T, hu, hT, hi⟩ =>
    ⟨u, T, hu, by rw [← he u hu]; exact hT, hi⟩
  exact ⟨fun i hi ho' => h.ids i hi (ho i ho'), fun c hc ho' => h.addr c hc (ho c ho'), h.caps⟩

/-- A value with no address and no handle, view or package in it is good. -/
theorem Good.of_none {m : Mem} {O : Var → Prop} {v : Val} (hi : v.ids = [])
    (h : ∀ w, Sub w v → w = v) (hh : ∀ c, v ≠ .href c) (hv : ∀ c o l, v ≠ .view c o l)
    (hp : ∀ fs te ms e cs, v ≠ .pkg fs te ms e cs) : Good m O v :=
  ⟨fun i h' => (by rw [hi] at h'; cases h'),
   fun c hc => (by
    rcases hc with hc | ⟨o, l, hc⟩
    · exact absurd (h _ hc).symm (hh c)
    · exact absurd (h _ hc).symm (hv c o l)),
   fun fs te ms e cs h' => absurd (h _ h').symm (hp fs te ms e cs)⟩

theorem Good.int {m : Mem} {O : Var → Prop} {n : Nat} : Good m O (.int n) :=
  Good.of_none rfl (fun w hw => by rcases hw.cases' with h | ⟨e, hc, _⟩ <;> first | exact h | cases hc)
    (by simp) (by simp) (by simp)
theorem Good.lk {m : Mem} {O : Var → Prop} {k : Nat} : Good m O (.lk k) :=
  Good.of_none rfl (fun w hw => by rcases hw.cases' with h | ⟨e, hc, _⟩ <;> first | exact h | cases hc)
    (by simp) (by simp) (by simp)
theorem Good.cell {m : Mem} {O : Var → Prop} {k : Nat} : Good m O (.cell k) :=
  Good.of_none rfl (fun w hw => by rcases hw.cases' with h | ⟨e, hc, _⟩ <;> first | exact h | cases hc)
    (by simp) (by simp) (by simp)
theorem Good.arc {m : Mem} {O : Var → Prop} {k : Nat} {p : Val} : Good m O (.arc k p) :=
  Good.of_none rfl (fun w hw => by rcases hw.cases' with h | ⟨e, hc, _⟩ <;> first | exact h | cases hc)
    (by simp) (by simp) (by simp)

theorem Good.pair {m : Mem} {O : Var → Prop} {a b : Val} (ha : Good m O a) (hb : Good m O b) :
    Good m O (.pair a b) := by
  have key : ∀ w, Sub w (.pair a b) → w = .pair a b ∨ Sub w a ∨ Sub w b := fun w hw => by
    rcases hw.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · cases hc with
      | fst => exact Or.inr (Or.inl hs)
      | snd => exact Or.inr (Or.inr hs)
  refine ⟨fun i hi => ?_, fun c hc => ?_, fun fs te ms e cs hp => ?_⟩
  · simp only [Val.ids, List.mem_append] at hi
    rcases hi with hi | hi
    · exact ha.ids i hi
    · exact hb.ids i hi
  · rcases hc with hc | ⟨o, l, hc⟩
    · rcases key _ hc with h | h | h
      · cases h
      · exact ha.addr c (Or.inl h)
      · exact hb.addr c (Or.inl h)
    · rcases key _ hc with h | h | h
      · cases h
      · exact ha.addr c (Or.inr ⟨o, l, h⟩)
      · exact hb.addr c (Or.inr ⟨o, l, h⟩)
  · rcases key _ hp with h | h | h
    · cases h
    · exact ha.caps _ _ _ _ _ h
    · exact hb.caps _ _ _ _ _ h

theorem Good.one {m : Mem} {O : Var → Prop} {a b : Val} (ha : Good m O a) (hi : b.ids = a.ids)
    (key : ∀ w, Sub w b → w = b ∨ Sub w a) (hb : ∀ c, b ≠ .href c) (hv : ∀ c o l, b ≠ .view c o l)
    (hp : ∀ fs te ms e cs, b = .pkg fs te ms e cs → ∀ z ∈ cs.map (·.1), O z) : Good m O b := by
  refine ⟨fun i h => ha.ids i (hi ▸ h), fun c hc => ?_, fun fs te ms e cs h => ?_⟩
  · rcases hc with hc | ⟨o, l, hc⟩
    · rcases key _ hc with h | h
      · exact absurd h.symm (hb c)
      · exact ha.addr c (Or.inl h)
    · rcases key _ hc with h | h
      · exact absurd h.symm (hv c o l)
      · exact ha.addr c (Or.inr ⟨o, l, h⟩)
  · rcases key _ h with h | h
    · exact hp _ _ _ _ _ h.symm
    · exact ha.caps _ _ _ _ _ h

theorem Good.inl {m : Mem} {O : Var → Prop} {a : Val} (ha : Good m O a) : Good m O (.inl a) :=
  ha.one rfl (fun w hw => by
    rcases hw.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · cases hc; exact Or.inr hs) (by simp) (by simp) (by simp)

theorem Good.inr {m : Mem} {O : Var → Prop} {a : Val} (ha : Good m O a) : Good m O (.inr a) :=
  ha.one rfl (fun w hw => by
    rcases hw.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · cases hc; exact Or.inr hs) (by simp) (by simp) (by simp)

theorem Good.pkg {m : Mem} {O : Var → Prop} {fs : List Nat} {te : Ty} {ms : List Nat} {a : Val}
    {cs : List (Var × PMode × Ty)} (ha : Good m O a) (hc : ∀ z ∈ cs.map (·.1), O z) :
    Good m O (.pkg fs te ms a cs) :=
  ha.one rfl (fun w hw => by
    rcases hw.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · cases hc; exact Or.inr hs) (by simp) (by simp) (by
      intro fs' te' ms' e' cs' h; cases h; exact hc)

/-- A node whose elements are some of a good node's is good. -/
theorem Good.node_sub {m : Mem} {O : Var → Prop} {t : Ty} {c d : Nat} {es es' : List Val}
    (h : Good m O (.node t c d es)) (hs : ∀ e ∈ es', e ∈ es) : Good m O (.node t c d es') := by
  have key : ∀ w, Sub w (.node t c d es') → w = .node t c d es' ∨ Sub w (.node t c d es) := fun w hw => by
    rcases hw.cases' with h | ⟨e, hc, hs'⟩
    · exact Or.inl h
    · cases hc with
      | elem he => exact Or.inr (Sub.child (hs _ he) hs')
  refine ⟨fun i hi => ?_, fun c' hc => ?_, fun fs te ms e cs hp => ?_⟩
  · simp only [Val.ids, List.mem_cons] at hi
    rcases hi with rfl | rfl | hi
    · exact h.ids _ (by simp [Val.ids])
    · exact h.ids _ (by simp [Val.ids])
    · obtain ⟨e, he, hie⟩ := mem_idsL_iff.mp hi
      exact h.ids i ((Sub.child (hs e he) (Sub.refl e)).ids i hie)
  · rcases hc with hc | ⟨o, l, hc⟩
    · rcases key _ hc with h' | h'
      · cases h'
      · exact h.addr c' (Or.inl h')
    · rcases key _ hc with h' | h'
      · cases h'
      · exact h.addr c' (Or.inr ⟨o, l, h'⟩)
  · rcases key _ hp with h' | h'
    · cases h'
    · exact h.caps _ _ _ _ _ h'

theorem ids_lendOf : ∀ (v : Val), ∀ i ∈ (lendOf v).ids, i ∈ v.ids
  | .node .., _, h => by simp [A2.lendOf] at h
  | .pair a b, i, h => by
    simp only [A2.lendOf, Val.ids, List.mem_append] at h ⊢
    exact h.imp (ids_lendOf a i) (ids_lendOf b i)
  | .inl a, i, h => by simp only [A2.lendOf, Val.ids] at h ⊢; exact ids_lendOf a i h
  | .inr a, i, h => by simp only [A2.lendOf, Val.ids] at h ⊢; exact ids_lendOf a i h
  | .pkg _ _ _ a _, i, h => by simp only [A2.lendOf, Val.ids] at h ⊢; exact ids_lendOf a i h
  | .int _, _, h => h
  | .href _, _, h => h
  | .view .., _, h => h
  | .arc .., _, h => h
  | .lk _, _, h => h
  | .cell _, _, h => h

/-- A good value lent is good. -/
theorem Good.lendOf {m : Mem} {O : Var → Prop} {v : Val} (h : Good m O v) : Good m O (lendOf v) := by
  refine ⟨fun i hi => h.ids i (ids_lendOf v i hi), fun c hc => ?_, fun fs te ms e cs hp => ?_⟩
  · rcases hc with hc | ⟨o, l, hc⟩
    · obtain ⟨w0, hw0, he⟩ := sub_lendOf v hc
      cases w0 <;> simp [A2.lendOf] at he
      · subst he; exact h.ids _ (hw0.ids _ (by simp [Val.ids]))
      · subst he; exact h.addr _ (Or.inl hw0)
    · obtain ⟨w0, hw0, he⟩ := sub_lendOf v hc
      rw [lendOf_view he] at hw0
      exact h.addr c (Or.inr ⟨o, l, hw0⟩)
  · obtain ⟨w0, hw0, he⟩ := sub_lendOf v hp
    cases w0 <;> simp [A2.lendOf] at he
    obtain ⟨rfl, rfl, rfl, -, rfl⟩ := he
    exact h.caps _ _ _ _ _ hw0

/-! ### What a run reaches in memory -/

/-- The tree of an owned slot of the run holds no older address. -/
theorem HeapOK.run_ids {m : Mem} (hh : HeapOK m) {O : Var → Prop} {v : Var} (hv : O v) {T : Val}
    (hT : m.st v = some ⟨true, some T⟩) : ∀ i ∈ T.ids, ¬ Outer m O i := by
  rintro i hi ⟨u, U, hu, hU, hiu⟩
  exact hh.disj v u T U (fun e => hu (e ▸ hv)) hT hU i hi hiu

/-- No payload's address is older. -/
theorem HeapOK.pay_notOuter {m : Mem} (hh : HeapOK m) {O : Var → Prop} {i : Nat} (hp : PayAddr m i) : ¬ Outer m O i :=
  fun ⟨_, _, _, hU, hiu⟩ => hh.notPay hU hiu hp

/-- A payload's addresses are payload addresses: its block's own, or, for a
    read guard's view block, those of the lock block it reads (`ViewsAt`). -/
theorem HeapOK.pay_ids {m : Mem} (hh : HeapOK m) {k : Nat} {bl : Blk} (hk : m.blk k = some bl)
    {p : Val} (hp : bl.pay = some p) : ∀ i ∈ p.ids, PayAddr m i := by
  intro i hi
  by_cases hv : bl.kind = .view
  · obtain ⟨k2, t, p2, rfl, hk2⟩ := hh.views k bl hk hv
    cases hp
    exact ⟨k2, _, hk2, by simpa [Blk.tree, Val.ids] using hi⟩
  · exact ⟨k, bl, hk, by
      unfold Blk.tree; split
      · exact absurd ‹_› hv
      · simpa [hp] using hi⟩

/-- **A block's payload is good**: it holds no borrow handle, a view in it
    is of a payload or of static text (`PaySelf`), and a package in it
    captures nothing. -/
theorem MInv.payGood {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (O : Var → Prop) {k : Nat} {bl : Blk}
    (hk : m.blk k = some bl) {p : Val} (hp : bl.pay = some p) : Good m O p := by
  obtain ⟨-, hvok, hpay, -⟩ := hi.blocks k bl hk
  have hw := (hpay p hp).1
  refine ⟨fun i hi' => hi.heap.pay_notOuter (hi.heap.pay_ids hk hp i hi'), fun c hc => ?_,
    fun fs te ms e cs hs z hz => ?_⟩
  · rcases hc with hc | ⟨o, l, hc⟩
    · exact absurd hc hw.noHref
    · rcases hvok with hv | ⟨harc, -, -, hps⟩
      · exact absurd hc (hw.noView hv)
      · obtain ⟨s, hvi⟩ := hw.viewIn hc
        obtain ⟨d, o', l', he, hpv⟩ := hps p hp s _ hvi
        cases he
        apply hi.heap.pay_notOuter
        rcases hpv with ⟨c', es, hsub, -⟩ | ⟨-, k', bl', c', es, hk', hst, hsub, -⟩
        · exact ⟨k, bl, hk, by
            simp only [Blk.tree, harc, hp, Option.getD_some]
            exact hsub.ids _ (by simp [Val.ids])⟩
        · refine ⟨k', bl', hk', ?_⟩
          have := hsub.ids c (by simp [Val.ids])
          simpa [Blk.rd, hst] using this
  · rcases hvok.noFnView with hv | hf
    · rw [hw.noView_pkg hv hs] at hz; cases hz
    · rw [hw.noFn_pkg hf hs] at hz; cases hz

/-- ... and so is what its holders read. -/
theorem MInv.rdGood {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (O : Var → Prop) {k : Nat} {bl : Blk}
    (hk : m.blk k = some bl) : Good m O bl.rd := by
  have hg : Good m O (bl.pay.getD (.int 0)) := by
    cases hp : bl.pay with
    | none => exact Good.int
    | some p => exact hi.payGood O hk hp
  unfold Blk.rd Blk.tree
  split <;> (try split) <;> first | exact hg | exact Good.int

/-! ### Leaves and fresh values -/

theorem Sub.leaf_eq {w v : Val} (h : Sub w v) (hl : ∀ e, ¬ Child e v) : w = v := by
  rcases h.cases' with h | ⟨e, hc, _⟩
  · exact h
  · exact absurd hc (hl e)

theorem Good.href {M : Mem} {O : Var → Prop} {c : Nat} (hc : ¬ Outer M O c) : Good M O (.href c) := by
  have hl : ∀ w, Sub w (.href c) → w = .href c := fun w hw => hw.leaf_eq (fun e h => by cases h)
  refine ⟨fun i hi => by simp [Val.ids] at hi, fun c' hc' => ?_, fun fs te ms e cs hp => by cases hl _ hp⟩
  rcases hc' with hc' | ⟨o, l, hc'⟩
  · cases hl _ hc'; exact hc
  · cases hl _ hc'

theorem Good.view {M : Mem} {O : Var → Prop} {d o l : Nat} (hd : ¬ Outer M O d) : Good M O (.view d o l) := by
  have hl : ∀ w, Sub w (.view d o l) → w = .view d o l := fun w hw => hw.leaf_eq (fun e h => by cases h)
  refine ⟨fun i hi => by simp [Val.ids] at hi, fun c' hc' => ?_, fun fs te ms e cs hp => by cases hl _ hp⟩
  rcases hc' with hc' | ⟨o', l', hc'⟩
  · cases hl _ hc'
  · cases hl _ hc'; exact hd

/-- An address at or past `nid` is no older tree's. -/
theorem HeapOK.fresh_notOuter {M : Mem} (hh : HeapOK M) {O : Var → Prop} {i : Nat} (hi : M.nid ≤ i) : ¬ Outer M O i :=
  fun ⟨u, T, _, hT, hiT⟩ => absurd (hh.alloc u T hT i hiT).2 (Nat.not_lt.mpr hi)

/-- A fresh `Vec` (`NewEls`) at fresh addresses is good. -/
theorem Good.newNode {M : Mem} (hh : HeapOK M) {O : Var → Prop} {t : Ty} {c d : Nat} {es : List Val}
    (hc : M.nid ≤ c) (hd : M.nid ≤ d) (hes : NewEls t es) : Good M O (.node t c d es) := by
  have hint : ∀ w, Sub w (.node t c d es) → w = .node t c d es ∨ ∃ k, w = .int k := fun w hw => by
    rcases hw.cases' with h | ⟨e, hc', hs⟩
    · exact Or.inl h
    · cases hc' with
      | elem he =>
        obtain ⟨-, k, rfl⟩ := hes.elem he
        exact Or.inr ⟨k, hs.leaf_eq (fun e h => by cases h)⟩
  refine ⟨fun i hi => ?_, fun c' hc' => ?_, fun fs te ms e cs hp => ?_⟩
  · simp only [Val.ids, List.mem_cons, hes.ids, List.not_mem_nil, or_false] at hi
    rcases hi with rfl | rfl
    · exact hh.fresh_notOuter hc
    · exact hh.fresh_notOuter hd
  · rcases hc' with hc' | ⟨o, l, hc'⟩
    · rcases hint _ hc' with h | ⟨_, h⟩ <;> cases h
    · rcases hint _ hc' with h | ⟨_, h⟩ <;> cases h
  · rcases hint _ hp with h | ⟨_, h⟩ <;> cases h

/-! ### The run's slots -/

/-- Every slot of the run (its names, `O`) of `m` holds a value good in `M`. -/
def RunGood (M m : Mem) (O : Var → Prop) : Prop :=
  ∀ w, O w → ∀ o val, m.st w = some ⟨o, some val⟩ → Good M O val

theorem RunGood.of_st {M m m' : Mem} {O : Var → Prop} (h : RunGood M m O) (he : m'.st = m.st) :
    RunGood M m' O := fun w hw o val hs => h w hw o val (he ▸ hs)

theorem RunGood.set {M m : Mem} {O : Var → Prop} (h : RunGood M m O) {y : Var} {o : Bool} {ov : Option Val}
    (hv : ∀ val, ov = some val → Good M O val) : RunGood M (m.set y ⟨o, ov⟩) O := by
  intro w hw o' val hs
  simp only [Mem.set, upd] at hs
  split at hs
  · cases hs; exact hv val rfl
  · exact h w hw o' val hs

theorem RunGood.remove {M m : Mem} {O : Var → Prop} (h : RunGood M m O) (y : Var) :
    RunGood M (m.remove y) O := by
  intro w hw o' val hs
  simp only [Mem.remove, upd] at hs
  split at hs
  · cases hs
  · exact h w hw o' val hs

theorem RunGood.congr {M M' m : Mem} {O : Var → Prop} (h : RunGood M m O)
    (he : ∀ u, ¬ O u → M'.st u = M.st u) : RunGood M' m O :=
  fun w hw o val hs => (h w hw o val hs).congr he

/-- **The run's frame**: what it may kill is its own, every fresh name is its
    own, and its slots are good. -/
structure RunFrame (m : Mem) (s : Stmt) (O : Var → Prop) : Prop where
  kv   : ∀ v ∈ s.killVars, O v
  fresh : ∀ v, m.nv ≤ v → O v
  good : RunGood m m O

/-- **No step of such a run writes a slot not its own.** -/
theorem RunFrame.st_eq {P : Prog} {m : Mem} {s : Stmt} {O : Var → Prop} (h : RunFrame m s O) {r : Res}
    (hs : Step P m s r) : ∀ u, ¬ O u → r.mem.st u = m.st u := by
  intro u hu
  refine hs.st_frame u (fun hv => hu (h.kv u hv))
    (Nat.lt_of_not_le fun h' => hu (h.fresh u h')) ?_ ?_
  · rintro ⟨x, hx, c, T, t, d, es, hxs, huT, hsub⟩
    exact (h.good x (h.kv x hx) false _ hxs).addr c (Or.inl (.refl _))
      ⟨u, T, hu, huT, hsub.ids c (by simp [Val.ids])⟩
  · rintro ⟨c, hc, o, fs, te, ms, env, cs, hcs, hz⟩
    exact hu ((h.good c (h.kv c hc) o _ hcs).caps fs te ms env cs (.refl _) u hz)

/-- A node found at a good address is good. -/
theorem RunGood.nodeAt {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {O : Var → Prop} (h : RunGood m m O) {c : Nat}
    {n : Val} (hc : ¬ Outer m O c) (hn : NodeAt m c n) : Good m O n := by
  rcases hn with ⟨x, T, hx, hs, ty, d, es, rfl⟩ | ⟨k, bl, hk, hs, -⟩
  · by_cases hxN : O x
    · exact (h x hxN true T hx).sub hs
    · exact absurd ⟨x, T, hxN, hx, hs.ids c (by simp [Val.ids])⟩ hc
  · exact (hi.rdGood O hk).sub hs

theorem RunGood.dataAt {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {O : Var → Prop} (h : RunGood m m O) {d : Nat}
    {n : Val} (hd : ¬ Outer m O d) (hn : DataAt m d n) : Good m O n := by
  rcases hn with ⟨x, T, hx, hs, ty, c, es, rfl⟩ | ⟨k, bl, hk, hs, -⟩
  · by_cases hxN : O x
    · exact (h x hxN true T hx).sub hs
    · exact absurd ⟨x, T, hxN, hx, hs.ids d (by simp [Val.ids])⟩ hd
  · exact (hi.rdGood O hk).sub hs

/-- A value taken from a slot of the run is good, and the slots stay so. -/
theorem TakeVal.run {M m m1 : Mem} {O : Var → Prop} (h : RunGood M m O) {y : Var} (hy : O y) {v : Val}
    (ht : TakeVal m y v m1) : Good M O v ∧ RunGood M m1 O := by
  cases ht with
  | own hs => exact ⟨h y hy true v hs, h.set (fun _ h' => by cases h')⟩
  | bor hs _ => exact ⟨h y hy false v hs, h⟩

/-- **A right-hand side of the run yields a good value** and leaves the
    run's slots good: everything it reads is the run's (`r.vars ≥ O`), a
    block's payload, or fresh. -/
theorem EvalR.run {m m1 : Mem} {Γ : Ctx} (hi : MInv m Γ) {O : Var → Prop} (h : RunGood m m O) {r : Rhs}
    (hr : ∀ y ∈ r.vars, O y) {v : Val} {o : Bool} (hev : EvalR m r (.ok v o m1)) :
    Good m O v ∧ RunGood m m1 O := by
  have hh := hi.heap
  have hy1 : ∀ {y : Var}, y ∈ r.vars → O y := fun hy => hr _ hy
  cases hev with
  | expr _ => exact ⟨Good.int, h⟩
  | new hes => exact ⟨Good.newNode hh (Nat.le_refl _) (Nat.le_succ _) hes, h.of_st rfl⟩
  | moveOwn hs =>
    exact ⟨h _ (hy1 (by simp [Rhs.vars])) _ _ hs, h.set (fun _ h' => by cases h')⟩
  | fold hs =>
    exact ⟨h _ (hy1 (by simp [Rhs.vars])) _ _ hs, h.set (fun _ h' => by cases h')⟩
  | copy hs => exact ⟨h _ (hy1 (by simp [Rhs.vars])) _ _ hs, h⟩
  | borrowOwn hs => exact ⟨(h _ (hy1 (by simp [Rhs.vars])) _ _ hs).lendOf, h⟩
  | borrowBor hs => exact ⟨h _ (hy1 (by simp [Rhs.vars])) _ _ hs, h⟩
  | @«at» y i t c d n es hn hvec _ =>
    have hyN : O y := hy1 (by simp [Rhs.vars])
    refine ⟨?_, h⟩
    have hel : es[n] ∈ es := List.getElem_mem hn
    rcases hvec.2.2 with hs | ⟨hs, hna⟩
    · exact ((h y hyN true _ hs).sub (Sub.child hel (.refl _))).lendOf
    · have hc := (h y hyN false _ hs).addr c (Or.inl (.refl _))
      exact ((h.nodeAt hi hc hna).sub (Sub.child hel (.refl _))).lendOf
  | @view y t c d es hvec =>
    have hyN : O y := hy1 (by simp [Rhs.vars])
    refine ⟨Good.view ?_, h⟩
    rcases hvec.2.2 with hs | ⟨hs, hna⟩
    · exact hh.run_ids hyN hs d (by simp [Val.ids])
    · have hc := (h y hyN false _ hs).addr c (Or.inl (.refl _))
      exact (h.nodeAt hi hc hna).ids d (by simp [Val.ids])
  | @sat y i t d o' l n c es hn hs _ _ _ hda =>
    have hyN : O y := hy1 (by simp [Rhs.vars])
    have hd := (h y hyN false _ hs).addr d (Or.inr ⟨o', l, .refl _⟩)
    exact ⟨((h.dataAt hi hd hda).sub (Sub.child (List.getElem_mem hn) (.refl _))).lendOf, h⟩
  | @pop y t c d es e hs _ _ =>
    have hg := h y (hy1 (by simp [Rhs.vars])) true _ hs
    refine ⟨hg.sub (Sub.child (by simp) (.refl _)), h.set (fun val h' => ?_)⟩
    cases h'; exact hg.node_sub (fun e he => by simp [he])
  | @remove y i t c d n es hn hs _ _ _ =>
    have hg := h y (hy1 (by simp [Rhs.vars])) true _ hs
    refine ⟨hg.sub (Sub.child (List.getElem_mem hn) (.refl _)), h.set (fun val h' => ?_)⟩
    cases h'; exact hg.node_sub (fun e he => List.mem_of_mem_eraseIdx he)
  | pair h1 h2 =>
    obtain ⟨g1, r1⟩ := h1.run h (hy1 (by simp [Rhs.vars]))
    obtain ⟨g2, r2⟩ := h2.run r1 (hy1 (by simp [Rhs.vars]))
    exact ⟨g1.pair g2, r2⟩
  | fst hs =>
    exact ⟨((h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.fst (.refl _))).lendOf, h⟩
  | snd hs =>
    exact ⟨((h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.snd (.refl _))).lendOf, h⟩
  | field hs _ hx =>
    exact ⟨((h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (fieldAt_sub hx)).lendOf, h⟩
  | inl ht =>
    obtain ⟨g, r1⟩ := ht.run h (hy1 (by simp [Rhs.vars]))
    exact ⟨g.inl, r1⟩
  | inr ht =>
    obtain ⟨g, r1⟩ := ht.run h (hy1 (by simp [Rhs.vars]))
    exact ⟨g.inr, r1⟩
  | getl hs =>
    exact ⟨((h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.inl (.refl _))).lendOf, h⟩
  | getr hs =>
    exact ⟨((h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.inr (.refl _))).lendOf, h⟩
  | takel hs =>
    exact ⟨(h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.inl (.refl _)), h.set (fun _ h' => by cases h')⟩
  | taker hs =>
    exact ⟨(h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.inr (.refl _)), h.set (fun _ h' => by cases h')⟩
  | pack ht =>
    obtain ⟨g, r1⟩ := ht.run h (hy1 (by simp [Rhs.vars]))
    exact ⟨g.pkg (fun z hz => hy1 (by simp only [Rhs.vars, List.mem_cons]; exact Or.inr hz)), r1⟩
  | arcNew ht _ =>
    exact ⟨Good.arc, (ht.run h (hy1 (by simp [Rhs.vars]))).2.of_st rfl⟩
  | @lent k y z v w hv hw =>
    have gv := h _ (hy1 (by simp [Rhs.vars])) _ _ hv
    have gw := h _ (hy1 (by simp [Rhs.vars])) _ _ hw
    refine ⟨?_, h⟩
    cases k with
    | pair => exact gv.pair gw
    | roll _ => exact gv
    | inl _ => exact gv.inl
    | inr _ => exact gv.inr
  | slit _ =>
    exact ⟨Good.view (hh.fresh_notOuter (Nat.le_succ _)), h.of_st rfl⟩
  | arcClone _ => exact ⟨Good.arc, h⟩
  | dup hs => exact ⟨h _ (hy1 (by simp [Rhs.vars])) _ _ hs, h⟩
  | arcGet _ hk => exact ⟨(hi.rdGood O hk).lendOf, h⟩
  | lockNew ht _ _ =>
    exact ⟨Good.lk, (ht.run h (hy1 (by simp [Rhs.vars]))).2.of_st rfl⟩
  | lockClone _ => exact ⟨Good.lk, h⟩
  | cellNew ht _ _ =>
    exact ⟨Good.cell, (ht.run h (hy1 (by simp [Rhs.vars]))).2.of_st rfl⟩
  | cellClone _ _ => exact ⟨Good.cell, h⟩
  | atomic _ _ _ _ _ => exact ⟨Good.int, h.of_st rfl⟩
  | chanSend _ ht _ _ _ _ _ =>
    exact ⟨Good.int, (ht.run h (hy1 (by simp [Rhs.vars]))).2.of_st rfl⟩
  | chanSendClosed _ ht _ _ _ _ =>
    exact ⟨Good.int, (ht.run h (hy1 (by simp [Rhs.vars]))).2.of_st rfl⟩
  | chanRecv _ hk _ _ _ _ =>
    exact ⟨((hi.payGood O hk rfl).sub (Sub.fst (Sub.child (by simp) (.refl _)))).inr, h.of_st rfl⟩
  | chanRecvNone _ _ _ _ => exact ⟨Good.int.inl, h⟩
  | chanClose _ _ _ => exact ⟨Good.int, h.of_st rfl⟩
  | rwRead _ _ _ => exact ⟨Good.arc, h.of_st rfl⟩
  | rwTryRead _ _ _ => exact ⟨Good.arc.inr, h.of_st rfl⟩
  | rwTryReadNone _ _ => exact ⟨Good.int.inl, h⟩
  | rwTryWrite _ _ _ => exact ⟨Good.int.inr, h⟩
  | rwTryWriteNone _ _ => exact ⟨Good.int.inl, h⟩
  | glob _ hf =>
    refine ⟨?_, h⟩
    rcases hf with ⟨_, _, _, -, rfl, -⟩ | ⟨_, _, _, -, rfl, -⟩
    · exact Good.lk
    · exact Good.arc
  | lockTake _ hk _ => exact ⟨hi.payGood O hk rfl, h.of_st rfl⟩
  | lockRestore _ ht _ _ _ =>
    exact ⟨Good.int, (ht.run h (hy1 (by simp [Rhs.vars]))).2.of_st rfl⟩
  | take hs =>
    refine ⟨h _ (hy1 (by simp [Rhs.vars])) _ _ hs, ?_⟩
    refine (h.of_st rfl).set (fun val h' => ?_)
    cases h'
    exact Good.newNode hh (Nat.le_refl _) (Nat.le_succ _) (Or.inl rfl)
  | takeS hs =>
    exact ⟨(h _ (hy1 (by simp [Rhs.vars])) _ _ hs).sub (Sub.inr (.refl _)),
      h.set (fun _ h' => by cases h'; exact Good.int.inl)⟩
  | @splitOff y i t c d n es hs hc hd hn =>
    have hyN : O y := hy1 (by simp [Rhs.vars])
    have hg := h y hyN true _ hs
    -- hg : Good m O (.node t c d es)
    let m1 : Mem := (({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 } : Mem).set y
      ⟨true, some (.node t c d (es.take n))⟩)
    have hGood : Good m O (.node t m.nid (m.nid + 1) (es.drop n)) := by
      have key : ∀ w, Sub w (.node t m.nid (m.nid + 1) (es.drop n)) →
          w = .node t m.nid (m.nid + 1) (es.drop n) ∨ Sub w (.node t c d es) := fun w hw => by
        rcases hw.cases' with h' | ⟨e, hc', hs'⟩
        · exact Or.inl h'
        · cases hc' with
          | elem he => exact Or.inr (Sub.child (List.mem_of_mem_drop he) hs')
      refine ⟨fun i' hi' => ?_, fun c' hc' => ?_, fun fs te ms e cs hp => ?_⟩
      · simp only [Val.ids, List.mem_cons] at hi'
        rcases hi' with rfl | rfl | hi'
        · exact hh.fresh_notOuter (Nat.le_refl _)
        · exact hh.fresh_notOuter (Nat.le_succ _)
        · obtain ⟨e, he, hie⟩ := mem_idsL_iff.mp hi'
          exact hg.ids i' ((Sub.child (List.mem_of_mem_drop he) (Sub.refl e)).ids i' hie)
      · rcases hc' with hc' | ⟨o, l, hc'⟩
        · rcases key _ hc' with h' | h'
          · cases h'
          · exact hg.addr c' (Or.inl h')
        · rcases key _ hc' with h' | h'
          · cases h'
          · exact hg.addr c' (Or.inr ⟨o, l, h'⟩)
      · rcases key _ hp with h' | h'
        · cases h'
        · exact hg.caps _ _ _ _ _ h'
    have hRun : RunGood m m1 O := by
      have hst : m1.st = (m.set y ⟨true, some (.node t c d (es.take n))⟩).st := by
        simp [m1, Mem.set]
      have hSet : RunGood m (m.set y ⟨true, some (.node t c d (es.take n))⟩) O :=
        (h.of_st rfl).set (fun val h' => by
          cases h'
          exact hg.node_sub (fun e he => List.mem_of_mem_take he))
      exact hSet.of_st hst
    exact ⟨hGood, hRun⟩

/-! ### Steps of the run -/

/-- A node whose elements are a good node's or good themselves is good. -/
theorem Good.node_mix {m : Mem} {O : Var → Prop} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (h : Good m O (.node t c d es)) (hd : d' = d ∨ ¬ Outer m O d')
    (hs : ∀ e ∈ es', e ∈ es ∨ Good m O e) : Good m O (.node t c d' es') := by
  have key : ∀ w, Sub w (.node t c d' es') →
      w = .node t c d' es' ∨ Sub w (.node t c d es) ∨ ∃ e, Good m O e ∧ Sub w e := fun w hw => by
    rcases hw.cases' with h' | ⟨e, hc, hs'⟩
    · exact Or.inl h'
    · cases hc with
      | elem he =>
        rcases hs _ he with he' | hg
        · exact Or.inr (Or.inl (Sub.child he' hs'))
        · exact Or.inr (Or.inr ⟨e, hg, hs'⟩)
  refine ⟨fun i hi => ?_, fun c' hc => ?_, fun fs te ms e cs hp => ?_⟩
  · simp only [Val.ids, List.mem_cons] at hi
    rcases hi with rfl | rfl | hi
    · exact h.ids _ (by simp [Val.ids])
    · rcases hd with rfl | hd
      · exact h.ids _ (by simp [Val.ids])
      · exact hd
    · obtain ⟨e, he, hie⟩ := mem_idsL_iff.mp hi
      rcases hs e he with he' | hg
      · exact h.ids i ((Sub.child he' (Sub.refl e)).ids i hie)
      · exact hg.ids i hie
  · rcases hc with hc | ⟨o, l, hc⟩
    · rcases key _ hc with h' | h' | ⟨e, hg, h'⟩
      · cases h'
      · exact h.addr c' (Or.inl h')
      · exact hg.addr c' (Or.inl h')
    · rcases key _ hc with h' | h' | ⟨e, hg, h'⟩
      · cases h'
      · exact h.addr c' (Or.inr ⟨o, l, h'⟩)
      · exact hg.addr c' (Or.inr ⟨o, l, h'⟩)
  · rcases key _ hp with h' | h' | ⟨e, hg, h'⟩
    · cases h'
    · exact h.caps _ _ _ _ _ h'
    · exact hg.caps _ _ _ _ _ h'

/-- A good tree with one node replaced by a good one is good. -/
theorem Good.repl {m : Mem} {O : Var → Prop} {n n' T T' : Val} (hr : Repl n n' T T') (hT : Good m O T)
    (hn : Good m O n') : Good m O T' := by
  induction hr with
  | here => exact hn
  | @elem t c d pre post e e' _ ih =>
    have he : Good m O e := hT.sub (Sub.child (by simp) (.refl _))
    refine hT.node_mix (Or.inl rfl) (fun x hx => ?_)
    simp only [List.mem_append, List.mem_cons] at hx
    rcases hx with hx | rfl | hx
    · exact Or.inl (by simp [hx])
    · exact Or.inr (ih he)
    · exact Or.inl (by simp [hx])
  | fst _ ih => exact (ih (hT.sub (Sub.fst (.refl _)))).pair (hT.sub (Sub.snd (.refl _)))
  | snd _ ih => exact (hT.sub (Sub.fst (.refl _))).pair (ih (hT.sub (Sub.snd (.refl _))))
  | inl _ ih => exact (ih (hT.sub (Sub.inl (.refl _)))).inl
  | inr _ ih => exact (ih (hT.sub (Sub.inr (.refl _)))).inr
  | pkg _ ih =>
    exact (ih (hT.sub (Sub.pkg (.refl _)))).pkg (hT.caps _ _ _ _ _ (.refl _))

/-- What a slot lends is good. -/
theorem lendSlot_good {M : Mem} {O : Var → Prop} {sl : Slot} {v : Val} (hl : lendSlot sl = some v)
    (h : ∀ val, sl.val = some val → Good M O val) : Good M O v := by
  rcases sl with ⟨_ | _, _ | val⟩ <;> simp [lendSlot] at hl
  · subst hl; exact h _ rfl
  · subst hl; exact (h _ rfl).lendOf

/-- Binding the parameters from arguments of the run keeps the run's slots good. -/
theorem BindParams.run {M m m' : Mem} {O : Var → Prop} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (hb : BindParams m ps as base i m') : RunGood M m O → (∀ a ∈ as, O a) → RunGood M m' O := by
  induction hb with
  | nil => exact fun h _ => h
  | @inp m m' t ps a as base i sl v ha hl _ ih =>
    intro h has
    refine ih (h.set (fun val hv => ?_)) (fun a' ha' => has a' (List.mem_cons_of_mem _ ha'))
    cases hv
    exact lendSlot_good hl (fun val hv => h a (has a (List.mem_cons_self ..)) sl.own val (by
      rw [ha]; rcases sl with ⟨_, _⟩; simp at hv; simp [hv]))
  | @sink m m' t ps a as base i v ha _ ih =>
    intro h has
    refine ih ((h.set (fun _ h' => by cases h')).set (fun val hv => ?_))
      (fun a' ha' => has a' (List.mem_cons_of_mem _ ha'))
    cases hv
    exact h a (has a (List.mem_cons_self ..)) true _ ha
  | inout _ ih => exact fun h has => ih h (fun a' ha' => has a' (List.mem_cons_of_mem _ ha'))

theorem BindParams.nv_eq {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (hb : BindParams m ps as base i m') : m'.nv = m.nv := by
  induction hb with
  | nil => rfl
  | inp _ _ _ ih => exact ih
  | sink _ _ ih => exact ih
  | inout _ ih => exact ih

theorem TakeVal.nv_eq {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) : m1.nv = m.nv := by
  cases h <;> rfl

theorem EvalR.nv_eq {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1)) :
    m1.nv = m.nv := by
  cases h
  all_goals first | rfl | exact (‹TakeVal _ _ _ _›).nv_eq | exact (Eq.trans rfl (‹TakeVal _ _ _ _›).nv_eq) | skip
  case pair h1 h2 => rw [h2.nv_eq, h1.nv_eq]
  case arcNew ht _ => exact ht.nv_eq
  case lockNew ht _ _ => exact ht.nv_eq
  case cellNew ht _ _ => exact ht.nv_eq
  case chanSendClosed _ ht _ _ _ _ => exact ht.nv_eq
  case chanSend _ ht _ _ _ _ _ => exact ht.nv_eq
  case lockRestore _ ht _ _ _ => exact ht.nv_eq

theorem RunFrame.mono {m : Mem} {s s' : Stmt} {O : Var → Prop} (h : RunFrame m s O)
    (hk : ∀ v ∈ s'.killVars, v ∈ s.killVars) : RunFrame m s' O :=
  ⟨fun v hv => h.kv v (hk v hv), h.fresh, h.good⟩

theorem TakeVal.nid_eq {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) : m1.nid = m.nid := by
  cases h <;> rfl

theorem TakeVal.st_low {m m1 : Mem} {O : Var → Prop} {y : Var} (hy : O y) {v : Val} (h : TakeVal m y v m1) :
    ∀ u, ¬ O u → m1.st u = m.st u :=
  fun _u hu => h.st_ne (fun e => hu (e ▸ hy))

/-- The owner a borrow of the run edits through is a slot of the run. -/
theorem NodeOf.run_owner {M m1 : Mem} {O : Var → Prop} (hg : RunGood M m1 O)
    (hst : ∀ u, ¬ O u → m1.st u = M.st u) {x o : Var} (hx : O x) {T : Val} {t : Ty} {c d : Nat}
    {es : List Val} (hno : NodeOf m1 x o T t c d es) :
    O o ∧ Good M O T ∧ Good M O (.node t c d es) := by
  obtain ⟨-, -, hT, h | ⟨hxs, hsub⟩⟩ := hno
  · obtain ⟨rfl, rfl⟩ := h
    exact ⟨hx, hg _ hx _ _ hT, hg _ hx _ _ hT⟩
  · have ho : O o := by
      refine Classical.byContradiction (fun hlt => (hg x hx false _ hxs).addr c (Or.inl (.refl _)) ?_)
      exact ⟨o, T, hlt, by rw [← hst o hlt]; exact hT, hsub.ids c (by simp [Val.ids])⟩
    have hgT := hg o ho true T hT
    exact ⟨ho, hgT, hgT.sub hsub⟩

theorem Release.nv_eq {m m' : Mem} {k : Nat} {t : Ty} {x : Var} (h : Release m k t x m') :
    m'.nv = m.nv := by
  cases h <;> rfl

/-- **A step of the run keeps its slots good** (the store it leaves, a
    panic's included), and `nv` does not go back. -/
theorem Step.runMem {P : Prog} {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {O : Var → Prop} {s : Stmt} {r : Res}
    (hs : Step P m s r) (hf : RunFrame m s O) : RunGood m r.mem O ∧ m.nv ≤ r.mem.nv := by
  have hh := hi.heap
  induction hs with
  | seqSkip | frozenSkip | iteT _ _ | iteF _ | «while» | panic | waitPanic _ | catchSkip
  | scopeDEmpty _ | scopeLFail _ _ | blockSkip | blockExit _ | loop | giveSkip
  | letvP _ | assignP _ | withElemOOB _ _ _ _ | takeBOOB _ _ _ | letdP _ =>
    exact ⟨hf.good, Nat.le_refl _⟩
  | seqL _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | seqP _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | rbindIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | frozenIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | frozenP _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | giveIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | giveP _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | catchIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeDIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeLIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | blockIn _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | blockP _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeDP _ _ _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeDPDrain _ _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeLPD _ _ _ _ _ ih => exact ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
  | scopeP _ _ _ ih =>
    obtain ⟨hg, hn⟩ := ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
    exact ⟨(hg.of_st rfl).remove _, hn⟩
  | rbindP _ _ ih =>
    obtain ⟨hg, hn⟩ := ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
    exact ⟨hg.remove _, hn⟩
  | scopeDPMoved _ _ ih =>
    obtain ⟨hg, hn⟩ := ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
    exact ⟨hg.remove _, hn⟩
  | catchP _ _ ih =>
    obtain ⟨hg, hn⟩ := ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
    exact ⟨hg.set (fun _ h' => by cases h'; exact Good.int), hn⟩
  | scopeLP _ hrel ih =>
    obtain ⟨hg, hn⟩ := ih (hf.mono fun v hv => by simp [Stmt.killVars, hv])
    exact ⟨(hg.remove _).of_st (by simp only [Res.mem]; rw [hrel.st_eq]; rfl), by simp only [Res.mem] at hn ⊢; rw [hrel.nv_eq]; exact hn⟩
  | letv _ hev =>
    obtain ⟨hg, hr⟩ := hev.run hi hf.good (fun y hy => hf.kv y (by simp [Stmt.killVars, hy]))
    exact ⟨hr.set (fun _ h' => by cases h'; exact hg), by simp [Res.mem, Mem.set, hev.nv_eq]⟩
  | letvU _ =>
    exact ⟨hf.good.set (fun _ h' => by cases h'), by simp [Res.mem, Mem.set]⟩
  | letd _ hev =>
    obtain ⟨hg, hr⟩ := hev.run hi hf.good (fun y hy => hf.kv y (by simp [Stmt.killVars, hy]))
    exact ⟨hr.set (fun _ h' => by cases h'; exact hg), by simp [Res.mem, Mem.set, hev.nv_eq]⟩
  | assign _ hev _ _ =>
    obtain ⟨hg, hr⟩ := hev.run hi hf.good (fun y hy => hf.kv y (by simp [Stmt.killVars, hy]))
    exact ⟨(hr.of_st rfl).set (fun _ h' => by cases h'; exact hg), by simp [Res.mem, Mem.set, hev.nv_eq]⟩
  | letcall _ _ hb =>
    refine ⟨(((hb.run hf.good (fun a ha => hf.kv a (by simp [Stmt.killVars, ha]))).set
      (fun _ h' => by cases h')).set (fun _ h' => by cases h')).of_st rfl, ?_⟩
    simp [Res.mem]
  | letrec _ _ _ =>
    refine ⟨((hf.good.set (fun _ h' => by cases h')).set (fun _ h' => by cases h')).of_st rfl, ?_⟩
    simp [Res.mem]
  | scopeSkip _ _ => exact ⟨(hf.good.of_st rfl).remove _, Nat.le_refl _⟩
  | rbindSkip _ => exact ⟨hf.good.remove _, Nat.le_refl _⟩
  | scopeDMoved _ => exact ⟨hf.good.remove _, Nat.le_refl _⟩
  | scopeDEnd _ _ => exact ⟨hf.good.of_st rfl, by simp [Res.mem]⟩
  | scopeDDrain _ => exact ⟨hf.good.of_st rfl, by simp [Res.mem]⟩
  | free _ _ => exact ⟨(hf.good.of_st rfl).set (fun _ h' => by cases h'), Nat.le_refl _⟩
  | scopeLSkip hrel _ =>
    exact ⟨(hf.good.remove _).of_st (by simp only [Res.mem]; rw [hrel.st_eq]; rfl), by simp only [Res.mem]; rw [hrel.nv_eq]; exact Nat.le_refl _⟩
  | @push m1 x y v t c d es ht hx _ _ =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars])
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨hv, hr⟩ := ht.run hf.good hy
    refine ⟨hr.set (fun _ h' => ?_), by simp [Res.mem, Mem.set, ht.nv_eq]⟩
    cases h'
    exact (hr x hxN _ _ hx).node_mix (Or.inl rfl) (fun e he => by
      simp only [List.mem_append, List.mem_singleton] at he
      rcases he with he | rfl
      · exact Or.inl he
      · exact Or.inr hv)
  | @pushRealloc m1 x y v t c d es ht hx _ _ =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars])
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨hv, hr⟩ := ht.run hf.good hy
    refine ⟨(hr.of_st rfl).set (fun _ h' => ?_), by simp [Res.mem, Mem.set, ht.nv_eq]⟩
    cases h'
    exact (hr x hxN _ _ hx).node_mix (Or.inr (hh.fresh_notOuter (Nat.le_of_eq ht.nid_eq.symm))) (fun e he => by
      simp only [List.mem_append, List.mem_singleton] at he
      rcases he with he | rfl
      · exact Or.inl he
      · exact Or.inr hv)
  | @editPush m1 b x y o v T T' t c d es ht hno hrp =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars, Edit.vars])
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨hv, hr⟩ := ht.run hf.good hy
    obtain ⟨-, hT, hn⟩ := hno.run_owner hr (ht.st_low hy) hxN
    refine ⟨hr.set (fun _ h' => ?_), by simp [Res.mem, Mem.set, ht.nv_eq]⟩
    cases h'
    exact hT.repl hrp (hn.node_mix (Or.inl rfl) (fun e he => by
      simp only [List.mem_append, List.mem_singleton] at he
      rcases he with he | rfl
      · exact Or.inl he
      · exact Or.inr hv))
  | @editPushRealloc m1 b x y o v T T' t c d es ht hno hrp =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars, Edit.vars])
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨hv, hr⟩ := ht.run hf.good hy
    obtain ⟨-, hT, hn⟩ := hno.run_owner hr (ht.st_low hy) hxN
    refine ⟨(hr.of_st rfl).set (fun _ h' => ?_), by simp [Res.mem, Mem.set, ht.nv_eq]⟩
    cases h'
    exact hT.repl hrp (hn.node_mix (Or.inr (hh.fresh_notOuter (Nat.le_of_eq ht.nid_eq.symm))) (fun e he => by
      simp only [List.mem_append, List.mem_singleton] at he
      rcases he with he | rfl
      · exact Or.inl he
      · exact Or.inr hv))
  | @editTrunc b x o i n T T' t c d es a' _ hno _ hrp =>
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨-, hT, hn⟩ := hno.run_owner hf.good (fun _ _ => rfl) hxN
    refine ⟨(hf.good.of_st rfl).set (fun _ h' => ?_), Nat.le_refl _⟩
    cases h'
    exact hT.repl hrp (hn.node_mix (Or.inl rfl) (fun e he => Or.inl (List.mem_of_mem_take he)))
  | @editSet m1 b x y o i n v T T' t c d es a' hlt _ ht hno _ hrp =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars, Edit.vars])
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨hv, hr⟩ := ht.run hf.good hy
    obtain ⟨-, hT, hn⟩ := hno.run_owner hr (ht.st_low hy) hxN
    refine ⟨(hr.of_st rfl).set (fun _ h' => ?_), by simp [Res.mem, Mem.set, ht.nv_eq]⟩
    cases h'
    exact hT.repl hrp (hn.node_mix (Or.inl rfl) (fun e he => by
      rcases List.mem_or_eq_of_mem_set he with he | rfl
      · exact Or.inl he
      · exact Or.inr hv))
  | @editSetOOB m1 b x y o i n v T t c d es a' _ ht _ _ _ =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars, Edit.vars])
    exact ⟨(ht.run hf.good hy).2.of_st rfl, by simp [Res.mem, ht.nv_eq]⟩
  | @insert m1 x y i n v t c d es _ ht hx _ _ =>
    have hy : O y := hf.kv y (by simp [Stmt.killVars])
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨hv, hr⟩ := ht.run hf.good hy
    refine ⟨hr.set (fun _ h' => ?_), by simp [Res.mem, Mem.set, ht.nv_eq]⟩
    cases h'
    exact (hr x hxN _ _ hx).node_mix (Or.inl rfl) (fun e he => by
      simp only [List.mem_append, List.mem_cons] at he
      rcases he with he | rfl | he
      · exact Or.inl (List.mem_of_mem_take he)
      · exact Or.inr hv
      · exact Or.inl (List.mem_of_mem_drop he))
  | @withElem v x i s t c d n es hlt hv _ _ _ _ =>
    have hvN : O v := hf.kv v (by simp [Stmt.killVars])
    have hg := hf.good v hvN _ _ hv
    refine ⟨(hf.good.set (fun _ h' => ?_)).set (fun _ h' => ?_), Nat.le_refl _⟩
    · cases h'
      exact hg.node_mix (Or.inl rfl) (fun e he => by
        simp only [List.mem_append] at he
        rcases he with he | he
        · exact Or.inl (List.mem_of_mem_take he)
        · exact Or.inl (List.mem_of_mem_drop he))
    · cases h'; exact hg.sub (Sub.child (List.getElem_mem hlt) (.refl _))
  | @takeB x y o i s n T T' t c d es hlt _ hno _ hrp =>
    have hxN : O x := hf.kv x (by simp [Stmt.killVars])
    obtain ⟨-, hT, hn⟩ := hno.run_owner hf.good (fun _ _ => rfl) hxN
    refine ⟨(hf.good.set (fun _ h' => ?_)).set (fun _ h' => ?_), Nat.le_refl _⟩
    · cases h'
      exact hT.repl hrp (hn.node_mix (Or.inl rfl) (fun e he => Or.inl (List.mem_of_mem_eraseIdx he)))
    · cases h'; exact hn.sub (Sub.child (List.getElem_mem hlt) (.refl _))
  | @unpair y x z s v w hy _ _ _ =>
    have hyN : O y := hf.kv y (by simp [Stmt.killVars])
    have hg := hf.good y hyN _ _ hy
    refine ⟨((hf.good.set (fun _ h' => by cases h')).set (fun _ h' => ?_)).set (fun _ h' => ?_),
      Nat.le_refl _⟩
    · cases h'; exact hg.sub (Sub.fst (.refl _))
    · cases h'; exact hg.sub (Sub.snd (.refl _))
  | @callc m1 x c j σ zs k o fs te ms env cs f fn hc _ _ _ hb =>
    have hcN : O c := hf.kv c (by simp [Stmt.killVars])
    have hg := hf.good c hcN _ _ hc
    have henv : RunGood m (envMem m env) O :=
      (hf.good.set (fun _ h' => by cases h'; exact (hg.sub (Sub.pkg (.refl _))).lendOf)).of_st rfl
    refine ⟨(((hb.run henv (fun a ha => ?_)).set (fun _ h' => by cases h')).set
      (fun _ h' => by cases h')).of_st rfl, by simp [Res.mem]; omega⟩
    simp only [List.mem_cons, List.mem_append] at ha
    rcases ha with (rfl | ha) | ha
    · exact hf.fresh _ (Nat.le_refl _)
    · exact hf.kv a (by simp [Stmt.killVars, ha])
    · exact hg.caps _ _ _ _ _ (.refl _) a ha
  | @callcE x c j zs k fs te ms env f fn hc _ _ _ _ =>
    have hg := hf.good c (hf.kv c (by simp [Stmt.killVars])) _ _ hc
    refine ⟨(((hf.good.set (fun _ h' => by cases h')).set (fun _ h' => ?_)).set
      (fun _ h' => by cases h')).of_st rfl, by simp [Res.mem, handMem]⟩
    cases h'; exact hg.sub (Sub.pkg (.refl _))
  | @callcD x c j zs k fs te ms env f fn pt hc _ _ _ _ =>
    have hg := hf.good c (hf.kv c (by simp [Stmt.killVars])) _ _ hc
    refine ⟨(((hf.good.set (fun _ h' => by cases h')).set (fun _ h' => ?_)).set
      (fun _ h' => by cases h')).of_st rfl, by simp [Res.mem, handMem]⟩
    cases h'; exact hg.sub (Sub.pkg (.refl _))
  | @withLock a x s k t v _ hk _ _ =>
    refine ⟨(hf.good.of_st rfl).set (fun _ h' => ?_), Nat.le_refl _⟩
    cases h'; exact hi.payGood O hk rfl
  | @reap r k n f u p _ hk _ =>
    refine ⟨(hf.good.set (fun _ h' => ?_)).of_st rfl, by simp [Res.mem]⟩
    cases h'; exact hi.payGood O hk rfl

theorem Stmt.headCallc_sub (s : Stmt) : ∀ v ∈ s.headCallc, v ∈ s.killVars := by
  induction s <;> intro v hv <;> simp_all [Stmt.headCallc, Stmt.killVars]

/-- An inout capture a call binds is a name the package captured. -/
theorem CapInoutAt.mem {P : Prog} {m : Mem} {c v : Var} (h : CapInoutAt P m c v) :
    ∃ o fs te ms env cs, m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩ ∧ v ∈ cs.map (·.1) := by
  obtain ⟨o, fs, te, ms, env, cs, j, f, fn, zs, i, hc, -, -, -, hi, hv, -⟩ := h
  refine ⟨o, fs, te, ms, env, cs, hc, ?_⟩
  obtain ⟨k, rfl⟩ : ∃ k, i = zs.length + 1 + k := ⟨i - (zs.length + 1), by omega⟩
  rw [List.getElem?_append_right (by simp)] at hv
  exact List.mem_of_getElem? hv

/-- **A step of the run keeps its frame.** -/
theorem Step.runFrame {P : Prog} {m m' : Mem} {Γ : Ctx} (hi : MInv m Γ) {O : Var → Prop} {s s' : Stmt}
    (hf : RunFrame m s O) (hs : Step P m s (.ok m' s')) : RunFrame m' s' O := by
  obtain ⟨hg, hn⟩ := hs.runMem hi hf
  refine ⟨fun v hv => ?_, fun v hv => hf.fresh v (Nat.le_trans hn hv), hg.congr (fun u hu => hf.st_eq hs u hu)⟩
  rcases hs.killVars_subH m' s' rfl v hv with h | h | ⟨c, hc, hca⟩
  · exact hf.kv v h
  · exact hf.fresh v h
  · obtain ⟨o, fs, te, ms, env, cs, hcs, hvc⟩ := hca.mem
    exact (hf.good c (hf.kv c (s.headCallc_sub c hc)) o _ hcs).caps fs te ms env cs (.refl _) v hvc

end A2
