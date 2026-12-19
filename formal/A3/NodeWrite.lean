module

public import A3.Adequacy

@[expose] public section

/-! A3 — a step that changes a node writes its cells (AGORA-1077).

`Step.adequate` and `Step.writes` (`A3/Adequacy.lean`) tie the footprint to
A2's rules for the address map.  A step can also change what a node holds
without changing a bit of the map: `takeB` rewrites the node in its owner's
tree, an element moved out, and no address is allocated or freed.  This
file ties the write flag to that.

A node `node t c d es` stands for two cells of the runtime's memory: the
control block `c` (the length and the buffer's address `d`) and the buffer
`d` (the elements, each as the buffer holds it: an element's own `Vec` is
its control block's address, `lendOf`).  **`Step.node_writes`**: if after a
step a tree holds a node at `c` whose cells no node at `c` held before, then
the step's write footprint holds `c`, and `d` too (or `d` is fresh: a
reallocation moves the elements to a new buffer), unless `c` itself is
fresh.  So a rule that changes a node's cells and marks them read fails a
proof here.  A node whose element changes deeper down keeps its cells (the
element's `Vec` is still at the same address), so only the node that
changes is asked of.

The trees asked of are what the store owns: its owned slots' and its
blocks' payloads, but not a lock block's payload after the step.  A
channel's queue, a lock's or a cell's payload is changed under the
runtime's mutex (no address, `A3/Defs.lean`), as `Step.adequate` leaves
those payloads out.  Before the step every payload counts, so a tree a
step takes out of a lock block (`withLock`, `lock_take`, `chan_recv`) is
no new node.  As in `Step.adequate`, the store's borrows hold no address
(`BorFree`). -/

namespace A3
open A2

/-- The node `node t c d es` is in a tree the store owns: an owned slot's,
    or a block's payload (a lock block's only when `L`). -/
def HeldAt (m : Mem) (L : Bool) (t : Ty) (c d : Nat) (es : List Val) : Prop :=
  (∃ x T, m.st x = some ⟨true, some T⟩ ∧ Sub (.node t c d es) T) ∨
  (∃ k bl, m.blk k = some bl ∧ (bl.kind = .lock → L = true) ∧ Sub (.node t c d es) bl.tree)

theorem HeldAt.all {m : Mem} {L : Bool} {t : Ty} {c d : Nat} {es : List Val} (h : HeldAt m L t c d es) :
    HeldAt m true t c d es := by
  rcases h with h | ⟨k, bl, hk, _, hs⟩
  · exact .inl h
  · exact .inr ⟨k, bl, hk, fun _ => rfl, hs⟩

/-- A node after a step, accounted for: a node at `c` with the same cells
    was there before, or `c` is fresh, or the step writes `c` and writes
    `d` or allocates it (`W`: the step's write footprint). -/
def NodeGood (m : Mem) (W : Nat → Prop) (t : Ty) (c d : Nat) (es : List Val) : Prop :=
  (∃ es0, HeldAt m true t c d es0 ∧ es0.map lendOf = es.map lendOf) ∨ m.nid ≤ c ∨
    (W c ∧ (W d ∨ m.nid ≤ d))

/-- Every node in the value is accounted for. -/
def ValGood (m : Mem) (W : Nat → Prop) (v : Val) : Prop :=
  ∀ t c d es, Sub (.node t c d es) v → NodeGood m W t c d es

/-- Every node the store `m'` owns, outside lock payloads, is accounted for. -/
def StoreGood (m : Mem) (W : Nat → Prop) (m' : Mem) : Prop :=
  ∀ t c d es, HeldAt m' false t c d es → NodeGood m W t c d es

/-! ### Accounting -/

theorem NodeGood.old {m : Mem} {W : Nat → Prop} {t : Ty} {c d : Nat} {es : List Val}
    (h : HeldAt m true t c d es) : NodeGood m W t c d es := .inl ⟨es, h, rfl⟩

theorem NodeGood.mono {m : Mem} {W W' : Nat → Prop} {t : Ty} {c d : Nat} {es : List Val}
    (h : NodeGood m W t c d es) (hw : ∀ i, W i → W' i) : NodeGood m W' t c d es := by
  rcases h with h | h | ⟨h1, h2⟩
  · exact .inl h
  · exact .inr (.inl h)
  · exact .inr (.inr ⟨hw _ h1, h2.imp_left (hw _)⟩)

theorem ValGood.mono {m : Mem} {W W' : Nat → Prop} {v : Val} (h : ValGood m W v)
    (hw : ∀ i, W i → W' i) : ValGood m W' v := fun t c d es hs => (h t c d es hs).mono hw

theorem StoreGood.mono {m m' : Mem} {W W' : Nat → Prop} (h : StoreGood m W m')
    (hw : ∀ i, W i → W' i) : StoreGood m W' m' := fun t c d es hs => (h t c d es hs).mono hw

theorem StoreGood.self {m : Mem} {W : Nat → Prop} : StoreGood m W m :=
  fun _ _ _ _ h => .old h.all

/-- `HeldAt` reads the bindings and the blocks only. -/
theorem StoreGood.congr {m m1 m2 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) (hst : m2.st = m1.st)
    (hblk : m2.blk = m1.blk) : StoreGood m W m2 := by
  intro t c d es hh
  rcases hh with ⟨x, T, hx, hs⟩ | ⟨k, bl, hk, hl, hs⟩
  · exact h t c d es (.inl ⟨x, T, hst ▸ hx, hs⟩)
  · exact h t c d es (.inr ⟨k, bl, hblk ▸ hk, hl, hs⟩)

theorem ValGood.of_sub {m : Mem} {W : Nat → Prop} {v w : Val} (h : ValGood m W v) (hs : Sub w v) :
    ValGood m W w := fun t c d es h' => h t c d es (h'.trans hs)

/-- An owned tree of the store the step starts from. -/
theorem ValGood.of_slot {m : Mem} {W : Nat → Prop} {x : Var} {T : Val}
    (hx : m.st x = some ⟨true, some T⟩) : ValGood m W T :=
  fun _ _ _ _ hs => .old (.inl ⟨x, T, hx, hs⟩)

/-- ... or of a store whose nodes are accounted for. -/
theorem ValGood.of_good {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {x : Var} {T : Val}
    (hx : m1.st x = some ⟨true, some T⟩) : ValGood m W T :=
  fun t c d es hs => h t c d es (.inl ⟨x, T, hx, hs⟩)

/-- A block's payload of the store the step starts from (any block). -/
theorem ValGood.of_blk {m : Mem} {W : Nat → Prop} {k : Nat} {bl : Blk} (hk : m.blk k = some bl) :
    ValGood m W bl.tree :=
  fun _ _ _ _ hs => .old (.inr ⟨k, bl, hk, fun _ => rfl, hs⟩)

/-- A value with no address holds no node. -/
theorem ValGood.of_noids {m : Mem} {W : Nat → Prop} {v : Val} (h : v.ids = []) : ValGood m W v := by
  intro t c d es hs
  have hc := hs.ids c (by simp [Val.ids])
  rw [h] at hc
  cases hc

theorem ValGood.int {m : Mem} {W : Nat → Prop} {n : Nat} : ValGood m W (.int n) :=
  fun _ _ _ _ h => by cases h

theorem ValGood.arc {m : Mem} {W : Nat → Prop} {k : Nat} {p : Val} : ValGood m W (.arc k p) :=
  fun _ _ _ _ h => by cases h

theorem ValGood.lk {m : Mem} {W : Nat → Prop} {k : Nat} : ValGood m W (.lk k) :=
  fun _ _ _ _ h => by cases h

theorem ValGood.cell {m : Mem} {W : Nat → Prop} {k : Nat} : ValGood m W (.cell k) :=
  fun _ _ _ _ h => by cases h

theorem ValGood.pair {m : Mem} {W : Nat → Prop} {a b : Val} (ha : ValGood m W a) (hb : ValGood m W b) :
    ValGood m W (.pair a b) := by
  intro t c d es h
  rcases h.pair_inv with h | h | h
  · cases h
  · exact ha _ _ _ _ h
  · exact hb _ _ _ _ h

theorem ValGood.inl {m : Mem} {W : Nat → Prop} {a : Val} (ha : ValGood m W a) : ValGood m W (.inl a) := by
  intro t c d es h
  cases h with
  | inl h => exact ha _ _ _ _ h

theorem ValGood.inr {m : Mem} {W : Nat → Prop} {a : Val} (ha : ValGood m W a) : ValGood m W (.inr a) := by
  intro t c d es h
  cases h with
  | inr h => exact ha _ _ _ _ h

/-- A node: the node itself, and its elements. -/
theorem ValGood.node {m : Mem} {W : Nat → Prop} {t : Ty} {c d : Nat} {es : List Val}
    (hn : NodeGood m W t c d es) (he : ∀ e ∈ es, ValGood m W e) : ValGood m W (.node t c d es) := by
  intro t' c' d' es' h
  rcases h.node_inv with h | ⟨e, hm, h⟩
  · cases h; exact hn
  · exact he e hm _ _ _ _ h

/-- An element of a node in a tree that is accounted for. -/
theorem ValGood.elem {m : Mem} {W : Nat → Prop} {t : Ty} {c d : Nat} {es : List Val}
    (h : ValGood m W (.node t c d es)) {e : Val} (he : e ∈ es) : ValGood m W e :=
  h.of_sub (.child he (.refl _))

/-! ### Changing a store -/

/-- Setting a slot: what it owns now is accounted for. -/
theorem StoreGood.set {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {x : Var} {o : Bool}
    {w : Option Val} (hv : o = true → ∀ v, w = some v → ValGood m W v) :
    StoreGood m W (m1.set x ⟨o, w⟩) := by
  intro t c d es hh
  rcases hh with ⟨y, T, hy, hs⟩ | ⟨k, bl, hk, hl, hs⟩
  · by_cases hxy : y = x
    · subst hxy
      simp only [Mem.set, upd_same, Option.some.injEq, Slot.mk.injEq] at hy
      obtain ⟨rfl, rfl⟩ := hy
      exact hv rfl T rfl _ _ _ _ hs
    · exact h _ _ _ _ (.inl ⟨y, T, by simpa [Mem.set, upd, hxy] using hy, hs⟩)
  · exact h _ _ _ _ (.inr ⟨k, bl, hk, hl, hs⟩)

theorem StoreGood.set_none {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {x : Var} {o : Bool} :
    StoreGood m W (m1.set x ⟨o, none⟩) :=
  h.set fun _ _ hv => by cases hv

theorem StoreGood.set_bor {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {x : Var}
    {w : Option Val} : StoreGood m W (m1.set x ⟨false, w⟩) :=
  h.set fun ho => by cases ho

theorem StoreGood.set_some {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {x : Var} {o : Bool}
    {v : Val} (hv : ValGood m W v) : StoreGood m W (m1.set x ⟨o, some v⟩) :=
  h.set fun _ _ he => by cases he; exact hv

theorem StoreGood.remove {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {x : Var} :
    StoreGood m W (m1.remove x) := by
  intro t c d es hh
  rcases hh with ⟨y, T, hy, hs⟩ | ⟨k, bl, hk, hl, hs⟩
  · by_cases hxy : y = x
    · subst hxy; simp [Mem.remove] at hy
    · exact h _ _ _ _ (.inl ⟨y, T, by simpa [Mem.remove, upd, hxy] using hy, hs⟩)
  · exact h _ _ _ _ (.inr ⟨k, bl, hk, hl, hs⟩)

/-- Setting a block: its payload is accounted for, or it is a lock block. -/
theorem StoreGood.blk {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {k : Nat} {bl : Blk}
    (hv : bl.kind ≠ .lock → ValGood m W bl.tree) :
    StoreGood m W { m1 with blk := upd m1.blk k (some bl) } := by
  intro t c d es hh
  rcases hh with ⟨y, T, hy, hs⟩ | ⟨k', bl', hk, hl, hs⟩
  · exact h _ _ _ _ (.inl ⟨y, T, hy, hs⟩)
  · by_cases he : k' = k
    · subst he
      have hk' : upd m1.blk k' (some bl) k' = some bl' := hk
      rw [upd_same] at hk'
      cases hk'
      exact hv (fun hk => absurd (hl hk) (by decide)) _ _ _ _ hs
    · have hk' : upd m1.blk k (some bl) k' = some bl' := hk
      rw [upd_ne _ _ he] at hk'
      exact h _ _ _ _ (.inr ⟨k', bl', hk', hl, hs⟩)

theorem StoreGood.lock {m m1 : Mem} {W : Nat → Prop} (h : StoreGood m W m1) {k : Nat} {t : Ty}
    {p : Option Val} : StoreGood m W { m1 with blk := upd m1.blk k (some ⟨t, .lock, p⟩) } :=
  h.blk fun hk => absurd rfl hk

/-! ### The trees a step moves -/

theorem TakeVal.storeGood {m m1 : Mem} {W : Nat → Prop} {y : Var} {v : Val} (h : TakeVal m y v m1) :
    StoreGood m W m1 := by
  cases h with
  | own _ => exact StoreGood.self.set_none
  | bor _ _ => exact StoreGood.self

theorem TakeVal.valGood {m m1 : Mem} {W : Nat → Prop} {y : Var} {v : Val} (h : TakeVal m y v m1)
    (hb : BorFree m) : ValGood m W v := by
  cases h with
  | own hy => exact ValGood.of_slot hy
  | bor hy _ => exact ValGood.of_noids (hb y v hy)

/-- What is accounted for after a hand-over is accounted for before it. -/
theorem NodeGood.of_take {m m1 : Mem} {W : Nat → Prop} {y : Var} {v : Val} (ht : TakeVal m y v m1)
    {t : Ty} {c d : Nat} {es : List Val} (h : NodeGood m1 W t c d es) : NodeGood m W t c d es := by
  have hn : m1.nid = m.nid := by cases ht <;> rfl
  rcases h with ⟨es0, ⟨x, T, hx, hs⟩ | ⟨k, bl, hk, hl, hs⟩, he⟩ | h | h
  · exact .inl ⟨es0, .inl ⟨x, T, TakeVal.st_back ht hx, hs⟩, he⟩
  · exact .inl ⟨es0, .inr ⟨k, bl, TakeVal.blk ht ▸ hk, hl, hs⟩, he⟩
  · exact .inr (.inl (hn ▸ h))
  · exact .inr (.inr (hn ▸ h))

theorem TakeVal.nid_eq' {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) : m1.nid = m.nid := by
  cases h <;> rfl

theorem ValGood.of_take {m m1 : Mem} {W : Nat → Prop} {y : Var} {v w : Val} (ht : TakeVal m y v m1)
    (h : ValGood m1 W w) : ValGood m W w := fun t c d es hs => (h t c d es hs).of_take ht

/-- A rewrite of a node in a tree: the nodes on the way down keep their
    cells (the rewritten node keeps its control block). -/
theorem Repl.lendOf_eq {n n' T T' : Val} (h : Repl n n' T T') (hl : lendOf n = lendOf n') :
    lendOf T = lendOf T' := by
  induction h with
  | here => exact hl
  | elem _ _ => rfl
  | fst _ ih => simp only [lendOf, ih]
  | snd _ ih => simp only [lendOf, ih]
  | inl _ ih => simp only [lendOf, ih]
  | inr _ ih => simp only [lendOf, ih]
  | pkg _ ih => simp only [lendOf, ih]

/-- **A rewrite through a borrow**: every node of the rewritten tree was in
    the tree with the same cells, or is in the new node. -/
theorem Repl.valGood {m : Mem} {W : Nat → Prop} {n n' T T' : Val} (h : Repl n n' T T')
    (hl : lendOf n = lendOf n') (hT : ValGood m W T) (hn : ValGood m W n') : ValGood m W T' := by
  induction h with
  | here => exact hn
  | @elem t c d pre post e e' hr ih =>
    have hold : ∀ x ∈ pre ++ e :: post, ValGood m W x := fun x hx => hT.elem hx
    intro t1 c1 d1 es1 hs
    rcases hs.node_inv with he | ⟨x, hx, hs⟩
    · cases he
      rcases hT _ _ _ _ (.refl _) with ⟨es0, h0, h0e⟩ | h0 | h0
      · refine .inl ⟨es0, h0, ?_⟩
        rw [h0e]
        simp [Repl.lendOf_eq hr hl]
      · exact .inr (.inl h0)
      · exact .inr (.inr h0)
    · rcases List.mem_append.mp hx with hx | hx
      · exact hold x (List.mem_append_left _ hx) _ _ _ _ hs
      · rcases List.mem_cons.mp hx with hx | hx
        · rw [hx] at hs; exact ih (hold e (by simp)) _ _ _ _ hs
        · exact hold x (by simp [hx]) _ _ _ _ hs
  | fst _ ih =>
    intro t1 c1 d1 es1 hs
    rcases hs.pair_inv with he | hs | hs
    · cases he
    · exact ih (hT.of_sub (.fst (.refl _))) _ _ _ _ hs
    · exact hT.of_sub (.snd (.refl _)) _ _ _ _ hs
  | snd _ ih =>
    intro t1 c1 d1 es1 hs
    rcases hs.pair_inv with he | hs | hs
    · cases he
    · exact hT.of_sub (.fst (.refl _)) _ _ _ _ hs
    · exact ih (hT.of_sub (.snd (.refl _))) _ _ _ _ hs
  | inl _ ih => exact ValGood.inl (ih (hT.of_sub (.inl (.refl _))))
  | inr _ ih => exact ValGood.inr (ih (hT.of_sub (.inr (.refl _))))
  | pkg _ ih =>
    intro t1 c1 d1 es1 hs
    cases hs with
    | pkg hs => exact ih (hT.of_sub (.pkg (.refl _))) _ _ _ _ hs

/-- Binding the parameters moves what a `sink` argument owns. -/
theorem BindParams.storeGood {m0 m m' : Mem} {W : Nat → Prop} {ps : List (PMode × Ty)} {as : List Var}
    {base i : Nat} (h : BindParams m ps as base i m') (hm : StoreGood m0 W m) : StoreGood m0 W m' := by
  induction h with
  | nil => exact hm
  | inp _ _ _ ih => exact ih hm.set_bor
  | sink ha _ ih => exact ih (hm.set_none.set_some (ValGood.of_good hm ha))
  | inout _ ih => exact ih hm

theorem Release.storeGood {m0 m m' : Mem} {W : Nat → Prop} {k : Nat} {t : Ty} {x : Var}
    (h : Release m k t x m') (hm : StoreGood m0 W m) : StoreGood m0 W m' := by
  cases h with
  | put _ _ _ _ => exact hm.lock.remove
  | drop _ _ _ _ => exact (hm.congr rfl rfl).remove

/-! ### A right-hand side -/

/-- **Evaluating a right-hand side**: what it hands back owned, and what the
    store it leaves owns, is accounted for, with its write footprint. -/
theorem EvalR.cells {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1))
    (hb : BorFree m) :
    (o = true → ValGood m (fun i => RTouch m r i true) v) ∧ StoreGood m (fun i => RTouch m r i true) m1 := by
  cases h with
  | new hes =>
    exact ⟨fun _ => ValGood.node (.inr (.inl (Nat.le_refl _)))
      (fun e he => by obtain ⟨_, _, rfl⟩ := hes.elem he; exact .int), StoreGood.self.congr rfl rfl⟩
  | moveOwn hy => exact ⟨fun _ => ValGood.of_slot hy, StoreGood.self.set_none⟩
  | fold hy => exact ⟨fun _ => ValGood.of_slot hy, StoreGood.self.set_none⟩
  | take hy =>
    exact ⟨fun _ => ValGood.of_slot hy, (StoreGood.self.congr rfl rfl).set_some
      (ValGood.node (.inr (.inl (Nat.le_refl _))) (by simp))⟩
  | pop hy _ _ =>
    refine ⟨fun _ => (ValGood.of_slot hy).elem (by simp), StoreGood.self.set_some (ValGood.node
      (.inr (.inr ⟨.popC hy, .inl (.popD hy)⟩)) fun x hx => (ValGood.of_slot hy).elem (List.mem_append_left _ hx))⟩
  | remove hn hy _ _ _ =>
    refine ⟨fun _ => (ValGood.of_slot hy).elem (List.getElem_mem hn), StoreGood.self.set_some (ValGood.node
      (.inr (.inr ⟨.removeC hy, .inl (.removeD hy)⟩)) fun x hx => (ValGood.of_slot hy).elem (List.mem_of_mem_eraseIdx hx))⟩
  | pair h1 h2 =>
    refine ⟨fun _ => ValGood.pair (TakeVal.valGood h1 hb) ((TakeVal.valGood h2 (TakeVal.borFree h1 hb).1).of_take h1), ?_⟩
    intro t c d es hh
    exact ((TakeVal.storeGood h2) t c d es hh).of_take h1
  | inl h1 => exact ⟨fun _ => ValGood.inl (TakeVal.valGood h1 hb), (TakeVal.storeGood h1)⟩
  | inr h1 => exact ⟨fun _ => ValGood.inr (TakeVal.valGood h1 hb), (TakeVal.storeGood h1)⟩
  | pack h1 =>
    refine ⟨fun _ => ?_, (TakeVal.storeGood h1)⟩
    intro t c d es hs
    cases hs with
    | pkg hs => exact TakeVal.valGood h1 hb _ _ _ _ hs
  | takel hy => exact ⟨fun _ => (ValGood.of_slot hy).of_sub (.inl (.refl _)), StoreGood.self.set_none⟩
  | taker hy => exact ⟨fun _ => (ValGood.of_slot hy).of_sub (.inr (.refl _)), StoreGood.self.set_none⟩
  | takeS hy =>
    exact ⟨fun _ => (ValGood.of_slot hy).of_sub (.inr (.refl _)), StoreGood.self.set_some (.inl .int)⟩
  | arcNew h1 _ =>
    refine ⟨fun _ => .arc, ((TakeVal.storeGood h1).blk fun _ => TakeVal.valGood h1 hb).congr rfl rfl⟩
  | lockNew h1 _ _ => exact ⟨fun _ => .lk, ((TakeVal.storeGood h1).lock).congr rfl rfl⟩
  | cellNew h1 _ _ => exact ⟨fun _ => .cell, ((TakeVal.storeGood h1).lock).congr rfl rfl⟩
  | slit _ =>
    refine ⟨(fun h => nomatch h), ((StoreGood.self.congr rfl rfl).blk fun _ => ?_).congr rfl rfl⟩
    refine ValGood.node (.inr (.inl (Nat.le_refl _))) fun e he => ?_
    obtain ⟨_, _, rfl⟩ := List.mem_map.mp he
    exact .int
  | arcClone _ => exact ⟨fun _ => .arc, StoreGood.self⟩
  | dup hy => exact ⟨fun _ => ValGood.of_slot hy, StoreGood.self⟩
  | lockClone _ => exact ⟨fun _ => .lk, StoreGood.self⟩
  | cellClone _ _ => exact ⟨fun _ => .cell, StoreGood.self⟩
  | glob _ hf =>
    rcases hf with ⟨_, _, _, _, rfl, _⟩ | ⟨_, _, _, _, rfl, _⟩
    · exact ⟨fun _ => .lk, StoreGood.self⟩
    · exact ⟨fun _ => .arc, StoreGood.self⟩
  | atomic _ _ _ _ _ => exact ⟨(fun h => nomatch h), StoreGood.self.lock⟩
  | chanSend _ h1 _ _ _ _ _ => exact ⟨(fun h => nomatch h), (TakeVal.storeGood h1).lock⟩
  | chanSendClosed _ h1 _ _ _ _ => exact ⟨(fun h => nomatch h), ((TakeVal.storeGood h1).lock).congr rfl rfl⟩
  | chanRecv _ hk _ _ _ _ =>
    refine ⟨fun _ => ValGood.inr ((ValGood.of_blk hk).of_sub ?_), StoreGood.self.lock⟩
    exact .fst (.child (by simp) (.refl _))
  | chanRecvNone _ _ _ _ => exact ⟨fun _ => .inl .int, StoreGood.self⟩
  | chanClose _ _ _ => exact ⟨(fun h => nomatch h), StoreGood.self.lock⟩
  | rwRead _ _ _ => exact ⟨fun _ => .arc, (StoreGood.self.blk fun _ => .int).congr rfl rfl⟩
  | rwTryRead _ _ _ => exact ⟨fun _ => .inr .arc, (StoreGood.self.blk fun _ => .int).congr rfl rfl⟩
  | rwTryReadNone _ _ => exact ⟨fun _ => .inl .int, StoreGood.self⟩
  | rwTryWrite _ _ _ => exact ⟨fun _ => .inr .int, StoreGood.self⟩
  | rwTryWriteNone _ _ => exact ⟨fun _ => .inl .int, StoreGood.self⟩
  | lockTake _ hk _ => exact ⟨fun _ => ValGood.of_blk hk, (StoreGood.self.lock).congr rfl rfl⟩
  | lockRestore _ h1 _ _ _ => exact ⟨(fun h => nomatch h), (TakeVal.storeGood h1).lock⟩
  | @splitOff y i t c d n es hy _ _ _ =>
    refine ⟨fun _ => ValGood.node (.inr (.inl (Nat.le_refl _)))
      (fun e he => (ValGood.of_slot hy).elem (List.mem_of_mem_drop he)),
      (StoreGood.self.congr rfl rfl).set_some (ValGood.node
        (.inr (.inr ⟨.splitOffC hy, .inl (.splitOffD hy)⟩))
        (fun e he => (ValGood.of_slot hy).elem (List.mem_of_mem_take he)))⟩
  | _ => exact ⟨(fun h => nomatch h), StoreGood.self⟩

/-! ### A step -/

/-- **A step's nodes are accounted for**: every node the store it leaves
    owns, outside lock payloads, was a node with the same cells before, or
    has a fresh control block, or the step's write footprint holds its
    control block and its buffer (or the buffer is fresh). -/
theorem Step.cells {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) (hb : BorFree m) :
    StoreGood m (fun i => Touch P m s i true) r.mem := by
  induction h with
  | seqSkip => exact StoreGood.self
  | seqL _ ih => exact ih.mono fun _ h => .seq h
  | seqP _ ih => exact ih.mono fun _ h => .seq h
  | letv _ he =>
    obtain ⟨hv, hm⟩ := EvalR.cells he hb
    exact (hm.mono fun _ h => .letv h).set fun ho _ hw => by cases hw; exact (hv ho).mono fun _ h => .letv h
  | letvP _ => exact StoreGood.self
  | letvU _ => exact StoreGood.self.set_none
  | letcall _ _ hbp => exact ((BindParams.storeGood hbp StoreGood.self).set_none.set_none).congr rfl rfl
  | scopeSkip _ _ => exact (StoreGood.self.congr rfl rfl).remove
  | scopeIn _ ih => exact ih.mono fun _ h => .scope h
  | scopeP _ _ _ ih => exact ((ih.mono fun _ h => .scope h).congr rfl rfl).remove
  | rbindSkip _ => exact StoreGood.self.remove
  | rbindIn _ ih => exact ih.mono fun _ h => .rbind h
  | rbindP _ _ ih => exact (ih.mono fun _ h => .rbind h).remove
  | frozenSkip | blockSkip | blockExit _ | loop | giveSkip => exact StoreGood.self
  | frozenIn _ ih => exact ih.mono fun _ h => .frozen h
  | frozenP _ ih => exact ih.mono fun _ h => .frozen h
  | blockIn _ ih => exact ih.mono fun _ h => .block h
  | blockP _ ih => exact ih.mono fun _ h => .block h
  | giveIn _ ih => exact ih.mono fun _ h => .give h
  | giveP _ ih => exact ih.mono fun _ h => .give h
  | assign _ he _ _ =>
    obtain ⟨hv, hm⟩ := EvalR.cells he hb
    exact ((hm.mono fun _ h => .assign h).congr rfl rfl).set fun ho _ hw => by
      cases hw; exact (hv ho).mono fun _ h => .assign h
  | assignP _ | iteT _ _ | iteF _ | «while» => exact StoreGood.self
  | push ht hx _ _ =>
    have hx' := TakeVal.st_back ht hx
    refine (TakeVal.storeGood ht).set_some (ValGood.node (.inr (.inr ⟨.pushC hx', .inl (.pushD hx')⟩))
      fun e he => ?_)
    rcases List.mem_append.mp he with he | he
    · exact (ValGood.of_slot hx').elem he
    · rw [List.mem_singleton.mp he]; exact TakeVal.valGood ht hb
  | pushRealloc ht hx _ _ =>
    have hx' := TakeVal.st_back ht hx
    have hn : _ = m.nid := TakeVal.nid_eq' ht
    refine ((TakeVal.storeGood ht).congr rfl rfl).set_some (ValGood.node
      (.inr (.inr ⟨.pushC hx', .inr (Nat.le_of_eq hn.symm)⟩)) fun e he => ?_)
    rcases List.mem_append.mp he with he | he
    · exact (ValGood.of_slot hx').elem he
    · rw [List.mem_singleton.mp he]; exact TakeVal.valGood ht hb
  | editPush ht hn hr =>
    have hn' := NodeOf.of_take ht hn
    have hT : ∀ {W}, ValGood m W _ := ValGood.of_slot hn'.2.2.1
    refine (TakeVal.storeGood ht).set_some (Repl.valGood hr rfl hT (ValGood.node
      (.inr (.inr ⟨.editC hn', .inl (.editD hn')⟩)) fun e he => ?_))
    rcases List.mem_append.mp he with he | he
    · exact (hT.of_sub hn'.sub).elem he
    · rw [List.mem_singleton.mp he]; exact TakeVal.valGood ht hb
  | editPushRealloc ht hn hr =>
    have hn' := NodeOf.of_take ht hn
    have hT : ∀ {W}, ValGood m W _ := ValGood.of_slot hn'.2.2.1
    have hnid : _ = m.nid := TakeVal.nid_eq' ht
    refine ((TakeVal.storeGood ht).congr rfl rfl).set_some (Repl.valGood hr rfl hT (ValGood.node
      (.inr (.inr ⟨.editC hn', .inr (Nat.le_of_eq hnid.symm)⟩)) fun e he => ?_))
    rcases List.mem_append.mp he with he | he
    · exact (hT.of_sub hn'.sub).elem he
    · rw [List.mem_singleton.mp he]; exact TakeVal.valGood ht hb
  | editTrunc _ hn _ hr =>
    have hT : ∀ {W}, ValGood m W _ := ValGood.of_slot hn.2.2.1
    exact (StoreGood.self.congr rfl rfl).set_some (Repl.valGood hr rfl hT (ValGood.node
      (.inr (.inr ⟨.editC hn, .inl (.editD hn)⟩)) fun e he => (hT.of_sub hn.sub).elem (List.mem_of_mem_take he)))
  | editSet _ _ ht hn _ hr =>
    have hn' := NodeOf.of_take ht hn
    have hT : ∀ {W}, ValGood m W _ := ValGood.of_slot hn'.2.2.1
    refine ((TakeVal.storeGood ht).congr rfl rfl).set_some (Repl.valGood hr rfl hT (ValGood.node
      (.inr (.inr ⟨.editC hn', .inl (.editD hn')⟩)) fun e he => ?_))
    rcases List.mem_or_eq_of_mem_set he with he | he
    · exact (hT.of_sub hn'.sub).elem he
    · rw [he]; exact TakeVal.valGood ht hb
  | editSetOOB _ ht _ _ _ => exact (TakeVal.storeGood ht).congr rfl rfl
  | insert _ ht hx _ _ =>
    have hx' := TakeVal.st_back ht hx
    refine (TakeVal.storeGood ht).set_some (ValGood.node (.inr (.inr ⟨.insertC hx', .inl (.insertD hx')⟩))
      fun e he => ?_)
    rcases List.mem_append.mp he with he | he
    · exact (ValGood.of_slot hx').elem (List.mem_of_mem_take he)
    · rcases List.mem_cons.mp he with he | he
      · rw [he]; exact TakeVal.valGood ht hb
      · exact (ValGood.of_slot hx').elem (List.mem_of_mem_drop he)
  | withElem hn hv _ _ _ =>
    refine (StoreGood.self.set_some (ValGood.node (.inr (.inr ⟨.withElemC hv, .inl (.withElemD hv)⟩))
      fun e he => ?_)).set_some ((ValGood.of_slot hv).elem (List.getElem_mem hn))
    rcases List.mem_append.mp he with he | he
    · exact (ValGood.of_slot hv).elem (List.mem_of_mem_take he)
    · exact (ValGood.of_slot hv).elem (List.mem_of_mem_drop he)
  | withElemOOB _ _ _ _ | takeBOOB _ _ _ => exact StoreGood.self
  | takeB hlt _ hn _ hr =>
    have hT : ∀ {W}, ValGood m W _ := ValGood.of_slot hn.2.2.1
    exact (StoreGood.self.set_some (Repl.valGood hr rfl hT (ValGood.node
      (.inr (.inr ⟨.takeBC hn, .inl (.takeBD hn)⟩))
      fun e he => (hT.of_sub hn.sub).elem (List.mem_of_mem_eraseIdx he)))).set_some
      ((hT.of_sub hn.sub).elem (List.getElem_mem hlt))
  | free _ _ => exact (StoreGood.self.congr rfl rfl).set_none
  | panic | waitPanic _ => exact StoreGood.self
  | letrec _ _ _ => exact (StoreGood.self.set_none.set_none).congr rfl rfl
  | catchIn _ ih => exact ih.mono fun _ h => .catchR h
  | catchSkip => exact StoreGood.self
  | unpair hy _ _ _ =>
    exact (StoreGood.self.set_none.set_some ((ValGood.of_slot hy).of_sub (.fst (.refl _)))).set_some
      ((ValGood.of_slot hy).of_sub (.snd (.refl _)))
  | callc _ _ _ _ hbp =>
    exact ((BindParams.storeGood hbp ((StoreGood.self.set_bor).congr rfl rfl)).set_none.set_none).congr rfl rfl
  | callcE hc _ _ _ _ =>
    exact ((StoreGood.self.set_none.set_some ((ValGood.of_slot hc).of_sub (.pkg (.refl _)))).set_none).congr
      rfl rfl
  | callcD hc _ _ _ _ =>
    exact ((StoreGood.self.set_none.set_some ((ValGood.of_slot hc).of_sub (.pkg (.refl _)))).set_none).congr
      rfl rfl
  | catchP _ _ ih => exact (ih.mono fun _ h => .catchR h).set_bor
  | letd _ he =>
    obtain ⟨hv, hm⟩ := EvalR.cells he hb
    exact (hm.mono fun _ h => .letd h).set fun ho _ hw => by cases hw; exact (hv ho).mono fun _ h => .letd h
  | letdP _ => exact StoreGood.self
  | scopeDIn _ ih => exact ih.mono fun _ h => .scopeD h
  | scopeDEnd _ _ | scopeDDrain _ => exact StoreGood.self.congr rfl rfl
  | scopeDEmpty _ => exact StoreGood.self
  | scopeDMoved _ => exact StoreGood.self.remove
  | scopeDP _ _ _ ih => exact ih.mono fun _ h => .scopeD h
  | scopeDPDrain _ _ ih => exact ih.mono fun _ h => .scopeD h
  | scopeDPMoved _ _ ih => exact (ih.mono fun _ h => .scopeD h).remove
  | scopeLPD _ _ _ _ _ ih => exact ih.mono fun _ h => .scopeL h
  | withLock _ hk _ _ =>
    exact ((StoreGood.self.lock).congr rfl rfl).set_some (ValGood.of_blk hk)
  | reap _ hk _ =>
    exact ((StoreGood.self.set_some (ValGood.of_blk hk)).blk fun _ => .int).congr rfl rfl
  | scopeLIn _ ih => exact ih.mono fun _ h => .scopeL h
  | scopeLSkip hrl _ => exact Release.storeGood hrl StoreGood.self
  | scopeLFail _ _ => exact StoreGood.self
  | scopeLP _ hrl ih => exact Release.storeGood hrl (ih.mono fun _ h => .scopeL h)

/-- **A step that changes a node writes it** (AGORA-1077).  A node a tree
    of the store holds after the step (outside a lock block's payload, which
    the runtime's mutex guards), whose cells no node at its control block
    `c` had before — its length, its buffer `d`, or what the buffer holds,
    an element's own `Vec` by its address — is the step's: the step's write
    footprint holds `c`, and holds `d` or allocates it, or `c` itself is
    fresh.  So a rule that changes a node's cells and marks them read, or
    not at all, fails here. -/
theorem Step.node_writes {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) (hb : BorFree m)
    {t : Ty} {c d : Nat} {es : List Val} (hn : HeldAt r.mem false t c d es)
    (hnew : ∀ es0, HeldAt m true t c d es0 → es0.map lendOf ≠ es.map lendOf) :
    (Touch P m s c true ∧ (Touch P m s d true ∨ m.nid ≤ d)) ∨ m.nid ≤ c := by
  rcases Step.cells h hb t c d es hn with ⟨es0, h0, he⟩ | h | h
  · exact absurd he (hnew es0 h0)
  · exact .inr h
  · exact .inl h

end A3
