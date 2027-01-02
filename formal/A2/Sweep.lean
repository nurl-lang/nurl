module

public import A2.ShareKept

@[expose] public section

/-! A2 — A3.1's sweep: the blocks nothing reaches are removed, and their
payloads freed (`Mem.sweep`).  It touches nothing else: the slots, `nid` and
`nv` stay, every reached block stays as it was, and only the addresses of
the unreached payloads are freed — none of which an owned tree or a reached
payload holds (`HeapOK.sweep`).

Every lemma is stated for the sweep from roots `R` that include the store's
slots (`Mem.sweepR`, `hR`): A3 sweeps from every thread's slots at once, and
a thread's facts survive that sweep as they survive its own. -/

namespace A2

@[simp] theorem Mem.sweep_st (m : Mem) : m.sweep.st = m.st := rfl
@[simp] theorem Mem.sweep_nv (m : Mem) : m.sweep.nv = m.nv := rfl
@[simp] theorem Mem.sweep_nid (m : Mem) : m.sweep.nid = m.nid := rfl
@[simp] theorem Mem.sweep_vals (m : Mem) : m.sweep.vals = m.vals := rfl

/-- A3.1: the sweep from the roots `R`: the blocks `R` does not reach are
    removed, and their payloads freed.  `Mem.sweep` is the sweep from the
    store's own slots (`Mem.sweep_eq`). -/
noncomputable def Mem.sweepR (R : Val → Prop) (m : Mem) : Mem :=
  { m with alloc := sweepAlloc R m.blk m.alloc, blk := sweepBlk R m.blk }

theorem Mem.sweep_eq (m : Mem) : m.sweep = m.sweepR m.vals := rfl

@[simp] theorem Mem.sweepR_st (R : Val → Prop) (m : Mem) : (m.sweepR R).st = m.st := rfl
@[simp] theorem Mem.sweepR_nv (R : Val → Prop) (m : Mem) : (m.sweepR R).nv = m.nv := rfl
@[simp] theorem Mem.sweepR_nid (R : Val → Prop) (m : Mem) : (m.sweepR R).nid = m.nid := rfl
@[simp] theorem Mem.sweepR_vals (R : Val → Prop) (m : Mem) : (m.sweepR R).vals = m.vals := rfl

theorem sweepBlk_some {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} {bl : Blk} :
    sweepBlk R B k = some bl ↔ B k = some bl ∧ Reached R B k := by
  unfold sweepBlk
  by_cases h : Reached R B k
  · simp [h]
  · simp [h]

theorem sweepAlloc_true {R : Val → Prop} {B : Nat → Option Blk} {a : Nat → Bool} {i : Nat} :
    sweepAlloc R B a i = true ↔ a i = true ∧ ¬ Unreached R B i := by
  unfold sweepAlloc
  by_cases h : Unreached R B i
  · simp [h]
  · simp [h]

/-- The swept store keeps exactly the reached blocks. -/
theorem Mem.sweepR_blk {R : Val → Prop} {m : Mem} {k : Nat} {bl : Blk} :
    (m.sweepR R).blk k = some bl ↔ m.blk k = some bl ∧ Reached R m.blk k :=
  sweepBlk_some

theorem Mem.sweep_blk {m : Mem} {k : Nat} {bl : Blk} :
    m.sweep.blk k = some bl ↔ m.blk k = some bl ∧ Reached m.vals m.blk k :=
  sweepBlk_some

/-- The swept store keeps every block it keeps as it was. -/
theorem Mem.sweepR_blkLe (R : Val → Prop) (m : Mem) : BlkLe (m.sweepR R).blk m.blk :=
  BlkLe.of_le fun _ _ h => (Mem.sweepR_blk.mp h).1

theorem Mem.sweep_blkLe (m : Mem) : BlkLe m.sweep.blk m.blk := Mem.sweepR_blkLe m.vals m

/-- An address stays live unless an unreached payload owns it. -/
theorem Mem.sweepR_alloc {R : Val → Prop} {m : Mem} {i : Nat} :
    (m.sweepR R).alloc i = true ↔ m.alloc i = true ∧ ¬ Unreached R m.blk i :=
  sweepAlloc_true

theorem Mem.sweep_alloc {m : Mem} {i : Nat} :
    m.sweep.alloc i = true ↔ m.alloc i = true ∧ ¬ Unreached m.vals m.blk i :=
  sweepAlloc_true

/-- What a block refers to through more blocks, it still refers to. -/
theorem Refers.grow {B B' : Nat → Option Blk} (hb : BlkLe B B') {v : Val} {k : Nat} (h : Refers B v k) :
    Refers B' v k := by
  rcases h with h | ⟨bl, hk, hst, h⟩
  · exact Or.inl h
  · obtain ⟨bl', hk', hkp⟩ := hb k bl hk
    exact Or.inr ⟨bl', hk', hkp.2.1 ▸ hst, hkp.rd ▸ h⟩

/-- What a part of a value refers to, the value refers to. -/
theorem Refers.sub {B : Nat → Option Blk} {v w : Val} {k : Nat} (h : Refers B w k) (hs : Sub w v) :
    Refers B v k := by
  rcases h with (⟨p, hp⟩ | hp) | ⟨bl, hk, hst, d, o, l, hd, hdi⟩
  · exact Or.inl (Or.inl ⟨p, hp.trans hs⟩)
  · exact Or.inl (Or.inr (hp.trans hs))
  · exact Or.inr ⟨bl, hk, hst, d, o, l, hd.trans hs, hdi⟩

/-- What a slot roots the sweep at is part of its value. -/
theorem Slot.Root.sub {sl : Slot} {v : Val} (h : sl.Root v) : ∃ w, sl.val = some w ∧ Sub v w := by
  rcases h with rfl | ⟨w, d, o, l, rfl, rfl, hs⟩
  · exact ⟨v, rfl, Sub.refl _⟩
  · exact ⟨w, rfl, hs⟩

/-- A view a slot holds is a root, owned or not. -/
theorem Slot.Root.view (o : Bool) (d a l : Nat) : Slot.Root ⟨o, some (.view d a l)⟩ (.view d a l) := by
  cases o
  · exact Or.inr ⟨_, d, a, l, rfl, rfl, Sub.refl _⟩
  · exact Or.inl rfl

theorem Slot.Root.refers {B : Nat → Option Blk} {sl : Slot} {v : Val} {k : Nat} (h : sl.Root v)
    (hr : Refers B v k) : ∃ w, sl.val = some w ∧ Refers B w k := by
  obtain ⟨w, hw, hs⟩ := h.sub
  exact ⟨w, hw, hr.sub hs⟩

/-- Reachability from more values, through more blocks, each kept as it was
    (A3.2's second cut: a lock block's payload, which may change, keeps
    blocks alive too). -/
theorem Reached.mono {R R' : Val → Prop} {B B' : Nat → Option Blk} (hR : ∀ v, R v → R' v)
    (hb : ∀ k bl, B k = some bl → B' k = some bl) {k : Nat} (h : Reached R B k) : Reached R' B' k := by
  induction h with
  | root hv hr => exact .root (hR _ hv) (hr.grow (BlkLe.of_le hb))
  | pay _ hk hr ih => exact .pay ih (hb _ _ hk) (hr.grow (BlkLe.of_le hb))

/-- Reachability from more values. -/
theorem Reached.roots {R R' : Val → Prop} {B : Nat → Option Blk} (hR : ∀ v, R v → R' v) {k : Nat}
    (h : Reached R B k) : Reached R' B k :=
  h.mono hR fun _ _ h => h

/-- Nothing (`.int 0`) refers to no block. -/
theorem Refers.not_int {B : Nat → Option Blk} {n k : Nat} : ¬ Refers B (.int n) k := by
  rintro ((⟨p, hp⟩ | hp) | ⟨bl, _, _, d, o, l, hd, _⟩)
  · cases p <;> cases hp
  · cases hp
  · cases hd

/-- What a block's holders read it keeps alive (`Blk.rd_keeps`). -/
theorem Refers.rd_keeps {B : Nat → Option Blk} {bl : Blk} {k : Nat} (h : Refers B bl.rd k) :
    Refers B bl.keeps k := by
  rcases bl.rd_keeps with he | he
  · rw [← he]; exact h
  · rw [he] at h; exact absurd h Refers.not_int

/-- A3.2's second cut: blocks as their holders see them name the same
    payloads that are read. -/
theorem Refers.rdBlk_iff {B : Nat → Option Blk} {v : Val} {k : Nat} :
    Refers (rdBlk B) v k ↔ Refers B v k := by
  unfold Refers
  constructor
  · rintro (h | ⟨bl, hk, hst, h⟩)
    · exact Or.inl h
    · obtain ⟨bl0, hk0, rfl⟩ := rdBlk_some.mp hk
      exact Or.inr ⟨bl0, hk0, by rw [Blk.rdOnly_kind] at hst; exact hst, by rw [Blk.rdOnly_rd] at h; exact h⟩
  · rintro (h | ⟨bl, hk, hst, h⟩)
    · exact Or.inl h
    · exact Or.inr ⟨bl.rdOnly, rdBlk_some.mpr ⟨bl, hk, rfl⟩, by rw [Blk.rdOnly_kind]; exact hst,
        by rw [Blk.rdOnly_rd]; exact h⟩

/-- What is reached through payloads that are read is reached. -/
theorem Reached.of_rdBlk {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Reached R (rdBlk B) k) :
    Reached R B k := by
  induction h with
  | root hv hr => exact .root hv (Refers.rdBlk_iff.mp hr)
  | pay _ hk hr ih =>
    obtain ⟨bl0, hk0, rfl⟩ := rdBlk_some.mp hk
    rw [Blk.rdOnly_keeps] at hr
    exact .pay ih hk0 (Refers.rdBlk_iff.mp hr).rd_keeps

/-- A kept block is seen by its holders as it was. -/
theorem BlkKeep.rdOnly {bl bl' : Blk} (h : BlkKeep bl bl') : bl'.rdOnly = bl.rdOnly := by
  obtain ⟨hty, hk, ha⟩ := h
  by_cases hl : bl.kind = .lock
  · obtain ⟨t, kd, p⟩ := bl; obtain ⟨t', kd', p'⟩ := bl'
    simp only at hty hk hl; subst hty hk hl; rfl
  · by_cases hd : bl.kind = .dead
    · obtain ⟨t, kd, p⟩ := bl; obtain ⟨t', kd', p'⟩ := bl'
      simp only at hty hk hd; subst hty hk hd; rfl
    · rw [ha hl hd]

/-- The blocks as their holders see them keep the blocks. -/
theorem BlkLe.rdBlk (B : Nat → Option Blk) : BlkLe B (rdBlk B) := by
  intro k bl hk
  refine ⟨bl.rdOnly, rdBlk_some.mpr ⟨bl, hk, rfl⟩, Blk.rdOnly_ty bl, Blk.rdOnly_kind bl, fun h h' => ?_⟩
  obtain ⟨t, kd, p⟩ := bl
  cases kd with
  | lock => exact absurd rfl h
  | dead => exact absurd rfl h'
  | arc => rfl
  | static => rfl
  | view => rfl

/-- A block a slot's value refers to is reached. -/
theorem Reached.of_slot {m : Mem} {x : Var} {v : Val} (hx : m.st x = some ⟨true, some v⟩)
    {k : Nat} (h : Refers m.blk v k) : Reached m.vals m.blk k :=
  .root ⟨x, _, hx, Or.inl rfl⟩ h

/-- Reachability through the swept blocks: the chains run through reached
    blocks only, which the sweep keeps. -/
theorem Reached.sweepBlk {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Reached R B k) :
    Reached R (sweepBlk R B) k := by
  induction h with
  | root hv hr =>
    rename_i v k
    refine .root hv ?_
    rcases hr with h | ⟨bl, hk, hst, h⟩
    · exact Or.inl h
    · exact Or.inr ⟨bl, sweepBlk_some.mpr ⟨hk, .root hv (Or.inr ⟨bl, hk, hst, h⟩)⟩, hst, h⟩
  | pay hr' hk hr ih =>
    rename_i k k' bl
    refine .pay ih (sweepBlk_some.mpr ⟨hk, hr'⟩) ?_
    rcases hr with h | ⟨bl', hk', hst, h⟩
    · exact Or.inl h
    · exact Or.inr ⟨bl', sweepBlk_some.mpr ⟨hk', .pay hr' hk (Or.inr ⟨bl', hk', hst, h⟩)⟩, hst, h⟩

/-- Reachability in the swept store. -/
theorem Reached.sweep {m : Mem} {k : Nat} (h : Reached m.vals m.blk k) :
    Reached m.sweep.vals m.sweep.blk k :=
  Reached.sweepBlk h

/-- **The sweep keeps the heap's invariant**: the owned trees are as they
    were, and their addresses, and the reached payloads', stay live — the
    sweep frees only what an unreached payload owns, which no owned tree and
    no other payload holds. -/
theorem HeapOK.sweepR {R : Val → Prop} {m : Mem} (hh : HeapOK m) : HeapOK (m.sweepR R) where
  nodup x t h := hh.nodup x t h
  disj x y t u hne h1 h2 := hh.disj x y t u hne h1 h2
  alloc x t h i hi := by
    obtain ⟨ha, hlt⟩ := hh.alloc x t h i hi
    refine ⟨Mem.sweepR_alloc.mpr ⟨ha, ?_⟩, hlt⟩
    rintro ⟨k, bl, hk, _, hik⟩
    exact hh.notPay h hi ⟨k, bl, hk, hik⟩
  blk k bl hk := by
    obtain ⟨hk0, hreach⟩ := Mem.sweepR_blk.mp hk
    obtain ⟨hkey, hnd, hall⟩ := hh.blk k bl hk0
    refine ⟨hkey, hnd, fun i hi => ?_⟩
    obtain ⟨ha, hlt, hsl, hoth⟩ := hall i hi
    refine ⟨Mem.sweepR_alloc.mpr ⟨ha, ?_⟩, hlt, hsl, fun k' bl' hk' hk'' => hoth k' bl' hk'
      (Mem.sweepR_blk.mp hk'').1⟩
    rintro ⟨k', bl', hk', hnr, hik'⟩
    by_cases he : k' = k
    · subst he; rw [hk0] at hk'; cases hk'; exact hnr hreach
    · exact hoth k' bl' he hk' hik'
  -- A3.3: a reached view reaches its lock block (its payload holds a share of it)
  views k' bl hk hv := by
    obtain ⟨hk0, hreach⟩ := Mem.sweepR_blk.mp hk
    obtain ⟨k, t, p, rfl, hkb⟩ := hh.views k' _ hk0 hv
    exact ⟨k, t, p, rfl, Mem.sweepR_blk.mpr ⟨hkb, .pay hreach hk0 (Or.inl (Or.inl ⟨none, Sub.fst (Sub.refl _)⟩))⟩⟩

theorem HeapOK.sweep {m : Mem} (hh : HeapOK m) : HeapOK m.sweep := hh.sweepR

/-- A3.3: an `arc` share's block, reached, is kept. -/
theorem ArcBlk.sweepR {R : Val → Prop} {m : Mem} {k : Nat} {u : Ty} {p : Val} (h : ArcBlk (m.blk k) u p)
    (hr : Reached R m.blk k) : ArcBlk ((m.sweepR R).blk k) u p := by
  rcases h with ⟨hg, h⟩ | ⟨w, k0, p0, hu, hp, h⟩
  · exact Or.inl ⟨hg, Mem.sweepR_blk.mpr ⟨h, hr⟩⟩
  · exact Or.inr ⟨w, k0, p0, hu, hp, Mem.sweepR_blk.mpr ⟨h, hr⟩⟩

/-! ### A3.1: the sweep keeps every borrow valid

AGORA-1158: the sweep roots at the owned slots' values and at the views the
borrowed slots hold, and follows shares (and a view of a literal's text)
only.  What an owned value refers to is reached from it (`Kept`).  Every
node, share or view the memory invariant holds valid lands, through a
dependency, at a root every node of which is kept by counted shares
(`MInv.rootSK`, `A2/ShareKept.lean`): in an owned tree, or in the payload
of a block reached through counted shares (`SLoc`), which the sweep keeps
(`SLoc.keptAt`).  So everything the invariant says of a slot holds over the
swept store (`MInv.sweep`), and so does `Covers` (`Covers.sweep`). -/

section
variable {R : Val → Prop} {m : Mem}

/-- Every block `v` refers to is reached from `R`: the sweep keeps it. -/
def Kept (R : Val → Prop) (m : Mem) (v : Val) : Prop := ∀ k, Refers m.blk v k → Reached R m.blk k

/-- AGORA-1158: `n` lies where the sweep keeps it: in an owned slot's tree,
    or in what holders read of a block `R` reaches. -/
def KeptAt (R : Val → Prop) (m : Mem) (n : Val) : Prop :=
  (∃ x T, m.st x = some ⟨true, some T⟩ ∧ Sub n T) ∨ ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd ∧ Reached R m.blk k

theorem Kept.sub {v w : Val} (h : Kept R m v) (hs : Sub w v) : Kept R m w := by
  intro k hr
  apply h k
  rcases hr with (⟨p, hp⟩ | hp) | ⟨bl, hk, hst, d, o, l, hd, hdi⟩
  · exact Or.inl (Or.inl ⟨p, hp.trans hs⟩)
  · exact Or.inl (Or.inr (hp.trans hs))
  · exact Or.inr ⟨bl, hk, hst, d, o, l, hd.trans hs, hdi⟩

/-- An owned slot's value is a root. -/
theorem Kept.slot (hR : ∀ v, m.vals v → R v) {x : Var} {v : Val}
    (hx : m.st x = some ⟨true, some v⟩) : Kept R m v :=
  fun _ h => .root (hR _ ⟨x, _, hx, Or.inl rfl⟩) h

/-- A borrowed slot's value is kept when its shares are reached: the views
    it holds are roots. -/
theorem Kept.borrowed (hR : ∀ v, m.vals v → R v) {x : Var} {w : Val}
    (hx : m.st x = some ⟨false, some w⟩) (hsh : ∀ k, ShareIn k w → Reached R m.blk k) : Kept R m w := by
  intro k hr
  rcases hr with hs | ⟨bl, hk, hst, d, o, l, hd, hdi⟩
  · exact hsh k hs
  · exact .root (hR _ ⟨x, _, hx, Or.inr ⟨w, d, o, l, rfl, rfl, hd⟩⟩) (Or.inr ⟨bl, hk, hst, d, o, l, Sub.refl _, hdi⟩)

theorem Kept.pay {k : Nat} {bl : Blk} (hr : Reached R m.blk k) (hk : m.blk k = some bl) :
    Kept R m bl.keeps := fun _ h => .pay hr hk h

/-- Nothing (`.int 0`) refers to no block. -/
theorem Kept.int (n : Nat) : Kept R m (.int n) := fun _ hr => absurd hr Refers.not_int

/-- A3.2: what a reached block's holders read is kept. -/
theorem Kept.rd {k : Nat} {bl : Blk} (hr : Reached R m.blk k) (hk : m.blk k = some bl) :
    Kept R m bl.rd := fun _ h => Kept.pay hr hk _ h.rd_keeps

/-- AGORA-980: a literal's text a kept value views is reached. -/
theorem Kept.sview {v : Val} (h : Kept R m v) {d o l : Nat} (hs : Sub (.view d o l) v) {k : Nat} {bl : Blk}
    (hk : m.blk k = some bl) (hst : bl.kind = .static) (hd : d ∈ bl.rd.ids) : Reached R m.blk k :=
  h k (Or.inr ⟨bl, hk, hst, d, o, l, hs, hd⟩)

theorem Kept.share {v : Val} (h : Kept R m v) {k : Nat} {p : Option Val} (hs : Sub (Val.share k p) v) :
    Reached R m.blk k :=
  h k (Or.inl (Or.inl ⟨p, hs⟩))

/-- A3.5: a cell share's block is reached. -/
theorem Kept.cell {v : Val} (h : Kept R m v) {k : Nat} (hs : Sub (.cell k) v) : Reached R m.blk k :=
  h k (Or.inl (Or.inr hs))

theorem Kept.arc {v : Val} (h : Kept R m v) {k : Nat} {p : Val} (hs : Sub (.arc k p) v) :
    Reached R m.blk k :=
  h k (Or.inl (Or.inl ⟨some p, hs⟩))

theorem Kept.lk {v : Val} (h : Kept R m v) {k : Nat} (hs : Sub (.lk k) v) : Reached R m.blk k :=
  h k (Or.inl (Or.inl ⟨none, hs⟩))

theorem KeptAt.sub {n w : Val} (h : KeptAt R m n) (hs : Sub w n) : KeptAt R m w := by
  rcases h with ⟨x, T, hx, h⟩ | ⟨k, bl, hk, h, hr⟩
  · exact .inl ⟨x, T, hx, hs.trans h⟩
  · exact .inr ⟨k, bl, hk, hs.trans h, hr⟩

/-- What lies where the sweep keeps it refers to reached blocks only. -/
theorem KeptAt.kept (hR : ∀ v, m.vals v → R v) {n : Val} (h : KeptAt R m n) : Kept R m n := by
  rcases h with ⟨x, T, hx, h⟩ | ⟨k, bl, hk, h, hr⟩
  · exact (Kept.slot hR hx).sub h
  · exact (Kept.rd hr hk).sub h

/-- AGORA-1158: a block reached through counted shares is reached from any
    roots that include the owned slots. -/
theorem SReached.reached (hR : ∀ v, m.vals v → R v) {k : Nat} (h : SReached m k) : Reached R m.blk k := by
  induction h with
  | root hx hs => exact .root (hR _ ⟨_, _, hx, Or.inl rfl⟩) (Or.inl hs)
  | pay _ hk hs ih => exact .pay ih hk (Refers.rd_keeps (Or.inl hs))

/-- AGORA-1158: what lies where counted shares keep it, the sweep keeps:
    a literal's text, through the view a slot holds of it. -/
theorem SLoc.keptAt (hR : ∀ v, m.vals v → R v) {n : Val} (h : SLoc m n) : KeptAt R m n := by
  rcases h with ⟨x, T, hx, h⟩ | ⟨k, bl, hk, h, hr | ⟨hst, _, x, sl, w, d, o, l, hx, hw, hs, hd⟩⟩
  · exact .inl ⟨x, T, hx, h⟩
  · exact .inr ⟨k, bl, hk, h, hr.reached hR⟩
  · refine .inr ⟨k, bl, hk, h, ?_⟩
    obtain ⟨ow, val⟩ := sl
    simp only at hw; subst hw
    cases ow with
    | true => exact Kept.sview (Kept.slot hR hx) hs hk hst hd
    | false =>
      exact .root (hR _ ⟨x, _, hx, Or.inr ⟨w, d, o, l, rfl, rfl, hs⟩⟩)
        (Or.inr ⟨bl, hk, hst, d, o, l, Sub.refl _, hd⟩)

/-- What a root kept by counted shares reaches, the sweep keeps. -/
theorem RootSK.reached (hR : ∀ v, m.vals v → R v) {r : Var} (h : RootSK m r) {k : Nat} (hr : ShReach m r k) :
    Reached R m.blk k := (h.shReach hr).reached hR

end

/-- The share an `ArcIn` names lies in the tree (A3.5: a lock share or a cell
    share, for a lock block). -/
theorem ArcIn.sub {τ : Ty} {T : Val} {u : Ty} {k : Nat} {p : Option Val} (h : ArcIn τ T u k p) :
    ShareIn k T := by
  induction h with
  | @here _ _ p => exact Or.inl ⟨some p, Sub.refl _⟩
  | @rguard _ _ p => exact Or.inl ⟨some p, Sub.refl _⟩
  | lk => exact Or.inl ⟨none, Sub.refl _⟩
  | cell => exact Or.inr (Sub.refl _)
  | child he _ ih => exact ih.imp (fun ⟨p, h⟩ => ⟨p, Sub.child he h⟩) (Sub.child he)
  | fst _ ih => exact ih.imp (fun ⟨p, h⟩ => ⟨p, Sub.fst h⟩) Sub.fst
  | snd _ ih => exact ih.imp (fun ⟨p, h⟩ => ⟨p, Sub.snd h⟩) Sub.snd
  | inl _ ih => exact ih.imp (fun ⟨p, h⟩ => ⟨p, Sub.inl h⟩) Sub.inl
  | inr _ ih => exact ih.imp (fun ⟨p, h⟩ => ⟨p, Sub.inr h⟩) Sub.inr
  | pkg _ _ ih => exact ih.imp (fun ⟨p, h⟩ => ⟨p, Sub.pkg h⟩) Sub.pkg
  | dtor _ ih => exact ih
  | mus _ ih => mu_ih; exact ih
  | mup _ ih => mu_ih; exact ih

theorem Kept.shareIn {R : Val → Prop} {m : Mem} {v : Val} (h : Kept R m v) {k : Nat} (hs : ShareIn k v) :
    Reached R m.blk k := h k (Or.inl hs)

/-- AGORA-1158: a part with a head address of a literal's text is read
    through that literal's block only (`static_rd_unique`). -/
def StaticUniq (B : Nat → Option Blk) : Prop :=
  ∀ k k0 bl bl0, B k = some bl → bl.kind = .static → B k0 = some bl0 →
    ∀ n, Sub n bl.rd → Sub n bl0.rd → ∀ i ∈ n.head, k0 = k

theorem HeapOK.staticUniq {m : Mem} (hh : HeapOK m) : StaticUniq m.blk :=
  fun _ _ _ _ hk hst hk0 _ hs hs0 _ hi => static_rd_unique hh hk hst hk0 hs hs0 hi

/-- ... and so through the blocks as their holders see them. -/
theorem StaticUniq.rdBlk {B : Nat → Option Blk} (h : StaticUniq B) : StaticUniq (rdBlk B) := by
  intro k k0 bl bl0 hk hst hk0 n hs hs0 i hi
  obtain ⟨c, hc, rfl⟩ := rdBlk_some.mp hk
  obtain ⟨c0, hc0, rfl⟩ := rdBlk_some.mp hk0
  rw [Blk.rdOnly_kind] at hst; rw [Blk.rdOnly_rd] at hs hs0
  exact h k k0 c c0 hc hst hc0 n hs hs0 i hi

section
variable {R : Val → Prop} {m : Mem} (hR : ∀ v, m.vals v → R v)
include hR

omit hR in
theorem NodeAt.sweep {c : Nat} {n : Val} (h : NodeAt m c n) (hk : KeptAt R m n) :
    NodeAt (m.sweepR R) c n := by
  obtain ⟨ty, d, es, rfl⟩ := h.eq
  rcases hk with ⟨x, T, hT, hs⟩ | ⟨k, bl, hk, hs, hr⟩
  · exact Or.inl ⟨x, T, hT, hs, ty, d, es, rfl⟩
  · exact Or.inr ⟨k, bl, Mem.sweepR_blk.mpr ⟨hk, hr⟩, hs, ty, d, es, rfl⟩

omit hR in
/-- A node a view reads lies where the sweep keeps it: a place that is a
    literal's text is the literal's own block (`static_rd_unique`). -/
theorem DataAtM.sweep (hu : StaticUniq m.blk) {d : Nat} {n : Val} (h : DataAtM m d n) (hk : KeptAt R m n) :
    DataAtM (m.sweepR R) d n := by
  rcases h with ⟨x, T, hT, hs, hn⟩ | ⟨k0, bl0, hk0, hs0, ty, c, es, rfl, hks⟩
  · exact Or.inl ⟨x, T, hT, hs, hn⟩
  · rcases hk with ⟨x, T, hT, hs⟩ | ⟨k, bl, hk, hs, hr⟩
    · exact Or.inl ⟨x, T, hT, hs, ty, c, es, rfl⟩
    · by_cases hst : bl.kind = .static
      · have he := hu k k0 bl bl0 hk hst hk0 _ hs hs0 d (by simp [Val.head])
        subst he
        exact Or.inr ⟨k0, bl0, Mem.sweepR_blk.mpr ⟨hk0, hr⟩, hs0, ty, c, es, rfl, hks⟩
      · exact Or.inr ⟨k, bl, Mem.sweepR_blk.mpr ⟨hk, hr⟩, hs, ty, c, es, rfl, .inl hst⟩

omit hR in
theorem DataAt.sweep {d : Nat} {n : Val} (h : DataAt m d n) (hk : KeptAt R m n) :
    DataAt (m.sweepR R) d n := by
  obtain ⟨ty, c, es, rfl⟩ := h.eq
  rcases hk with ⟨x, T, hT, hs⟩ | ⟨k, bl, hk, hs, hr⟩
  · exact Or.inl ⟨x, T, hT, hs, ty, c, es, rfl⟩
  · exact Or.inr ⟨k, bl, Mem.sweepR_blk.mpr ⟨hk, hr⟩, hs, ty, c, es, rfl⟩

omit hR in
/-- AGORA-980: a static literal's view keeps its block, which the sweep keeps. -/
theorem SViewAt.sweep {d o l : Nat} {s : Ty} (h : SViewAt m d o l s)
    (hd : ∀ k bl, m.blk k = some bl → bl.kind = .static → d ∈ bl.rd.ids → Reached R m.blk k) :
    SViewAt (m.sweepR R) d o l s := by
  obtain ⟨ht, k, bl, c, es, hk, hks, hs, hl, hw⟩ := h
  exact ⟨ht, k, bl, c, es, Mem.sweepR_blk.mpr ⟨hk, hd k bl hk hks (hs.ids d (by simp [Val.ids]))⟩, hks, hs, hl, hw⟩

omit hR in
/-- AGORA-1179: a kept payload's views stay as `PaySelf` says: its own nodes
    go with it, and the static text it views is reached (`Kept.sview`). -/
theorem PaySelf.sweep {τ : Ty} {v : Val} (h : PaySelf m.blk τ v) (hkp : Kept R m v) :
    PaySelf (m.sweepR R).blk τ v := fun s w hw => by
  obtain ⟨d, o, l, rfl, hpv⟩ := h s w hw
  refine ⟨d, o, l, rfl, ?_⟩
  rcases hpv with h | ⟨ht, k, bl, c, es, hk, hks, hs, hl, hwf⟩
  · exact Or.inl h
  · exact Or.inr ⟨ht, k, bl, c, es, Mem.sweepR_blk.mpr ⟨hk, hkp.sview hw.sub hk hks (hs.ids d (by simp [Val.ids]))⟩,
      hks, hs, hl, hwf⟩

/-- What a root kept by counted shares reaches, it reaches in the swept
    store: every node inside it lies where the sweep keeps it. -/
theorem RootNode.sweep (hu : StaticUniq m.blk) {r : Var} (hr : RootSK m r) {n : Val} (h : RootNode m r n) :
    RootNode (m.sweepR R) r n := by
  have hloc := (hr n h).2
  rcases h with ⟨T, hT, ht⟩ | ⟨v, c, hv, ht, hn⟩ | ⟨v, d, o, l, hv, ht, hn⟩ | h
  · exact Or.inl ⟨T, hT, ht⟩
  · obtain ⟨ty, d, es, rfl⟩ := hn.eq
    exact Or.inr (Or.inl ⟨v, c, hv, ht, hn.sweep ((hloc ty c d es (Sub.refl _)).keptAt hR)⟩)
  · obtain ⟨ty, c, es, rfl⟩ := hn.dataAt.eq
    exact Or.inr (Or.inr (Or.inl ⟨v, d, o, l, hv, ht, hn.sweep hu ((hloc ty c d es (Sub.refl _)).keptAt hR)⟩))
  · exact Or.inr (Or.inr (Or.inr h))

theorem RootAt.sweep (hu : StaticUniq m.blk) {dep : Dep} (hr : RootSK m dep.root) {n : Val} (h : RootAt m dep n) :
    RootAt (m.sweepR R) dep n := by
  obtain ⟨r, k⟩ := dep
  cases k <;> first | exact RootNode.sweep hR hu hr h | exact h

theorem RootMem.sweep (hu : StaticUniq m.blk) {r : Var} (hr : RootSK m r) (h : RootMem m r) :
    RootMem (m.sweepR R) r := by
  rcases h with h | ⟨n0, hn⟩
  · exact Or.inl h
  · exact Or.inr ⟨n0, hn.sweep hR hu hr⟩

/-- AGORA-1158: what a kept root reaches through shares, it reaches so in
    the swept store. -/
theorem ShReach.sweep (hu : StaticUniq m.blk) {r : Var} (hr : RootSK m r) {k : Nat} (h : ShReach m r k) :
    ShReach (m.sweepR R) r k := by
  induction h with
  | node h0 hs => exact .node (h0.sweep hR hu hr) hs
  | pay hp hk hs ih => exact .pay ih (Mem.sweepR_blk.mpr ⟨hk, hr.reached hR hp⟩) hs

theorem InPayOf.sweep (hu : StaticUniq m.blk) {r : Var} (hr : RootSK m r) {n : Val} (h : InPayOf m r n) :
    InPayOf (m.sweepR R) r n := by
  obtain ⟨k, bl, hk, hs, hsr⟩ := h
  exact ⟨k, bl, Mem.sweepR_blk.mpr ⟨hk, hr.reached hR hsr⟩, hs, hsr.sweep hR hu hr⟩

theorem Landed.sweep (hu : StaticUniq m.blk) {dep : Dep} (hr : RootSK m dep.root) {n : Val} (h : Landed m dep n) :
    Landed (m.sweepR R) dep n := by
  rcases h with ⟨n0, h0, hl⟩ | ⟨hs, hro, hp⟩
  · exact Or.inl ⟨n0, RootAt.sweep hR hu hr h0, hl⟩
  · exact Or.inr ⟨hs, hro.sweep hR hu hr, hp.sweep hR hu hr⟩

theorem ArcLanded.sweep (hu : StaticUniq m.blk) {dep : Dep} (hr : RootSK m dep.root) {n : Val}
    (h : ArcLanded m dep n) : ArcLanded (m.sweepR R) dep n := by
  rcases h with ⟨n0, h0, hl⟩ | ⟨hs, hro, hsr⟩
  · exact Or.inl ⟨n0, RootAt.sweep hR hu hr h0, hl⟩
  · exact Or.inr ⟨hs, hro.sweep hR hu hr, fun k h => (hsr k h).sweep hR hu hr⟩

/-- A landed node is kept: it lies where counted shares keep it. -/
theorem Landed.kept {dep : Dep} (hr : RootSK m dep.root) {t : Ty} {c d : Nat} {es : List Val}
    (h : Landed m dep (.node t c d es)) : Kept R m (.node t c d es) :=
  ((h.sloc hr).keptAt hR).kept hR

theorem ViewAt.sweep (hu : StaticUniq m.blk) {dep : Dep} (hr : RootSK m dep.root) {d o l : Nat} {s : Ty}
    (h : ViewAt m dep d o l s) : ViewAt (m.sweepR R) dep d o l s := by
  obtain ⟨c, es, hk, hla, hl, hw⟩ := h
  exact ⟨c, es, hk, hla.sweep hR hu hr, hl, hw⟩

omit hR in
/-- No dependency by name lands. -/
theorem Landed.not_name {dep : Dep} {n : Val} (h : Landed m dep n) : dep.kind.isName = false := by
  rcases h with ⟨_, _, hk⟩ | ⟨hk, _⟩
  · rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl
  · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl

/-- The views a kept tree holds stay valid, given that the roots of what it
    holds are kept by counted shares (a value of type `int` holds none). -/
theorem ViewsOK.sweep (hu : StaticUniq m.blk) {τ : Ty} {T : Val} {H : List Dep} (h : ViewsOK m τ T H)
    (hT : Kept R m T) (hH : τ ≠ .int → ∀ dep ∈ H, dep.kind.isName = false → RootSK m dep.root) :
    ViewsOK (m.sweepR R) τ T H := by
  intro s v hin
  have hτ : τ ≠ .int := by rintro rfl; cases hin
  obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := h s v hin
  · have hnm : dep.kind.isName = false := by obtain ⟨_, _, _, hla, _⟩ := ha; exact hla.not_name
    exact ⟨d, o, l, rfl, .inl ⟨dep, hd, ha.sweep hR hu (hH hτ dep hd hnm)⟩⟩
  · exact ⟨d, o, l, rfl, .inr (hsv.sweep fun k bl hk hks hdi => hT.sview hin.sub hk hks hdi)⟩

omit hR in
theorem SharesOK.sweep {τ : Ty} {T : Val} (h : SharesOK m τ T) (hT : Kept R m T) :
    SharesOK (m.sweepR R) τ T := fun u k p ha => by
  cases p with
  | some p => exact ArcBlk.sweepR (h u k _ ha) (hT.shareIn ha.sub)
  | none =>
    obtain ⟨o, ho⟩ := h u k none ha
    exact ⟨o, Mem.sweepR_blk.mpr ⟨ho, hT.shareIn ha.sub⟩⟩

theorem HrefAt.sweep (hu : StaticUniq m.blk) {dep : Dep} (hr : RootSK m dep.root) {c : Nat} {t : Ty} {H : List Dep}
    (hH : ∀ dep ∈ H, RootSK m dep.root) (h : HrefAt m dep c t H) : HrefAt (m.sweepR R) dep c t H := by
  obtain ⟨d, es, hla, hw, hv, hn, hsh⟩ := h
  have hkn := hla.kept hR hr
  exact ⟨d, es, hla.sweep hR hu hr, hw, hv.sweep hR hu hkn fun _ dep hd _ => hH dep hd, hn, hsh.sweep hkn⟩

/-- A borrowed value stays valid: what it depends on and holds is kept by
    counted shares, and the blocks it refers to are reached. -/
theorem ValOK.sweep (hu : StaticUniq m.blk) {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H)
    (hv : Kept R m v) (hd : ∀ dep ∈ P ++ H, RootSK m dep.root) : ValOK (m.sweepR R) τ v P H := by
  induction h with
  | int => exact .int
  | href h =>
    obtain ⟨dep, hdp, ha⟩ := h
    exact .href ⟨dep, hdp, ha.sweep hR hu (hd dep (List.mem_append_left _ hdp))
      fun dep h => hd dep (List.mem_append_right _ h)⟩
  | view h he =>
    obtain ⟨dep, hdp, ha⟩ := h
    refine .view ⟨dep, hdp, ha.sweep hR hu (hd dep (List.mem_append_left _ hdp))⟩ (fun hvw => ?_)
    -- (AGORA-1408: the viewed buffer, kept as a borrowed Vec's is)
    obtain ⟨dep', hd', c, es, hla, hwn, hvs⟩ := he hvw
    have hr' := hd dep' (List.mem_append_left _ hd')
    have hkn := hla.kept hR hr'
    exact ⟨dep', hd', c, es, hla.sweep hR hu hr', hwn,
      hvs.sweep hR hu hkn fun _ dep h _ => hd dep (List.mem_append_right _ h)⟩
  | sview h => exact .sview (h.sweep fun k bl hk hks hdi => hv.sview (Sub.refl _) hk hks hdi)
  | pair _ _ ihx ihy =>
    exact .pair (ihx (hv.sub (Sub.fst (Sub.refl _))) fun dep h => hd dep (append_proj_sub h))
      (ihy (hv.sub (Sub.snd (Sub.refl _))) fun dep h => hd dep (append_proj_sub h))
  | inl _ ih => exact .inl (ih (hv.sub (Sub.inl (Sub.refl _))) fun dep h => hd dep (append_proj_sub h))
  | inr _ ih => exact .inr (ih (hv.sub (Sub.inr (Sub.refl _))) fun dep h => hd dep (append_proj_sub h))
  | pkg _ hq ih => exact .pkg (ih (hv.sub (Sub.pkg (Sub.refl _))) fun dep h => hd dep (append_envDeps_sub h)) hq
  | arc hk hw hvf hl =>
    obtain ⟨dep, hdp, hla⟩ := hl
    exact .arc (ArcBlk.sweepR hk (hv.arc (Sub.refl _))) hw hvf
      ⟨dep, hdp, hla.sweep hR hu (hd dep (List.mem_append_left _ hdp))⟩
  | rguard hk hw hvf hl =>
    obtain ⟨dep, hdp, hla⟩ := hl
    exact .rguard (ArcBlk.sweepR hk (hv.arc (Sub.refl _))) hw hvf
      ⟨dep, hdp, hla.sweep hR hu (hd dep (List.mem_append_left _ hdp))⟩
  | lk h hl =>
    obtain ⟨o, ho⟩ := h
    obtain ⟨dep, hdp, hla⟩ := hl
    exact .lk ⟨o, Mem.sweepR_blk.mpr ⟨ho, hv.lk (Sub.refl _)⟩⟩
      ⟨dep, hdp, hla.sweep hR hu (hd dep (List.mem_append_left _ hdp))⟩
  | cell h hl =>
    obtain ⟨o, ho⟩ := h
    obtain ⟨dep, hdp, n0, hr, hlk⟩ := hl
    exact .cell ⟨o, Mem.sweepR_blk.mpr ⟨ho, hv.cell (Sub.refl _)⟩⟩
      ⟨dep, hdp, n0, RootAt.sweep hR hu (hd dep (List.mem_append_left _ hdp)) hr, hlk⟩
  | dtor _ ih => exact .dtor (ih hv hd)
  | mus _ ih => mu_ih; exact .mus (ih hv hd)
  | mup _ ih => mu_ih; exact .mup (ih hv hd)

/-- A slot's facts hold over the swept store, given that the roots of what
    a live slot depends on and holds are kept by counted shares, and so are
    a live borrowed slot's shares. -/
theorem SlotOK.sweep (hu : StaticUniq m.blk) {v : Var} {E : Entry} {sl : Slot} (hsl : m.st v = some sl)
    (h : SlotOK m E sl) (hroot : E.live = true → E.ty ≠ .int → ∀ dep ∈ E.vdeps, RootSK m dep.root)
    (hsr : E.live = true → ∀ w, sl = ⟨false, some w⟩ → ∀ k, ShareIn k w → SReached m k) :
    SlotOK (m.sweepR R) E sl := by
  obtain ⟨h1, h2, h3⟩ := h
  refine ⟨h1, fun ho => ?_, fun ho hl => ?_⟩
  · obtain ⟨a, b, c⟩ := h2 ho
    refine ⟨a, b, fun hl => ?_⟩
    obtain ⟨T, hT, hvs⟩ := c hl
    have hx : m.st v = some ⟨true, some T⟩ := by
      obtain ⟨o, val⟩ := sl; simp only at hT ho; subst hT; subst ho; exact hsl
    refine ⟨T, hT, hvs.sweep hR hu (Kept.slot hR hx) fun hn dep hd _ => hroot hl hn dep ?_⟩
    -- (what a slot holds is among what the entry depends on, `.dyn` too)
    simp only [Entry.vdeps]; split <;> simp [hd]
  · have hos : E.mode.ownSlot = false := SlotOK.ownSlot_false h1 ho
    obtain ⟨w, hw, hvk⟩ := h3 ho hl
    refine ⟨w, hw, ?_⟩
    have hsw : sl = ⟨false, some w⟩ := by
      obtain ⟨o, val⟩ := sl; simp only at hw ho; subst hw; subst ho; rfl
    have hx : m.st v = some ⟨false, some w⟩ := hsw ▸ hsl
    by_cases hnint : E.ty = .int
    · rw [hnint] at hvk ⊢
      obtain ⟨n, rfl⟩ := valOK_int.mp hvk
      exact .int
    refine hvk.sweep hR hu (Kept.borrowed hR hx fun k hs => (hsr hl w hsw k hs).reached hR) fun dep hd => ?_
    refine hroot hl hnint dep ?_
    simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]; exact hd

/-- An armed slot's views stay valid, given that the roots of what it holds
    are kept by counted shares. -/
theorem ArmOK.sweep (hu : StaticUniq m.blk) {v : Var} {E : Entry} {sl : Slot} (hsl : m.st v = some sl)
    (hown : sl.own = E.mode.ownSlot) (h : ArmOK m E sl)
    (hroot : E.dbind = true → E.mode.ownSlot = true → E.ty ≠ .int →
      ∀ dep ∈ E.vdeps, dep.kind.isName = false → RootSK m dep.root) :
    ArmOK (m.sweepR R) E sl := by
  intro hdb hos T hT
  obtain ⟨h1, h2⟩ := h hdb hos T hT
  have hx : m.st v = some ⟨true, some T⟩ := by
    obtain ⟨o, val⟩ := sl; simp only at hT hown; subst hT; rw [hown, hos] at hsl; exact hsl
  refine ⟨h1, h2.sweep hR hu (Kept.slot hR hx) fun hn dep hd hnm => hroot hdb hos hn dep ?_ hnm⟩
  simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append]; exact hd

/-- **The sweep keeps the memory invariant**: an owned slot's value is a
    root; a live borrowed one's shares are reached through counted shares
    and its views are roots; and every dependency the invariant holds valid
    is rooted where counted shares keep what it reaches (`MInv.rootSK`). -/
theorem MInv.sweepR {Γ : Ctx} (hi : MInv m Γ) : MInv (m.sweepR R) Γ where
  dom := hi.dom
  slot v E hv := by
    obtain ⟨sl, hsl, hok, hs⟩ := hi.slot v E hv
    refine ⟨sl, hsl, hok, hs.sweep hR hi.heap.staticUniq hsl (fun hl hn dep hd => ?_)
      fun hl w hw k hk => hi.borrow_sreached hv hl (hw ▸ hsl) hk⟩
    obtain ⟨Ed, hEd, hrd⟩ := hi.wf.live v E hv hl (Or.inl hn) dep.root (List.mem_map_of_mem hd)
    exact hi.rootSK dep.root hEd hrd
  heap := hi.heap.sweepR
  nvSt := hi.nvSt
  noInout := hi.noInout
  noRegion := hi.noRegion
  noDyn := hi.noDyn
  wf := hi.wf
  noSelf := hi.noSelf
  rootbLive := hi.rootbLive
  rootbLt := hi.rootbLt
  names := hi.names
  fresh := hi.fresh
  held := hi.held
  pkgs := hi.pkgs
  noPkg := hi.noPkg
  armed v E sl hE hsl := by
    have hsl : m.st v = some sl := hsl
    obtain ⟨sl', hsl', _, hs⟩ := hi.slot v E hE
    rw [hsl] at hsl'; cases hsl'
    refine (hi.armed v E sl hE hsl).sweep hR hi.heap.staticUniq hsl (hs.1 (hi.noDyn v E hE)) fun hdb hos hn dep hd hnm => ?_
    obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor v E hE hdb hos (Or.inl hn) dep hd hnm
    exact hi.rootSK dep.root hEr hro
  shares v E sl T hE hsl hown hT := by
    have hx : m.st v = some ⟨true, some T⟩ := by
      obtain ⟨o, val⟩ := sl; simp only at hT hown; subst hT hown; exact hsl
    exact (hi.shares v E sl T hE hsl hown hT).sweep (Kept.slot hR hx)
  blocks k bl hk := by
    obtain ⟨hk0, hr⟩ := Mem.sweepR_blk.mp hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk0
    -- A3.2's second cut: a payload, a lock's too, keeps what it holds alive
    have hkp : ∀ p, bl.pay = some p → Kept R m p := fun p hp => by
      have := Kept.pay hr hk0
      rwa [Blk.keeps, hp, Option.getD_some] at this
    refine ⟨h1, ?_, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.sweep (hkp p hp)⟩, h4⟩
    rcases h2 with h2 | ⟨ha, hf, hd, hps⟩
    · exact Or.inl h2
    · exact Or.inr ⟨ha, hf, hd, fun p hp => (hps p hp).sweep (hkp p hp)⟩
  pkgFree x E o v hx hl hs i hn := (hi.pkgFree x E o v hx hl hs i (hn.ofSt rfl)).of_st rfl
  selfOwn := hi.selfOwn

end

theorem MInv.sweep {m : Mem} {Γ : Ctx} (hi : MInv m Γ) : MInv m.sweep Γ := hi.sweepR fun _ h => h

/-! ### A3.2's second cut: the same over the blocks as their holders see them

A store whose blocks are another's as their holders see them (`rdBlk`: a
lock's payload left out) has the same roots, nodes and counted-share
reach, so what is kept by counted shares in one is in the other. -/

section
variable {m m' : Mem} (hst : m'.st = m.st) (hb : m'.blk = rdBlk m.blk)
include hst hb

theorem RootNode.of_rdBlk {r : Var} {n : Val} (h : RootNode m' r n) : RootNode m r n := by
  have back : ∀ {k bl}, m'.blk k = some bl → ∃ bl0, m.blk k = some bl0 ∧ bl.kind = bl0.kind ∧ bl.rd = bl0.rd :=
    fun hk => by
      rw [hb] at hk
      obtain ⟨bl0, hk0, rfl⟩ := rdBlk_some.mp hk
      exact ⟨bl0, hk0, Blk.rdOnly_kind bl0, Blk.rdOnly_rd bl0⟩
  rcases h with ⟨T, hT, ht⟩ | ⟨v, c, hv, ht, hn⟩ | ⟨v, d, o, l, hv, ht, hn⟩ | ⟨v, k, q, hv, ht, he⟩ |
    ⟨v, k, hv, ht, he⟩
  · exact Or.inl ⟨T, hst ▸ hT, ht⟩
  · refine Or.inr (Or.inl ⟨v, c, hst ▸ hv, ht, ?_⟩)
    rcases hn with ⟨x, T, hT, hs, hn⟩ | ⟨k, bl, hk, hs, hn⟩
    · exact Or.inl ⟨x, T, hst ▸ hT, hs, hn⟩
    · obtain ⟨bl0, hk0, _, hrd⟩ := back hk
      exact Or.inr ⟨k, bl0, hk0, hrd ▸ hs, hn⟩
  · refine Or.inr (Or.inr (Or.inl ⟨v, d, o, l, hst ▸ hv, ht, ?_⟩))
    rcases hn with ⟨x, T, hT, hs, hn⟩ | ⟨k, bl, hk, hs, ty, c, es, he, hks⟩
    · exact Or.inl ⟨x, T, hst ▸ hT, hs, hn⟩
    · obtain ⟨bl0, hk0, hkd, hrd⟩ := back hk
      exact Or.inr ⟨k, bl0, hk0, hrd ▸ hs, ty, c, es, he, hkd ▸ hks⟩
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨v, k, q, hst ▸ hv, ht, he⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨v, k, hst ▸ hv, ht, he⟩)))

theorem SReached.to_rdBlk {k : Nat} (h : SReached m k) : SReached m' k := by
  induction h with
  | root hx hs => exact .root (hst ▸ hx) hs
  | @pay _ _ bl _ hk hs ih =>
    refine .pay ih (bl := bl.rdOnly) (by rw [hb]; exact rdBlk_some.mpr ⟨bl, hk, rfl⟩) ?_
    rw [Blk.rdOnly_rd]; exact hs

theorem SLoc.to_rdBlk {n : Val} (h : SLoc m n) : SLoc m' n := by
  rcases h with ⟨x, T, hx, h⟩ | ⟨k, bl, hk, h, hr | ⟨hks, hns, x, sl, w, d, o, l, hx, hw, hs, hd⟩⟩
  · exact .inl ⟨x, T, hst ▸ hx, h⟩
  · exact .inr ⟨k, bl.rdOnly, by rw [hb]; exact rdBlk_some.mpr ⟨bl, hk, rfl⟩, by rw [Blk.rdOnly_rd]; exact h,
      .inl (hr.to_rdBlk hst hb)⟩
  · refine .inr ⟨k, bl.rdOnly, by rw [hb]; exact rdBlk_some.mpr ⟨bl, hk, rfl⟩, by rw [Blk.rdOnly_rd]; exact h,
      .inr ⟨by rw [Blk.rdOnly_kind]; exact hks, hns, x, sl, w, d, o, l, hst ▸ hx, hw, hs, ?_⟩⟩
    rw [Blk.rdOnly_rd]; exact hd

theorem RootSK.to_rdBlk {r : Var} (h : RootSK m r) : RootSK m' r := fun n0 h0 => by
  obtain ⟨h1, h2⟩ := h n0 (h0.of_rdBlk hst hb)
  exact ⟨fun k hs => (h1 k hs).to_rdBlk hst hb, fun t c d es hs => (h2 t c d es hs).to_rdBlk hst hb⟩

end



/-- **The sweep keeps `Covers`**: it frees exactly the unreached payloads,
    and keeps the reached ones. -/
theorem Covers.sweepR {R : Val → Prop} {m : Mem} (hc : Covers m) : Covers (m.sweepR R) := by
  intro i hi
  obtain ⟨ha, hnu⟩ := Mem.sweepR_alloc.mp hi
  rcases hc i ha with ⟨x, T, hT, hiT⟩ | ⟨k, bl, hk, hik⟩
  · exact Or.inl ⟨x, T, hT, hiT⟩
  · exact Or.inr ⟨k, bl, Mem.sweepR_blk.mpr ⟨hk, Classical.byContradiction fun hr => hnu ⟨k, bl, hk, hr, hik⟩⟩,
      hik⟩

theorem Covers.sweep {m : Mem} (hc : Covers m) : Covers m.sweep := hc.sweepR

/-- When no slot holds a value, nothing is reached: the sweep removes every
    block. -/
theorem Mem.sweep_empty {m : Mem} (h : ∀ x o v, m.st x ≠ some ⟨o, some v⟩) (k : Nat) :
    m.sweep.blk k = none := by
  have hnr : ∀ k, ¬ Reached m.vals m.blk k := by
    intro k hr
    induction hr with
    | root hv _ =>
      obtain ⟨x, sl, hx, hro⟩ := hv
      rcases hro with rfl | ⟨w, _, _, _, rfl, _, _⟩
      · exact h x _ _ hx
      · exact h x _ _ hx
    | pay _ _ _ ih => exact ih
  cases hk : m.sweep.blk k with
  | none => rfl
  | some bl => exact absurd (Mem.sweep_blk.mp hk).2 (hnr k)

/-- Reachability from other roots, when every root that refers to a block
    is one of them. -/
theorem Reached.of_roots {R R' : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Reached R B k)
    (hR : ∀ v, R v → ∀ k', Refers B v k' → R' v) : Reached R' B k := by
  induction h with
  | root hv hr => exact .root (hR _ hv _ hr) hr
  | pay _ hk hr ih => exact .pay ih hk hr

/-- AGORA-1158: ... or when every root that refers to a block is part of
    one of them. -/
theorem Reached.of_rootsSub {R R' : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Reached R B k)
    (hR : ∀ v, R v → ∃ v', R' v' ∧ Sub v v') : Reached R' B k := by
  induction h with
  | root hv hr => obtain ⟨v', h', hs⟩ := hR _ hv; exact .root h' (hr.sub hs)
  | pay _ hk hr ih => exact .pay ih hk hr

/-- What a `recover` frame's store reached outside the frame, the store
    reaches: its slots there are the frame's store's, and every block on the
    way is kept (`CatchOK`). -/
theorem Reached.catch {m m0 : Mem} {x : Var} {sp : List Var}
    (hst : ∀ v, v ∉ sp → v ≠ x → m.st v = m0.st v)
    (hb : ∀ k bl, m0.blk k = some bl → Reached (OutVals m0 x sp) (rdBlk m0.blk) k →
      ∃ bl', m.blk k = some bl' ∧ BlkKeep bl bl')
    {k : Nat} (h : Reached (OutVals m0 x sp) (rdBlk m0.blk) k) : Reached m.vals (rdBlk m.blk) k := by
  have hrefers : ∀ {v k}, Reached (OutVals m0 x sp) (rdBlk m0.blk) k → Refers (rdBlk m0.blk) v k →
      Refers (rdBlk m.blk) v k := by
    intro v k hk hr
    rcases Refers.rdBlk_iff.mp hr with h | ⟨bl, hbl, hs, h⟩
    · exact Or.inl h
    · obtain ⟨bl', h1, h2⟩ := hb k bl hbl hk
      exact Refers.rdBlk_iff.mpr (Or.inr ⟨bl', h1, h2.2.1.trans hs, by rw [h2.rd]; exact h⟩)
  induction h with
  | root hv hr =>
    obtain ⟨y, sl, hy, hyx, h0, hro⟩ := hv
    exact .root ⟨y, sl, by rw [hst y hy hyx]; exact h0, hro⟩ (hrefers (.root ⟨y, sl, hy, hyx, h0, hro⟩ hr) hr)
  | pay hr' hk hr ih =>
    obtain ⟨bl0, hk0, rfl⟩ := rdBlk_some.mp hk
    obtain ⟨bl', h1, h2⟩ := hb _ _ hk0 hr'
    refine .pay ih (rdBlk_some.mpr ⟨bl', h1, rfl⟩) ?_
    rw [h2.rdOnly]
    exact hrefers (.pay hr' hk hr) hr

/-- The sweep keeps what a `recover` frame returns to. -/
theorem CatchOK.sweepR {R : Val → Prop} {m : Mem} (hR : ∀ v, m.vals v → R v) :
    ∀ {s : Stmt}, CatchOK m s → CatchOK (m.sweepR R) s
  | .seq a _, h => CatchOK.sweepR hR (s := a) h
  | .scope _ k, h => CatchOK.sweepR hR (s := k) h
  | .scopeD _ _ k, h => CatchOK.sweepR hR (s := k) h
  | .rbind _ k, h => CatchOK.sweepR hR (s := k) h
  | .frozen _ _ k, h => CatchOK.sweepR hR (s := k) h
  | .catchR x m0 k, h => by
    obtain ⟨h1, h2, h3, h4, h5⟩ := h
    exact ⟨h1, h2, h3, fun k' bl hk hr => by
        obtain ⟨bl', hk', hkp⟩ := h4 k' bl hk hr
        exact ⟨bl', Mem.sweepR_blk.mpr ⟨hk', (Reached.catch h1 h4 hr).of_rdBlk.roots hR⟩, hkp⟩,
      CatchOK.sweepR hR (s := k) h5⟩
  | .skip, _ => trivial
  | .letv .., _ => trivial
  | .letcall .., _ => trivial
  | .assign .., _ => trivial
  | .ite .., _ => trivial
  | .while .., _ => trivial
  | .push .., _ => trivial
  | .free .., _ => trivial
  | .panic, _ => trivial
  | .letrec .., _ => trivial
  | .unpair .., _ => trivial
  | .callc .., _ => trivial
  | .letd .., _ => trivial
  | .edit .., _ => trivial
  | .withLock .., _ => trivial
  | .scopeL _ _ _ k, h => CatchOK.sweepR hR (s := k) h
  | .insert .., _ => trivial
  | .withElem .., _ => trivial
  | .callcE .., _ => trivial
  | .block k, h => CatchOK.sweepR hR (s := k) h
  | .give _ _ _ k, h => CatchOK.sweepR hR (s := k) h
  | .exit .., _ => trivial
  | .loop .., _ => trivial
  | .takeB .., _ => trivial

/-- **The sweep keeps the invariant** of a running configuration, from any
    roots that include the store's slots. -/
theorem Inv.sweepR {R : Val → Prop} {m : Mem} (hR : ∀ v, m.vals v → R v) {Γ : Ctx} {F : List Var}
    {s : Stmt} (hi : Inv m Γ F s) : Inv (m.sweepR R) Γ F s :=
  { toMInv := hi.toMInv.sweepR hR
    nvS := hi.nvS
    nvF := hi.nvF
    anch := hi.anch
    spineNd := hi.spineNd
    spineDom := hi.spineDom
    catchOK := hi.catchOK.sweepR hR
    cover := hi.cover.sweepR
    pinOut := hi.pinOut
    pinIn := hi.pinIn
    dtorOut := hi.dtorOut
    dtorIn := hi.dtorIn }

theorem Inv.sweep {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s) : Inv m.sweep Γ F s :=
  hi.sweepR fun _ h => h

/-- The packages in memory are the slots' and the blocks', which the sweep
    keeps (A3.5b: it only removes blocks). -/
theorem MemCodes.sweepR {P : Prog} {R : Val → Prop} {m : Mem} (h : MemCodes P m) : MemCodes P (m.sweepR R) :=
  ⟨h.1, fun k bl fs te ms e cs hk hs => h.2.1 k bl fs te ms e cs (Mem.sweepR_blk.mp hk).1 hs,
    fun k bl hk => h.2.2 k bl (Mem.sweepR_blk.mp hk).1⟩

theorem MemCodes.sweep {P : Prog} {m : Mem} (h : MemCodes P m) : MemCodes P m.sweep := h.sweepR

end A2
