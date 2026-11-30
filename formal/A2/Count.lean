module

public import A2.Rhs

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

end A2
