module

public import A2.Rhs
public import A2.ShareKept
public import A2.SweepD

@[expose] public section

/-! A2 — the count of a block's shares (AGORA-1077, item 1).

The runtime keeps a count in each counted block (`Arc`, a lock, a library
handle's cell); A2 keeps none: its sweep collects by reachability
(`Mem.sweepD`).  This file defines the number the runtime's count stands
for, from the store: the shares of block `k` that the store holds where a
count is kept for them, in an owned slot's tree (live or not: a slot that
owns releases its value at its scope's end) and in a block's payload.  A
lent share in a borrowed slot is not counted, as the runtime's borrow does
not count.

`MInv.count_blk` is the half of "a block is in the store exactly when its
count is above zero" that the invariant gives directly: a counted share
names a block of the store.  The other half, that a block in the swept
store has a counted share, needs the sweep to follow owned shares only
(AGORA-1077: the sweep's roots include dead borrows today). -/

namespace A2

mutual
/-- The shares of block `k` that `v` holds, each once (`arc`, lock and
    cell shares).  A share is a leaf: an `arc` share's payload copy is the
    block's, not the share's holder's, as `Sub` does not enter it. -/
def Val.nshare (k : Nat) : Val → Nat
  | .int _ => 0
  | .node _ _ _ es => Val.nshareL k es
  | .href _ => 0
  | .view _ _ _ => 0
  | .pair a b => Val.nshare k a + Val.nshare k b
  | .inl a => Val.nshare k a
  | .inr a => Val.nshare k a
  | .pkg _ _ _ e _ => Val.nshare k e
  | .arc j _ => if j = k then 1 else 0
  | .lk j => if j = k then 1 else 0
  | .cell j => if j = k then 1 else 0

def Val.nshareL (k : Nat) : List Val → Nat
  | [] => 0
  | e :: es => Val.nshare k e + Val.nshareL k es
end

mutual
/-- A value whose count of `k`'s shares is above zero holds one. -/
theorem Val.shareIn_of_nshare {k : Nat} : ∀ (v : Val), 0 < v.nshare k → ShareIn k v
  | .int _, h => by simp [Val.nshare] at h
  | .node _ _ _ es, h => by
    simp only [Val.nshare] at h
    obtain ⟨e, he, hs⟩ := Val.shareIn_of_nshareL es h
    rcases hs with ⟨p, hp⟩ | hc
    · exact Or.inl ⟨p, Sub.child he hp⟩
    · exact Or.inr (Sub.child he hc)
  | .href _, h => by simp [Val.nshare] at h
  | .view _ _ _, h => by simp [Val.nshare] at h
  | .pair a b, h => by
    simp only [Val.nshare] at h
    by_cases ha : 0 < a.nshare k
    · rcases Val.shareIn_of_nshare a ha with ⟨p, hp⟩ | hc
      · exact Or.inl ⟨p, Sub.fst hp⟩
      · exact Or.inr (Sub.fst hc)
    · have hb : 0 < b.nshare k := by omega
      rcases Val.shareIn_of_nshare b hb with ⟨p, hp⟩ | hc
      · exact Or.inl ⟨p, Sub.snd hp⟩
      · exact Or.inr (Sub.snd hc)
  | .inl a, h => by
    simp only [Val.nshare] at h
    rcases Val.shareIn_of_nshare a h with ⟨p, hp⟩ | hc
    · exact Or.inl ⟨p, Sub.inl hp⟩
    · exact Or.inr (Sub.inl hc)
  | .inr a, h => by
    simp only [Val.nshare] at h
    rcases Val.shareIn_of_nshare a h with ⟨p, hp⟩ | hc
    · exact Or.inl ⟨p, Sub.inr hp⟩
    · exact Or.inr (Sub.inr hc)
  | .pkg _ _ _ e _, h => by
    simp only [Val.nshare] at h
    rcases Val.shareIn_of_nshare e h with ⟨p, hp⟩ | hc
    · exact Or.inl ⟨p, Sub.pkg hp⟩
    · exact Or.inr (Sub.pkg hc)
  | .arc j q, h => by
    simp only [Val.nshare] at h
    split at h
    · subst j; exact Or.inl ⟨some q, Sub.refl _⟩
    · simp at h
  | .lk j, h => by
    simp only [Val.nshare] at h
    split at h
    · subst j; exact Or.inl ⟨none, Sub.refl _⟩
    · simp at h
  | .cell j, h => by
    simp only [Val.nshare] at h
    split at h
    · subst j; exact Or.inr (Sub.refl _)
    · simp at h

theorem Val.shareIn_of_nshareL {k : Nat} : ∀ (es : List Val), 0 < Val.nshareL k es →
    ∃ e ∈ es, ShareIn k e
  | [], h => by simp [Val.nshareL] at h
  | e :: es, h => by
    simp only [Val.nshareL] at h
    by_cases he : 0 < e.nshare k
    · exact ⟨e, List.mem_cons_self .., Val.shareIn_of_nshare e he⟩
    · have h0 : e.nshare k = 0 := Nat.eq_zero_of_not_pos he
      rw [h0, Nat.zero_add] at h
      obtain ⟨e', he', hs⟩ := Val.shareIn_of_nshareL es h
      exact ⟨e', List.mem_cons_of_mem _ he', hs⟩
end

/-- The shares of block `k` an owned slot counts: its tree's, if it has one. -/
def Slot.nshare (k : Nat) : Option Slot → Nat
  | some ⟨true, some T⟩ => T.nshare k
  | _ => 0

/-- The shares of block `k` a block's payload counts. -/
def Blk.nshare (k : Nat) : Option Blk → Nat
  | some bl => (bl.pay.map (Val.nshare k)).getD 0
  | none => 0

/-- **The count of block `k`**: the shares the store counts, in the owned
    slots (every slot is below `nv`, `MInv.nvSt`) and in the blocks' payloads
    (every block is below `nid`, `HeapOK.bkey`). -/
def Mem.count (m : Mem) (k : Nat) : Nat :=
  ((List.range m.nv).map fun x => Slot.nshare k (m.st x)).sum +
    ((List.range m.nid).map fun j => Blk.nshare k (m.blk j)).sum

theorem exists_pos_of_sum_pos : ∀ (l : List Nat), 0 < l.sum → ∃ a ∈ l, 0 < a
  | [], h => by simp at h
  | a :: l, h => by
    by_cases ha : 0 < a
    · exact ⟨a, List.mem_cons_self .., ha⟩
    · simp only [List.sum_cons] at h
      obtain ⟨b, hb, hpos⟩ := exists_pos_of_sum_pos l (by omega)
      exact ⟨b, List.mem_cons_of_mem _ hb, hpos⟩

/-- A count above zero is a share the store counts: in an owned slot's tree
    or in a block's payload. -/
theorem Mem.counted_of_count {m : Mem} {k : Nat} (h : 0 < m.count k) :
    (∃ x T, m.st x = some ⟨true, some T⟩ ∧ ShareIn k T) ∨
      (∃ k' bl p, m.blk k' = some bl ∧ bl.pay = some p ∧ ShareIn k p) := by
  unfold Mem.count at h
  by_cases hs : 0 < ((List.range m.nv).map fun x => Slot.nshare k (m.st x)).sum
  · obtain ⟨a, ha, hpos⟩ := exists_pos_of_sum_pos _ hs
    obtain ⟨x, _, rfl⟩ := List.mem_map.mp ha
    left
    match hx : m.st x, hpos with
    | some ⟨true, some T⟩, hpos =>
      exact ⟨x, T, hx, Val.shareIn_of_nshare T hpos⟩
    | some ⟨true, none⟩, hpos => simp [Slot.nshare] at hpos
    | some ⟨false, _⟩, hpos => simp [Slot.nshare] at hpos
    | none, hpos => simp [Slot.nshare] at hpos
  · have hb : 0 < ((List.range m.nid).map fun j => Blk.nshare k (m.blk j)).sum := by omega
    obtain ⟨a, ha, hpos⟩ := exists_pos_of_sum_pos _ hb
    obtain ⟨j, _, rfl⟩ := List.mem_map.mp ha
    right
    match hj : m.blk j, hpos with
    | some bl, hpos =>
      simp only [Blk.nshare] at hpos
      match hp : bl.pay, hpos with
      | some p, hpos =>
        exact ⟨j, bl, p, hj, hp, Val.shareIn_of_nshare p hpos⟩
      | none, hpos => simp at hpos
    | none, hpos => simp [Blk.nshare] at hpos

/-- **A block whose count is above zero is in the store** (AGORA-1077,
    item 1, the invariant's half): every share the store counts names a block
    of the store (`MInv.counted_blk`). -/
theorem MInv.count_blk {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} (h : 0 < m.count k) :
    ∃ bl, m.blk k = some bl :=
  hi.counted_blk (Mem.counted_of_count h)

/-! ### AGORA-1077: a block reached through counted shares has a count above zero

The other half of the item reduces to one invariant (`formal/A2/COUNT_DESIGN.md`):
every block the sweep keeps is reached through counted shares from an owned
slot (`SReached`), or is `dead` awaiting its reap, or is a `static` literal's.
Given that, `MInv.count_iff` is the item's statement. AGORA-1158 (S3) proves
it of every swept store with no premise (`MInv.sweep_count_iff`,
`MInv.sweepD_count_iff`, below). -/

theorem Val.nshare_le_L {k : Nat} : ∀ {es : List Val} {e : Val}, e ∈ es → e.nshare k ≤ Val.nshareL k es
  | _ :: es, _, .head _ => by simp only [Val.nshareL]; omega
  | _ :: es, _, .tail _ h => by
    simp only [Val.nshareL]; have := Val.nshare_le_L (k := k) h; omega

/-- What holds a counted share counts it. -/
theorem Val.nshare_mono {k : Nat} {w v : Val} (hs : Sub w v) (h : 0 < w.nshare k) : 0 < v.nshare k := by
  induction hs with
  | refl => exact h
  | child he _ ih => simp only [Val.nshare]; exact Nat.lt_of_lt_of_le ih (Val.nshare_le_L he)
  | fst _ ih => simp only [Val.nshare]; omega
  | snd _ ih => simp only [Val.nshare]; omega
  | inl _ ih => simp only [Val.nshare]; exact ih
  | inr _ ih => simp only [Val.nshare]; exact ih
  | pkg _ ih => simp only [Val.nshare]; exact ih

/-- A value that holds a share of `k` counts it: the converse of
    `Val.shareIn_of_nshare`. -/
theorem Val.nshare_pos {k : Nat} {v : Val} (h : ShareIn k v) : 0 < v.nshare k := by
  rcases h with ⟨p, hp⟩ | hc
  · exact Val.nshare_mono hp (by cases p <;> simp [Val.share, Val.nshare])
  · exact Val.nshare_mono hc (by simp [Val.nshare])

theorem sum_pos_of_mem : ∀ {l : List Nat} {a : Nat}, a ∈ l → 0 < a → 0 < l.sum
  | _ :: _, _, .head _, h => by simp only [List.sum_cons]; omega
  | _ :: _, _, .tail _ hm, h => by simp only [List.sum_cons]; have := sum_pos_of_mem hm h; omega


/-- What the store counts: a share in an owned slot's tree, or in a block's
    payload, has the count above zero (`Mem.counted_of_count`'s converse). -/
theorem MInv.count_pos_of {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat}
    (h : (∃ x T, m.st x = some ⟨true, some T⟩ ∧ ShareIn k T) ∨
      (∃ k' bl p, m.blk k' = some bl ∧ bl.pay = some p ∧ ShareIn k p)) : 0 < m.count k := by
  unfold Mem.count
  rcases h with ⟨x, T, hx, hs⟩ | ⟨k', bl, p, hk, hp, hs⟩
  · have hlt : x < m.nv := hi.nvSt x (by rw [hx]; rfl)
    have : 0 < ((List.range m.nv).map fun x => Slot.nshare k (m.st x)).sum :=
      sum_pos_of_mem (List.mem_map.mpr ⟨x, List.mem_range.mpr hlt, rfl⟩)
        (by rw [hx]; exact Val.nshare_pos hs)
    omega
  · have hlt : k' < m.nid := hi.heap.bkey k' bl hk
    have : 0 < ((List.range m.nid).map fun j => Blk.nshare k (m.blk j)).sum :=
      sum_pos_of_mem (List.mem_map.mpr ⟨k', List.mem_range.mpr hlt, rfl⟩)
        (by rw [hk]; simp only [Blk.nshare, hp, Option.map_some, Option.getD_some]; exact Val.nshare_pos hs)
    omega

/-- **A block reached through counted shares has a count above zero**: the
    last share on the way is in an owned slot's tree or in a block's
    payload, both of which `Mem.count` counts. -/
theorem MInv.count_pos {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} (h : SReached m k) : 0 < m.count k := by
  cases h with
  | @root x T _ hx hs => exact hi.count_pos_of (.inl ⟨x, T, hx, hs⟩)
  | @pay _ k' bl _ hk hrd =>
    obtain ⟨p, hp, hs⟩ := ShareIn.rd_pay hrd
    exact hi.count_pos_of (.inr ⟨k', bl, p, hk, hp, hs⟩)

/-- **AGORA-1077, item 1, given the share-reach invariant**: where every block
    of the store is reached through counted shares, or is `dead`, or is a
    `static` literal's, a block is in the store exactly when its count is
    above zero or it is one of those. -/
theorem MInv.count_iff {m : Mem} {Γ : Ctx} (hi : MInv m Γ)
    (hsr : ∀ k bl, m.blk k = some bl → SReached m k ∨ bl.kind = .dead ∨ bl.kind = .static) (k : Nat) :
    (∃ bl, m.blk k = some bl) ↔
      0 < m.count k ∨ ∃ bl, m.blk k = some bl ∧ (bl.kind = .dead ∨ bl.kind = .static) := by
  constructor
  · rintro ⟨bl, hk⟩
    rcases hsr k bl hk with h | h
    · exact .inl (hi.count_pos h)
    · exact .inr ⟨bl, hk, h⟩
  · rintro (h | ⟨bl, hk, _⟩)
    · exact hi.count_blk h
    · exact ⟨bl, hk⟩

/-! ### AGORA-1158 (S3): the swept store holds what the counts hold

The sweep's edges are shares and (AGORA-980) views of a literal's text
(`Refers`), and its roots are owned slots' values, the views borrowed slots
hold, and (`Mem.sweepD`) the payloads of `dead` and orphaned blocks, which
stay in the store.  So the last edge into a block the sweep keeps is a share
the store counts, or the block is a `static` literal's: in the swept store a
block is present exactly when its count is above zero, or it is `dead` or
`static`.  No premise is left (`MInv.sweep_count_iff`,
`MInv.sweepD_count_iff`). -/

theorem Sub.view_eq {n : Val} {d o l : Nat} (h : Sub n (.view d o l)) : n = .view d o l := by
  cases h; rfl

theorem ShareIn.not_view {k d o l : Nat} : ¬ ShareIn k (.view d o l) := fun h => by
  rcases h with ⟨p, hp⟩ | hp
  · have := hp.view_eq; cases p <;> cases this
  · cases hp.view_eq

/-- **What a sweep's chain reaches is held by a share, or is a literal's**:
    in a root, in a block's payload, or the block is `static`. -/
theorem Reached.held {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Reached R B k) :
    (∃ v, R v ∧ ShareIn k v) ∨ (∃ k' bl p, B k' = some bl ∧ bl.pay = some p ∧ ShareIn k p) ∨
      ∃ bl, B k = some bl ∧ bl.kind = .static := by
  cases h with
  | @root v _ hv hr =>
    rcases hr with hs | ⟨bl, hk, hst, _⟩
    · exact .inl ⟨v, hv, hs⟩
    · exact .inr (.inr ⟨bl, hk, hst⟩)
  | @pay _ k' bl _ hk hr =>
    rcases hr with hs | ⟨bl', hk', hst, _⟩
    · cases hp : bl.pay with
      | none =>
        simp only [Blk.keeps, hp, Option.getD_none] at hs
        exact absurd hs ShareIn.not_int
      | some p =>
        exact .inr (.inl ⟨k', bl, p, hk, hp, by simpa only [Blk.keeps, hp, Option.getD_some] using hs⟩)
    · exact .inr (.inr ⟨bl', hk', hst⟩)

/-- A block reached from roots that are slots' roots or blocks' payloads has
    its count above zero, or is a literal's. -/
theorem MInv.reached_count {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {R : Val → Prop}
    (hR : ∀ v, R v → m.vals v ∨ ∃ k' bl, m.blk k' = some bl ∧ bl.pay = some v) {k : Nat}
    (h : Reached R m.blk k) : 0 < m.count k ∨ ∃ bl, m.blk k = some bl ∧ bl.kind = .static := by
  rcases h.held with ⟨v, hv, hs⟩ | h | h
  · rcases hR v hv with ⟨x, sl, hx, hro⟩ | ⟨k', bl, hk, hp⟩
    · rcases hro with rfl | ⟨w, d, o, l, rfl, rfl, _⟩
      · exact .inl (hi.count_pos_of (.inl ⟨x, v, hx, hs⟩))
      · exact absurd hs ShareIn.not_view
    · exact .inl (hi.count_pos_of (.inr ⟨k', bl, v, hk, hp, hs⟩))
  · exact .inl (hi.count_pos_of (.inr h))
  · exact .inr h

/-- **AGORA-1158 (S3), A2's sweep: a block is in the swept store exactly when
    its count is above zero, or it is a `static` literal's.** -/
theorem MInv.sweep_count_iff {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (k : Nat) :
    (∃ bl, m.sweep.blk k = some bl) ↔
      0 < m.sweep.count k ∨ ∃ bl, m.sweep.blk k = some bl ∧ bl.kind = .static := by
  have hs := hi.sweep
  constructor
  · rintro ⟨bl, hk⟩
    have hr : Reached m.vals m.blk k := (sweepBlk_some.mp hk).2
    exact hs.reached_count (fun v h => .inl h) hr.sweep
  · rintro (h | ⟨bl, hk, _⟩)
    · exact hs.count_blk h
    · exact ⟨bl, hk⟩

/-- A block the marking sweep reaches or pins it keeps, its payload as it was. -/
theorem sweepBlkD_pay {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} {bl : Blk} (hk : B k = some bl)
    (h : Reached (RootsD R B) B k ∨ Pinned R B k) : ∃ bl', sweepBlkD R B k = some bl' ∧ bl'.pay = bl.pay := by
  unfold sweepBlkD
  split
  · exact ⟨bl, hk, rfl⟩
  · next hr =>
    rw [ite_eq_left (h.resolve_left hr), hk]
    exact ⟨bl.mark, rfl, rfl⟩

/-- **AGORA-1158 (S3), the marking sweep: a block is in the swept store
    exactly when its count is above zero, or it is `dead` (an orphan
    awaiting its destructor, whose payload the count still counts) or a
    `static` literal's.** -/
theorem MInv.sweepD_count_iff {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (k : Nat) :
    (∃ bl, m.sweepD.blk k = some bl) ↔
      0 < m.sweepD.count k ∨ ∃ bl, m.sweepD.blk k = some bl ∧ (bl.kind = .dead ∨ bl.kind = .static) := by
  have hs := hi.sweepD
  constructor
  · rintro ⟨bl, hk⟩
    rcases sweepBlkD_some hk with ⟨hk0, hr⟩ | ⟨bl0, _, _, _, rfl⟩
    · -- every root of the marking sweep is a slot's, or a payload it keeps
      have hR : ∀ v, RootsD m.vals m.blk v →
          m.sweepD.vals v ∨ ∃ k' bl, m.sweepD.blk k' = some bl ∧ bl.pay = some v := by
        rintro v ((hv | ⟨k0, n, f, u, hk0⟩) | ⟨k0, n, f, u, kd, htop, hk0⟩)
        · exact .inl hv
        · obtain ⟨bl', hk', hp⟩ := sweepBlkD_pay (R := m.vals) hk0 (by
            by_cases h : Reached (RootsD m.vals m.blk) m.blk k0
            · exact .inl h
            · exact .inr (.inr ⟨n, f, u, v, hk0⟩))
          exact .inr ⟨k0, bl', hk', hp⟩
        · obtain ⟨bl', hk', hp⟩ := sweepBlkD_pay (R := m.vals) hk0 (by
            by_cases h : Reached (RootsD m.vals m.blk) m.blk k0
            · exact .inl h
            · exact .inr (.inl htop))
          exact .inr ⟨k0, bl', hk', hp⟩
      rcases hs.reached_count hR (Reached.sweepBlkD (fun _ h => h) hr) with h | ⟨bl', hk', hst⟩
      · exact .inl h
      · exact .inr ⟨bl', hk', .inr hst⟩
    · exact .inr ⟨_, hk, .inl rfl⟩
  · rintro (h | ⟨bl, hk, _⟩)
    · exact hs.count_blk h
    · exact ⟨bl, hk⟩

end A2
