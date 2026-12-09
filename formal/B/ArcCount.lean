module

public import A2.Count
public import B.Arc

@[expose] public section

/-!
# B: `Arc`'s and `rcbox`'s counter is A2's count (AGORA-1077)

A2 counts a block's shares in a store (`A2.Mem.count`: in owned slots'
trees and in blocks' payloads), and since AGORA-1158 a block is in a swept
store exactly when that count is above zero, or it is `dead` or `static`
(`A2.MInv.sweepD_count_iff`). B's `Arc` and `rcbox` keep a counter word
per block, one for each handle the program holds (`B.ArcInv`, `B.RcInv`).
This file states the two over one number.

`A2.Mem.keys` lists the store's counted shares by block key, one entry per
share. Each key occurs `Mem.count` times in it (`Mem.count_keys`). So when
B's handles are those shares, read through an injective map `β` from A2's
keys to the model's blocks:
* B's counter word of `β k` is `m.count k` (`arcInv_count`, `rcInv_count`);
* the release `arcDrop_ok` / `rcRelease_ok` names as the last
  (`hs.count p = 1`) is the one at which A2's count goes from one to zero;
* in a swept store, a block that is neither `dead` nor `static` has its
  counter word above zero (`sweepD_arc_counter`).

That the runtime's handles are A2's counted shares is phase D's.
-/

namespace B

open A2

mutual
/-- The block keys of the shares `v` holds, one entry per share (as
    `A2.Val.nshare` counts them). -/
def valKeys : Val → List Nat
  | .int _ => []
  | .node _ _ _ es => valKeysL es
  | .href _ => []
  | .view _ _ _ => []
  | .pair a b => valKeys a ++ valKeys b
  | .inl a => valKeys a
  | .inr a => valKeys a
  | .pkg _ _ _ e _ => valKeys e
  | .arc j _ => [j]
  | .lk j => [j]
  | .cell j => [j]

def valKeysL : List Val → List Nat
  | [] => []
  | e :: es => valKeys e ++ valKeysL es
end

mutual
theorem count_valKeys (k : Nat) : ∀ v : Val, (valKeys v).count k = v.nshare k
  | .int _ => by simp [valKeys, Val.nshare]
  | .node _ _ _ es => by simp only [valKeys, Val.nshare]; exact count_valKeysL k es
  | .href _ => by simp [valKeys, Val.nshare]
  | .view _ _ _ => by simp [valKeys, Val.nshare]
  | .pair a b => by
    simp only [valKeys, Val.nshare, List.count_append, count_valKeys k a, count_valKeys k b]
  | .inl a => by simp only [valKeys, Val.nshare]; exact count_valKeys k a
  | .inr a => by simp only [valKeys, Val.nshare]; exact count_valKeys k a
  | .pkg _ _ _ e _ => by simp only [valKeys, Val.nshare]; exact count_valKeys k e
  | .arc j _ => by by_cases h : j = k <;> simp [valKeys, Val.nshare, h, List.count_cons]
  | .lk j => by by_cases h : j = k <;> simp [valKeys, Val.nshare, h, List.count_cons]
  | .cell j => by by_cases h : j = k <;> simp [valKeys, Val.nshare, h, List.count_cons]

theorem count_valKeysL (k : Nat) : ∀ es : List Val, (valKeysL es).count k = Val.nshareL k es
  | [] => by simp [valKeysL, Val.nshareL]
  | e :: es => by
    simp only [valKeysL, Val.nshareL, List.count_append, count_valKeys k e, count_valKeysL k es]
end

/-- The keys of the shares an owned slot counts. -/
def slotKeys : Option Slot → List Nat
  | some ⟨true, some T⟩ => valKeys T
  | _ => []

/-- The keys of the shares a block's payload counts. -/
def blkKeys : Option Blk → List Nat
  | some bl => (bl.pay.map valKeys).getD []
  | none => []

theorem count_slotKeys (k : Nat) : ∀ o : Option Slot, (slotKeys o).count k = Slot.nshare k o
  | some ⟨true, some T⟩ => by simp only [slotKeys, Slot.nshare]; exact count_valKeys k T
  | some ⟨true, none⟩ => by simp [slotKeys, Slot.nshare]
  | some ⟨false, _⟩ => by simp [slotKeys, Slot.nshare]
  | none => by simp [slotKeys, Slot.nshare]

theorem count_blkKeys (k : Nat) : ∀ o : Option Blk, (blkKeys o).count k = Blk.nshare k o
  | some bl => by
    cases hp : bl.pay with
    | none => simp [blkKeys, Blk.nshare, hp]
    | some p => simp only [blkKeys, Blk.nshare, hp, Option.map_some, Option.getD_some]; exact count_valKeys k p
  | none => by simp [blkKeys, Blk.nshare]

theorem count_flatMap_sum {α : Type} (f : α → List Nat) (k : Nat) :
    ∀ l : List α, (l.flatMap f).count k = (l.map fun a => (f a).count k).sum
  | [] => by simp
  | a :: l => by simp only [List.flatMap_cons, List.count_append, List.map_cons, List.sum_cons,
      count_flatMap_sum f k l]

/-- **The store's counted shares, by block key**: those in the owned slots'
    trees and in the blocks' payloads, one entry per share. -/
def memKeys (m : Mem) : List Nat :=
  (List.range m.nv).flatMap (fun x => slotKeys (m.st x)) ++
    (List.range m.nid).flatMap (fun j => blkKeys (m.blk j))

/-- Each key occurs in `memKeys` as often as A2 counts its shares. -/
theorem count_memKeys (m : Mem) (k : Nat) : (memKeys m).count k = m.count k := by
  simp only [memKeys, Mem.count, List.count_append, count_flatMap_sum, count_slotKeys, count_blkKeys]

theorem count_map_inj {β : Nat → Nat} (hβ : Function.Injective β) (k : Nat) :
    ∀ l : List Nat, (l.map β).count (β k) = l.count k
  | [] => rfl
  | a :: l => by
    have ih := count_map_inj hβ k l
    by_cases h : a = k
    · subst h; simp [List.count_cons, ih]
    · have hne : β a ≠ β k := fun e => h (hβ e)
      simp [List.count_cons, ih, h, hne]

/-- Read through an injective map from A2's keys to the model's blocks, the
    handles on `β k` are as many as A2's count of `k`. -/
theorem count_map_memKeys {m : Mem} {β : Nat → Nat} (hβ : Function.Injective β) (k : Nat) :
    ((memKeys m).map β).count (β k) = m.count k := by
  rw [count_map_inj hβ, count_memKeys]

variable {V : Type}

/-- **B's `Arc` counter word is A2's count**: where the strong handles are
    the store's counted shares, the counter of `β k`'s block is `m.count k`,
    for every block the store counts. -/
theorem arcInv_count {h : Heap (RcCell V)} {ws : List Nat} {m : Mem} {β : Nat → Nat}
    (hβ : Function.Injective β) (hi : ArcInv h ((memKeys m).map β) ws) {k : Nat} (hk : 0 < m.count k) :
    h.cell (β k) 0 = some (.cnt (m.count k)) := by
  have hc := count_map_memKeys (m := m) hβ k
  have hmem : β k ∈ (memKeys m).map β := List.count_pos_iff.mp (by rw [hc]; exact hk)
  obtain ⟨_, _, h0, _⟩ := hi (β k) (.inl hmem)
  rw [h0, hc]

/-- **B's `rcbox` counter word is A2's count**, as for `Arc`. -/
theorem rcInv_count {h : Heap (RcCell V)} {m : Mem} {β : Nat → Nat}
    (hβ : Function.Injective β) (hi : RcInv h ((memKeys m).map β)) {k : Nat} (hk : 0 < m.count k) :
    h.cell (β k) 0 = some (.cnt (m.count k)) := by
  have hc := count_map_memKeys (m := m) hβ k
  have hmem : β k ∈ (memKeys m).map β := List.count_pos_iff.mp (by rw [hc]; exact hk)
  obtain ⟨_, _, h0, _⟩ := hi (β k) hmem
  rw [h0, hc]

/-- **The last release is the count's last share**: `arcDrop_ok` and
    `rcRelease_ok` hand the value out when `hs.count p = 1`; over the store's
    shares that is A2's count of `k` being one, the share whose drop takes
    it to zero. -/
theorem last_release_iff {m : Mem} {β : Nat → Nat} (hβ : Function.Injective β) (k : Nat) :
    ((memKeys m).map β).count (β k) = 1 ↔ m.count k = 1 := by
  rw [count_map_memKeys hβ]

/-- **In a swept store, B's counter is live for every counted block**: a
    block of the marking sweep's store that is neither `dead` nor `static`
    has its count above zero (`A2.MInv.sweepD_count_iff`), so, where B's
    strong handles are that store's counted shares, its `Arc` counter word
    is that count, above zero. -/
theorem sweepD_arc_counter {m : Mem} {Γ : Ctx} (hm : MInv m Γ) {h : Heap (RcCell V)} {ws : List Nat}
    {β : Nat → Nat} (hβ : Function.Injective β) (hi : ArcInv h ((memKeys m.sweepD).map β) ws) {k : Nat}
    {bl : Blk} (hk : m.sweepD.blk k = some bl) (hd : bl.kind ≠ .dead) (hs : bl.kind ≠ .static) :
    0 < m.sweepD.count k ∧ h.cell (β k) 0 = some (.cnt (m.sweepD.count k)) := by
  rcases (hm.sweepD_count_iff k).mp ⟨bl, hk⟩ with hc | ⟨bl', hk', hkd⟩
  · exact ⟨hc, arcInv_count hβ hi hc⟩
  · rw [hk] at hk'; cases hk'
    rcases hkd with h' | h'
    · exact absurd h' hd
    · exact absurd h' hs

end B
