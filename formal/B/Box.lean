module

public import B.Vec

@[expose] public section

/-!
# B13: `Box`, the owned one-value block (`stdlib/core/box.nu`)

A `Box T` holds one pointer to a heap block of one `T`. `box_new` allocates
the block and stores the value. `box_get` reads it. `box_set` and
`box_replace` move the old value out (`mem_take`: to be dropped, or handed
back) and store the new one. `box_into` moves the value out and frees the
block. `Box_drop` (also `box_free`) does the same for a non-null block, and
the value goes to its drop. `box_clone` (`Box_clone`) reads the value,
duplicates it (`mem_dup`) and boxes the copy in a fresh block.
`box_free_with` only lends the value to its hook and then releases `b` as
`Box_drop` does, so it adds no step of its own.

The model runs that code on the provenance heap of `B/Vec.lean`. The handles
the program holds are a list of block ids, one entry per `Box` value. A
`Box` has one owner, so the invariant `BoxInv` asks that no id appears twice,
and that every block a handle names is live, has one cell, and holds a
value. Each operation keeps it. As a result:

* a read, a store or a release through a handle the program holds never
  touches a freed block (each succeeds);
* `box_set` / `box_replace` hand out exactly the value the block held, once,
  and leave the new one in its place;
* `box_into` / `Box_drop` hand out the value and free the block, and no
  handle the program still holds names that block. It cannot be read,
  stored to or released again: no use after free, no double drop, no
  double free (`boxInto_then`);
* `box_clone`'s copy sits in a block of its own, not the original's, so
  releasing either leaves the other's value in place.

Null boxes (`box_null`, and `box_new` / `box_zero` when `nurl_alloc`
answers null) name no block. The library code tests the pointer before
it releases one, and they are not in the list. A `box_get` of a null box
is outside this model: like `vec_get` past the length, it is the caller's
contract.
-/

namespace B

open A1 (upd)

/-- The cell of a box's block: its value, or the slot a value was moved
    out of (`mem_take`). -/
inductive BoxCell (V : Type) where
  | val (v : V)
  | gone

variable {V : Type}

/-- `box_new x`: `nurl_alloc` of one cell, then the store of `x`. -/
def boxNew (h : Heap (BoxCell V)) (x : V) : Heap (BoxCell V) × Nat :=
  ({ live := upd h.live h.nid true, size := upd h.size h.nid 1,
     cell := upd h.cell h.nid (fun i => if i = 0 then some (.val x) else none),
     nid := h.nid + 1 }, h.nid)

/-- `box_get b`: the value in the block. -/
def boxGet (h : Heap (BoxCell V)) (p : Nat) : Option V :=
  match h.load p 0 with
  | some (.val v) => some v
  | _ => none

/-- `box_replace b x` (and `box_set`, which drops what this hands back):
    the old value moved out, `x` stored in its place. -/
def boxReplace (h : Heap (BoxCell V)) (p : Nat) (x : V) : Option (Heap (BoxCell V) × V) :=
  match h.load p 0 with
  | some (.val v) => (h.store p 0 (.val x)).map fun h1 => (h1, v)
  | _ => none

/-- `box_into b` (and `Box_drop` / `box_free`, which drop what this hands
    back): the value moved out, the block freed. -/
def boxInto (h : Heap (BoxCell V)) (p : Nat) : Option (Heap (BoxCell V) × V) :=
  match h.load p 0 with
  | some (.val v) => (h.free p).map fun h1 => (h1, v)
  | _ => none

/-- `box_clone b` (`Box_clone`): the value read, duplicated by `dup`
    (`mem_dup`), and the copy boxed in a fresh block. -/
def boxClone (dup : V → V) (h : Heap (BoxCell V)) (p : Nat) : Option (Heap (BoxCell V) × Nat) :=
  (boxGet h p).map fun v => boxNew h (dup v)

/-- Every handle names its own block: no two handles share one, and each
    block is live, has its one cell, and holds a value. -/
def BoxInv (h : Heap (BoxCell V)) (hs : List Nat) : Prop :=
  hs.Nodup ∧ ∀ b, b ∈ hs → h.live b = true ∧ h.size b = 1 ∧ ∃ v, h.cell b 0 = some (.val v)

theorem boxNew_ok {h : Heap (BoxCell V)} {hs : List Nat} (x : V) (hw : h.WF) (hi : BoxInv h hs) :
    BoxInv (boxNew h x).1 ((boxNew h x).2 :: hs) ∧ (boxNew h x).1.WF ∧ (boxNew h x).2 = h.nid ∧
      (boxNew h x).1.cell h.nid 0 = some (.val x) ∧
      ∀ b, b ≠ h.nid → (boxNew h x).1.cell b = h.cell b ∧ (boxNew h x).1.live b = h.live b := by
  obtain ⟨hnd, hall⟩ := hi
  have hnin : h.nid ∉ hs := fun hm => by
    have := (hall h.nid hm).1; rw [hw h.nid (Nat.le_refl _)] at this; exact absurd this (by simp)
  refine ⟨⟨List.nodup_cons.mpr ⟨hnin, hnd⟩, fun b hb => ?_⟩, fun b hb => ?_, rfl, by simp [boxNew, upd],
    fun b hb => ⟨by simp only [boxNew, upd, ite_eq_right hb], by simp only [boxNew, upd, ite_eq_right hb]⟩⟩
  · simp only [boxNew] at hb ⊢
    by_cases hbn : b = h.nid
    · subst hbn; simp [upd]
    · have hb' : b ∈ hs := by simp [hbn] at hb; exact hb
      obtain ⟨h1, h2, v, h3⟩ := hall b hb'
      simp only [upd, ite_eq_right hbn]
      exact ⟨h1, h2, v, h3⟩
  · simp only [boxNew, upd] at hb ⊢
    rw [ite_eq_right (by omega)]; exact hw b (by omega)

/-- A read through a handle the program holds finds the block's value. -/
theorem boxGet_ok {h : Heap (BoxCell V)} {hs : List Nat} {p : Nat} (hi : BoxInv h hs) (hp : p ∈ hs) :
    ∃ v, boxGet h p = some v ∧ h.cell p 0 = some (.val v) := by
  obtain ⟨hl, hsz, v, hv⟩ := hi.2 p hp
  refine ⟨v, ?_, hv⟩
  simp [boxGet, Heap.load, hl, hsz, hv]

/-- A replacement through a handle the program holds succeeds. It hands
    out exactly the value the block held and leaves `x` in its place; no
    other block changes. -/
theorem boxReplace_ok {h : Heap (BoxCell V)} {hs : List Nat} {p : Nat} (x : V) (hw : h.WF)
    (hi : BoxInv h hs) (hp : p ∈ hs) :
    ∃ h' v, boxReplace h p x = some (h', v) ∧ h.cell p 0 = some (.val v) ∧ BoxInv h' hs ∧ h'.WF ∧
      h'.cell p 0 = some (.val x) ∧ h'.live = h.live ∧ ∀ b, b ≠ p → h'.cell b = h.cell b := by
  obtain ⟨hnd, hall⟩ := hi
  obtain ⟨hl, hsz, v, hv⟩ := hall p hp
  have hin : h.live p = true ∧ 0 < h.size p := ⟨hl, by omega⟩
  refine ⟨{ h with cell := upd h.cell p (upd (h.cell p) 0 (some (.val x))) }, v, ?_, hv,
    ⟨hnd, fun b hb => ?_⟩, fun b hb => hw b hb, by simp [upd], rfl, fun b hb => ?_⟩
  · simp [boxReplace, Heap.load, Heap.store, hl, hsz, hv]
  · by_cases hbp : b = p
    · subst hbp
      exact ⟨hl, hsz, x, by simp [upd]⟩
    · obtain ⟨g1, g2, w, g3⟩ := hall b hb
      refine ⟨g1, g2, w, ?_⟩
      show (upd h.cell p _) b 0 = _; simp only [upd, ite_eq_right hbp]; exact g3
  · show (upd h.cell p _) b = h.cell b; simp only [upd, ite_eq_right hb]

/-- A release through a handle the program holds succeeds. It hands out
    the block's value and frees the block; the handles left still meet the
    invariant, and none of them names the freed block. -/
theorem boxInto_ok {h : Heap (BoxCell V)} {hs : List Nat} {p : Nat} (hw : h.WF) (hi : BoxInv h hs)
    (hp : p ∈ hs) :
    ∃ h' v, boxInto h p = some (h', v) ∧ h.cell p 0 = some (.val v) ∧ BoxInv h' (hs.erase p) ∧
      h'.WF ∧ h'.live p = false ∧ p ∉ hs.erase p ∧
      ∀ b, b ≠ p → h'.cell b = h.cell b ∧ h'.live b = h.live b := by
  obtain ⟨hnd, hall⟩ := hi
  obtain ⟨hl, hsz, v, hv⟩ := hall p hp
  have hnot : p ∉ hs.erase p := fun hm => ((List.Nodup.mem_erase_iff hnd).mp hm).1 rfl
  refine ⟨{ h with live := upd h.live p false }, v, ?_, hv, ⟨hnd.erase p, fun b hb => ?_⟩, ?_,
    by simp [upd], hnot, fun b hb => ⟨rfl, ?_⟩⟩
  · simp [boxInto, Heap.load, Heap.free, hl, hsz, hv]
  · have hbp : b ≠ p := fun e => hnot (e ▸ hb)
    obtain ⟨g1, g2, w, g3⟩ := hall b (List.mem_of_mem_erase hb)
    exact ⟨by show (upd h.live p false) b = true; simp only [upd, ite_eq_right hbp]; exact g1, g2, w, g3⟩
  · intro b hb
    show (upd h.live p false) b = false
    simp only [upd]
    by_cases hbp : b = p
    · rw [ite_eq_left hbp]
    · rw [ite_eq_right hbp]; exact hw b hb
  · show (upd h.live p false) b = h.live b; simp only [upd, ite_eq_right hb]

/-- After a release, the freed block can be neither read, replaced nor
    released again. The library cannot reach it through a handle anyway,
    since none names it (`boxInto_ok`), and the heap refuses each of
    those steps on it. -/
theorem boxInto_then {h h' : Heap (BoxCell V)} {p : Nat} {v : V} (e : boxInto h p = some (h', v)) (x : V) :
    boxGet h' p = none ∧ boxReplace h' p x = none ∧ boxInto h' p = none := by
  have hdead : h'.live p = false := by
    simp only [boxInto] at e
    split at e
    · simp only [Heap.free] at e
      split at e
      · simp only [Option.map_some, Option.some.injEq, Prod.mk.injEq] at e
        obtain ⟨rfl, -⟩ := e; simp [upd]
      · simp at e
    · simp at e
  have hload : h'.load p 0 = none := by simp [Heap.load, hdead]
  simp [boxGet, boxReplace, boxInto, hload]

/-- A clone through a handle the program holds succeeds. The copy gets a
    fresh block, not the original's, and the original's value stays in
    place. -/
theorem boxClone_ok {h : Heap (BoxCell V)} {hs : List Nat} {p : Nat} (dup : V → V) (hw : h.WF)
    (hi : BoxInv h hs) (hp : p ∈ hs) :
    ∃ h' q v, boxClone dup h p = some (h', q) ∧ h.cell p 0 = some (.val v) ∧ q ≠ p ∧
      BoxInv h' (q :: hs) ∧ h'.WF ∧ h'.cell q 0 = some (.val (dup v)) ∧ h'.cell p = h.cell p := by
  obtain ⟨v, hg, hv⟩ := boxGet_ok hi hp
  obtain ⟨hinv, hwf, hq, hc, hrest⟩ := boxNew_ok (dup v) hw hi
  have hpn : p ≠ h.nid := fun e => by
    have := (hi.2 p hp).1; rw [e, hw h.nid (Nat.le_refl _)] at this; exact absurd this (by simp)
  refine ⟨(boxNew h (dup v)).1, (boxNew h (dup v)).2, v, by simp [boxClone, hg], hv, ?_, hinv, hwf,
    by rw [hq]; exact hc, (hrest p hpn).1⟩
  rw [hq]; exact Ne.symm hpn

/-- AGORA-1181: **`box_new` keeps its argument whole** (the declared
    summary's `* 0 - held`, consuming argument 0, which A2 reads as
    `A2.HeldKeep.heldFn`). The block is fresh, no handle the program held
    names it, and it holds exactly `x`: a read through the new handle finds
    `x`. No other block changes, in its cells or its liveness, so whatever
    `x` itself owns (a `Vec`'s buffer, another block) is where it was, and a
    view of it stays valid. `nurl_alloc` aborts on exhaustion rather than
    answer null (`stdlib/runtime_core.c`), so for a value of any size
    (a `Vec` is three words) the store always happens. -/
theorem boxNew_keeps {h : Heap (BoxCell V)} {hs : List Nat} (x : V) (hw : h.WF) (hi : BoxInv h hs) :
    (boxNew h x).2 ∉ hs ∧ BoxInv (boxNew h x).1 ((boxNew h x).2 :: hs) ∧
      boxGet (boxNew h x).1 (boxNew h x).2 = some x ∧
      ∀ b, b ≠ (boxNew h x).2 → (boxNew h x).1.cell b = h.cell b ∧ (boxNew h x).1.live b = h.live b := by
  obtain ⟨hinv, _, hq, hc, hrest⟩ := boxNew_ok x hw hi
  refine ⟨fun hm => ?_, hinv, ?_, fun b hb => hrest b (by rw [hq] at hb; exact hb)⟩
  · rw [hq] at hm
    have := (hi.2 h.nid hm).1; rw [hw h.nid (Nat.le_refl _)] at this; exact absurd this (by simp)
  · obtain ⟨v, hg, hv⟩ := boxGet_ok hinv (List.mem_cons_self ..)
    rw [hq, hc] at hv; cases hv; rw [hg]

end B
