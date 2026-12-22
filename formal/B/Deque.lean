module

public import B.Vec

@[expose] public section

/-!
# B15: `Deque`, the ring buffer (`stdlib/std/deque.nu`)

A `Deque A` keeps a control record `{ i len  RawBlock buf  i cap  i head }`
in a `Box` (B13). `buf` is a block of `cap` elements. The live ones are
`len` slots of it, starting at `head` and wrapping round the end:
element `i` sits in slot `(head + i) % cap`. The code reaches it with
`__dq_wrap`, which takes `cap` off a position past the end: positions stay
below `2 * cap`, where that is the remainder (`B.DQ.wrap_mod`).
`deque_new` starts with no block at all (a null pointer, capacity 0).
A push into a full ring makes room first (`__dq_grow`): a first block of 4
slots, or the block reallocated to `cap * 2` (`raw_block_grow`). The run
from `head` to the old end keeps its slots, and the run from slot 0 moves
behind it (`nurl_memcpy`), where the elements go on without a wrap. `deque_push_back`
stores at `(head + len) % cap`. `deque_push_front` stores in the slot
before the head, the last one when the head is 0, which becomes the head.
`deque_pop_front` takes the element at `head` (`mem_take`) and moves the
head on by one. `deque_pop_back` takes the one at `(head + len - 1) %
cap`. `deque_get` (and `deque_front` /
`deque_back`, built on it) reads element `idx`. Below 0 or from `len`
on, it answers none. `Deque_clone` copies the elements, each duplicated
(`mem_dup`), into a fresh block in logical order. It counts each one in
the copy as it is stored. `deque_free` / `Deque_drop` free the buffer
once the elements are gone (`RawBlock`'s drop).

The model runs that code on the provenance heap of `B/Vec.lean` and
relates a control record to the list of elements it represents
(`DqRep`): with a block, the count is the list's length, at most `cap`,
the head is a slot of the ring (0 when it has none), the buffer is live with `cap` slots, and
slot `(head + i) % cap` holds element `i`; with none, capacity, head and
count are 0 and the list is empty. A load or store through no block is stuck, as
one through a dead block is, and releasing no block does nothing (`free` of
a null pointer). Every operation on a represented deque succeeds. It
touches only its own buffer, or a fresh one and the old one's release. It represents the list the operation means: `es ++
[x]`, `x :: es`, the tail, `dropLast`, `es[idx]?`. In particular:

* a push never writes over a live element: the slot it fills is none of
  the other elements' slots (`B.DQ.ring_inj`), and a full ring grows
  first;
* the growth copies every element once, into the new block in order, and
  frees the old block after the last copy (`B.DQ.ensure_ok`);
* a pop or a read finds exactly the element the list has at that end or
  index, and reads no slot outside the ring;
* a clone stopped after `k` copies, as a panic in an element's
  `_clone` stops it (AGORA-1083), is a deque of exactly the first `k`
  duplicates in a block of its own (`B.DQ.clone_prefix`), so its drop
  takes exactly those;
* after the buffer's release no step reaches it (`B.DQ.free_ok`).

The release of the elements (`__dq_release`, `__dq_release_moved`,
`deque_clear`, `deque_free_with`, a destructor that panics part-way) is
not in this model; it walks the same slots `(head + i) % cap`.
`Deque_trace` / `Deque_sendck` only read the same slots. The control
record's box is B13's.
-/

namespace B

namespace DQ

open A1 (upd)

variable {α : Type}

/-- A deque's control record; `buf` is `none` before the first element. -/
structure Ctl where
  buf : Option Nat
  cap : Nat
  head : Nat
  len : Nat

/-- `q` holds `es` in the block `d`: element `i` is in slot
    `(head + i) % cap` of the live block of `cap` slots. -/
def DqIn (h : Heap α) (d : Nat) (q : Ctl) (es : List α) : Prop :=
  q.len = es.length ∧ q.len ≤ q.cap ∧ (q.cap = 0 ∧ q.head = 0 ∨ q.head < q.cap) ∧ h.live d = true ∧
    h.size d = q.cap ∧ ∀ i (hi : i < es.length), h.cell d ((q.head + i) % q.cap) = some es[i]

/-- `q` holds `es`: in its block, or none of them in no block. -/
def DqRep (h : Heap α) (q : Ctl) (es : List α) : Prop :=
  match q.buf with
  | none => q.cap = 0 ∧ q.head = 0 ∧ q.len = 0 ∧ es = []
  | some d => DqIn h d q es

theorem rep_in {h : Heap α} {q : Ctl} {es : List α} {d : Nat} (e : q.buf = some d) :
    DqRep h q es ↔ DqIn h d q es := by unfold DqRep; rw [e]

theorem rep_none {h : Heap α} {q : Ctl} {es : List α} (e : q.buf = none) :
    DqRep h q es ↔ q.cap = 0 ∧ q.head = 0 ∧ q.len = 0 ∧ es = [] := by unfold DqRep; rw [e]

/-- A read through the buffer pointer: stuck when it is null. -/
def loadB (h : Heap α) (b : Option Nat) (i : Nat) : Option α := b.bind fun d => h.load d i

/-- A write through the buffer pointer: stuck when it is null. -/
def storeB (h : Heap α) (b : Option Nat) (i : Nat) (x : α) : Option (Heap α) := b.bind fun d => h.store d i x

/-- The buffer's release (`RawBlock`'s drop): `free` of a null pointer does
    nothing. -/
def freeB (h : Heap α) : Option Nat → Option (Heap α)
  | none => some h
  | some d => h.free d

/-- `__dq_wrap`: a position past the end of the ring, counted from slot 0. -/
def wrap (p c : Nat) : Nat := if c ≤ p then p - c else p

/-- Below twice the capacity, `__dq_wrap` is the remainder. -/
theorem wrap_mod {p c : Nat} (h : p < 2 * c) : wrap p c = p % c := by
  unfold wrap; split
  · rw [Nat.mod_eq_sub_mod (by omega), Nat.mod_eq_of_lt (by omega)]
  · rw [Nat.mod_eq_of_lt (by omega)]

/-- Two elements of the ring never share a slot. -/
theorem ring_inj {c h a b : Nat} (ha : a < c) (hb : b < c) (e : (h + a) % c = (h + b) % c) : a = b := by
  rcases Nat.lt_trichotomy a b with hab | hab | hab
  · have := Nat.sub_mod_eq_zero_of_mod_eq e.symm
    rw [show h + b - (h + a) = b - a by omega, Nat.mod_eq_of_lt (by omega)] at this; omega
  · exact hab
  · have := Nat.sub_mod_eq_zero_of_mod_eq e
    rw [show h + a - (h + b) = a - b by omega, Nat.mod_eq_of_lt (by omega)] at this; omega

/-- The copy loop of `Deque_clone` (`g` = `mem_dup`): slot `k` of `d` gets
    element `k` of the ring at `s`, for the first `k` elements. -/
def copyRing (g : α → α) (h : Heap α) (s : Option Nat) (d hd c : Nat) : Nat → Option (Heap α)
  | 0 => some h
  | k + 1 =>
    match copyRing g h s d hd c k with
    | none => none
    | some h1 =>
      match loadB h1 s (wrap (hd + k) c) with
      | none => none
      | some x => h1.store d k (g x)

/-- `deque_new`: an empty ring with no block. -/
def dqNew : Ctl := ⟨none, 0, 0, 0⟩

/-- The move of `__dq_grow`, slot by slot: slot `c + k` of `d` gets slot
    `k`, for the first `k` slots. (`c` slots or fewer: the two runs do not
    overlap, as `memcpy` asks.) -/
def moveRun (h : Heap α) (d c : Nat) : Nat → Option (Heap α)
  | 0 => some h
  | k + 1 =>
    match moveRun h d c k with
    | none => none
    | some h1 =>
      match h1.load d k with
      | none => none
      | some x => h1.store d (c + k) x

/-- `raw_block_grow` through the buffer pointer: stuck when it is null
    (`__dq_grow` calls it with slots only). -/
def growB (h : Heap α) (b : Option Nat) (n : Nat) : Option (Heap α × Nat) := b.bind fun d => h.realloc d n

/-- What a push does first: nothing while there is a free slot; else
    `__dq_grow`, a first block of 4 slots, or the block reallocated to twice
    the slots and the run from slot 0 to the head moved behind the old
    end. -/
def dqEnsure (h : Heap α) (q : Ctl) : Option (Heap α × Ctl) :=
  if q.len < q.cap then some (h, q) else
  if q.cap = 0 then
    (freeB (h.alloc 4).1 q.buf).map fun h1 => (h1, { q with buf := some (h.alloc 4).2, cap := 4 })
  else
    match growB h q.buf (2 * q.cap) with
    | none => none
    | some (h1, d) => (moveRun h1 d q.cap q.head).map fun h2 => (h2, { q with buf := some d, cap := 2 * q.cap })

/-- `deque_push_back`. -/
def dqPushBack (h : Heap α) (q : Ctl) (x : α) : Option (Heap α × Ctl) :=
  match dqEnsure h q with
  | none => none
  | some (h1, q1) =>
    (storeB h1 q1.buf (wrap (q1.head + q1.len) q1.cap) x).map fun h2 => (h2, { q1 with len := q1.len + 1 })

/-- The slot before the head: the last one when the head is slot 0. -/
def before (q : Ctl) : Nat := (if q.head = 0 then q.cap else q.head) - 1

/-- `deque_push_front`: the slot before the head becomes the head. -/
def dqPushFront (h : Heap α) (q : Ctl) (x : α) : Option (Heap α × Ctl) :=
  match dqEnsure h q with
  | none => none
  | some (h1, q1) =>
    (storeB h1 q1.buf (before q1) x).map fun h2 => (h2, { q1 with head := before q1, len := q1.len + 1 })

/-- `deque_pop_front`: none when empty; else the element at `head`, moved
    out, and the head one slot on. -/
def dqPopFront (h : Heap α) (q : Ctl) : Option (Option α × Ctl) :=
  if q.len = 0 then some (none, q) else
  match loadB h q.buf q.head with
  | some x => some (some x, { q with head := wrap (q.head + 1) q.cap, len := q.len - 1 })
  | none => none

/-- `deque_pop_back`: none when empty; else the element at
    `(head + len - 1) % cap`, moved out. -/
def dqPopBack (h : Heap α) (q : Ctl) : Option (Option α × Ctl) :=
  if q.len = 0 then some (none, q) else
  match loadB h q.buf (wrap (q.head + (q.len - 1)) q.cap) with
  | some x => some (some x, { q with len := q.len - 1 })
  | none => none

/-- `deque_get d idx`: none outside `[0, len)`, else element `idx`. -/
def dqGet (h : Heap α) (q : Ctl) (idx : Int) : Option (Option α) :=
  if idx < 0 ∨ (q.len : Int) ≤ idx then some none else
  (loadB h q.buf (wrap (q.head + idx.toNat) q.cap)).map some

/-- `Deque_clone` after `k` of its copies: a new deque of an empty one;
    else a block of `len` slots, the first `k` elements duplicated into it in
    order, the copy's count `k`. -/
def dqCloneTo (dup : α → α) (h : Heap α) (q : Ctl) (k : Nat) : Option (Heap α × Ctl) :=
  if q.len = 0 then some (h, dqNew) else
  (copyRing dup (h.alloc q.len).1 q.buf (h.alloc q.len).2 q.head q.cap k).map fun h2 =>
    (h2, ⟨some (h.alloc q.len).2, q.len, 0, k⟩)

/-- `Deque_clone`: all `len` copies. -/
def dqClone (dup : α → α) (h : Heap α) (q : Ctl) : Option (Heap α × Ctl) := dqCloneTo dup h q q.len

/-- `deque_free` / `Deque_drop`, once the elements are gone: the buffer
    freed (`RawBlock`'s drop). -/
def dqFree (h : Heap α) (q : Ctl) : Option (Heap α) := freeB h q.buf

theorem alloc_spec (h : Heap α) (n : Nat) :
    (h.alloc n).2 = h.nid ∧ (h.alloc n).1.live h.nid = true ∧ (h.alloc n).1.size h.nid = n ∧
      (h.alloc n).1.nid = h.nid + 1 ∧
      ∀ b, b ≠ h.nid → (h.alloc n).1.live b = h.live b ∧ (h.alloc n).1.size b = h.size b ∧
        (h.alloc n).1.cell b = h.cell b := by
  refine ⟨rfl, by simp [Heap.alloc, upd], by simp [Heap.alloc, upd], rfl, fun b hb => ?_⟩
  simp [Heap.alloc, upd, hb]

theorem alloc_wf {h : Heap α} (hw : h.WF) (n : Nat) : (h.alloc n).1.WF := by
  intro b hb
  simp only [Heap.alloc, upd] at hb ⊢
  rw [ite_eq_right (by omega)]; exact hw b (by omega)

theorem copyRing_ok (g : α → α) {s d hd c : Nat} (hsd : s ≠ d) : ∀ (k : Nat) (h : Heap α),
    h.live s = true → h.live d = true → k ≤ h.size d →
    (∀ i, i < k → hd + i < 2 * c ∧ (hd + i) % c < h.size s ∧ (h.cell s ((hd + i) % c)).isSome) →
    ∃ h', copyRing g h (some s) d hd c k = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ d → h'.cell b = h.cell b) ∧
      ∀ i, h'.cell d i = if i < k then (h.cell s ((hd + i) % c)).map g else h.cell d i := by
  intro k
  induction k with
  | zero =>
    intro h _ _ _ _
    exact ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun i => by rw [ite_eq_right (by omega)]⟩
  | succ k ih =>
    intro h hls hld hk hsrc
    obtain ⟨h1, e1, hlv, hsz, hn, hoth, hcell⟩ := ih h hls hld (by omega) (fun i hi => hsrc i (by omega))
    obtain ⟨h2c, hlt, hsome⟩ := hsrc k (by omega)
    obtain ⟨x, hx⟩ := Option.isSome_iff_exists.mp hsome
    have hload : loadB h1 (some s) (wrap (hd + k) c) = some x := by
      simp only [loadB, Option.bind_some, wrap_mod h2c, Heap.load, hlv, hls, hsz, true_and]
      rw [ite_eq_left hlt, hoth s hsd]; exact hx
    have hin : h1.live d = true ∧ k < h1.size d := ⟨by rw [hlv]; exact hld, by rw [hsz]; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) k (some (g x))) }, ?_, hlv, hsz, hn,
      fun b hb => ?_, fun i => ?_⟩
    · simp only [copyRing, e1, hload, Heap.store, hin, and_self, ↓reduceIte]
    · show (upd h1.cell d _) b = h.cell b; simp only [upd, ite_eq_right hb]; exact hoth b hb
    · show (upd h1.cell d _) d i = _
      simp only [upd, ↓reduceIte]
      by_cases hik : i = k
      · subst hik; rw [ite_eq_left rfl, ite_eq_left (by omega), hx]; rfl
      · rw [ite_eq_right hik, hcell i]
        by_cases hlt : i < k
        · rw [ite_eq_left hlt, ite_eq_left (by omega)]
        · rw [ite_eq_right hlt, ite_eq_right (by omega)]

/-- A represented deque with slots has a block. -/
theorem rep_block {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) (hc : 0 < q.cap) :
    ∃ d, q.buf = some d ∧ DqIn h d q es := by
  cases e : q.buf with
  | none => have := (rep_none e).mp hr; omega
  | some d => exact ⟨d, rfl, (rep_in e).mp hr⟩

/-- The count of a represented deque is its list's length, and at most the
    capacity. -/
theorem rep_len {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) : q.len = es.length ∧ q.len ≤ q.cap := by
  cases e : q.buf with
  | none => obtain ⟨h1, -, h2, h3⟩ := (rep_none e).mp hr; subst h3; exact ⟨h2, by omega⟩
  | some d => have := (rep_in e).mp hr; exact ⟨this.1, this.2.1⟩

/-- A represented deque's slots: element `i`'s slot is in the buffer and
    holds it. -/
theorem rep_slot {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) (i : Nat) (hi : i < es.length) :
    ∃ d, q.buf = some d ∧ (q.head + i) % q.cap < h.size d ∧ h.cell d ((q.head + i) % q.cap) = some es[i] := by
  have hl := rep_len hr
  obtain ⟨d, e, _, hle, _, _, hsz, hc⟩ := rep_block hr (by omega)
  exact ⟨d, e, by rw [hsz]; exact Nat.mod_lt _ (by omega), hc i hi⟩

/-- `deque_new` represents the empty list in any heap: it allocates
    nothing. -/
theorem new_ok (h : Heap α) : DqRep h dqNew [] := ⟨rfl, rfl, rfl, rfl⟩

theorem realloc_spec {h : Heap α} (hw : h.WF) {b : Nat} (hl : h.live b = true) (n : Nat) :
    ∃ h', h.realloc b n = some (h', h.nid) ∧ b ≠ h.nid ∧ h'.WF ∧ h'.nid = h.nid + 1 ∧ h'.live h.nid = true ∧
      h'.live b = false ∧ h'.size h.nid = n ∧
      (∀ i, i < h.size b → i < n → h'.cell h.nid i = h.cell b i) ∧
      ∀ b', b' ≠ b → b' ≠ h.nid → h'.live b' = h.live b' ∧ h'.cell b' = h.cell b' := by
  have hb : b ≠ h.nid := fun e => by rw [hw b (by omega)] at hl; cases hl
  refine ⟨{ live := upd (upd h.live b false) h.nid true, size := upd h.size h.nid n,
            cell := upd h.cell h.nid (fun i => if i < h.size b ∧ i < n then h.cell b i else none),
            nid := h.nid + 1 }, by simp only [Heap.realloc, hl, ↓reduceIte], hb, fun b' hb' => ?_, rfl, by simp [upd],
    by simp [upd, hb], by simp [upd], fun i h1 h2 => by simp [upd, h1, h2], fun b' h1 h2 => by simp [upd, h1, h2]⟩
  have h1 : b' ≠ h.nid := fun e => by subst e; exact absurd hb' (Nat.not_succ_le_self _)
  simp only [upd, ite_eq_right h1]
  split
  · rfl
  · exact hw b' (Nat.le_of_succ_le hb')

theorem moveRun_ok {d c : Nat} : ∀ (k : Nat) (h : Heap α), h.live d = true → k ≤ c → c + k ≤ h.size d →
    (∀ i, i < k → (h.cell d i).isSome) →
    ∃ h', moveRun h d c k = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ d → h'.cell b = h.cell b) ∧
      ∀ i, h'.cell d i = if c ≤ i ∧ i < c + k then h.cell d (i - c) else h.cell d i := by
  intro k
  induction k with
  | zero =>
    intro h _ _ _ _
    exact ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun i => by rw [ite_eq_right (by omega)]⟩
  | succ k ih =>
    intro h hl hkc hsz hsrc
    obtain ⟨h1, e1, hlv, hs, hn, hoth, hcell⟩ := ih h hl (by omega) (by omega) (fun i hi => hsrc i (by omega))
    obtain ⟨x, hx⟩ := Option.isSome_iff_exists.mp (hsrc k (by omega))
    have hload : h1.load d k = some x := by
      simp only [Heap.load, hlv, hl, hs, true_and]
      rw [ite_eq_left (by omega), hcell k, ite_eq_right (by omega)]; exact hx
    have hin : h1.live d = true ∧ c + k < h1.size d := ⟨by rw [hlv]; exact hl, by rw [hs]; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) (c + k) (some x)) }, ?_, hlv, hs, hn,
      fun b hb => ?_, fun i => ?_⟩
    · simp only [moveRun, e1, hload, Heap.store, hin, and_self, ↓reduceIte]
    · show (upd h1.cell d _) b = h.cell b; simp only [upd, ite_eq_right hb]; exact hoth b hb
    · show (upd h1.cell d _) d i = _
      simp only [upd, ↓reduceIte]
      by_cases hik : i = c + k
      · subst hik; rw [ite_eq_left rfl, ite_eq_left (by omega), Nat.add_sub_cancel_left, hx]
      · rw [ite_eq_right hik, hcell i]
        by_cases hlt : c ≤ i ∧ i < c + k
        · rw [ite_eq_left hlt, ite_eq_left (by omega)]
        · rw [ite_eq_right hlt, ite_eq_right (by omega)]

/-- Making room in a represented deque succeeds and leaves a free slot.
    It keeps the elements; when it grows, they are in the fresh block
    `h.nid` and the old block, if there was one, is freed. No other block
    changes. -/
theorem ensure_ok {h : Heap α} {q : Ctl} {es : List α} (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqEnsure h q = some (h', q') ∧ DqRep h' q' es ∧ q'.len < q'.cap ∧ h'.WF ∧
      (q' = q ∧ h' = h ∨ q'.buf = some h.nid ∧ ∀ d, q.buf = some d → h'.live d = false) ∧
      ∀ b, q.buf ≠ some b → b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  by_cases hfree : q.len < q.cap
  · exact ⟨h, q, by simp [dqEnsure, hfree], hr, hfree, hw, Or.inl ⟨rfl, rfl⟩, fun _ _ _ => ⟨rfl, rfl⟩⟩
  have hrl := rep_len hr
  by_cases hcap : q.cap = 0
  · -- the first block
    obtain ⟨-, hl1, hs1, hn1, hrest⟩ := alloc_spec h 4
    have hes : es = [] := List.length_eq_zero_iff.mp (by omega)
    subst hes
    have hhd0 : q.head = 0 := by
      cases hb : q.buf with
      | none => exact ((rep_none hb).mp hr).2.1
      | some s => have := ((rep_in hb).mp hr).2.2.1; omega
    cases hb : q.buf with
    | none =>
      refine ⟨(h.alloc 4).1, { q with buf := some h.nid, cap := 4 }, ?_,
        ⟨hrl.1, show q.len ≤ 4 by omega, Or.inr (show q.head < 4 by omega), hl1, hs1, fun i hi => by simp at hi⟩,
        show q.len < 4 by omega, alloc_wf hw 4, Or.inr ⟨rfl, fun d hd => by cases hd⟩,
        fun b _ hlt => ⟨(hrest b (by omega)).1, (hrest b (by omega)).2.2⟩⟩
      rw [dqEnsure, ite_eq_right hfree, ite_eq_left hcap, hb]; rfl
    | some s =>
      have hl := ((rep_in hb).mp hr).2.2.2.1
      have hs : s < h.nid := Nat.lt_of_not_le fun hc' => by rw [hw _ hc'] at hl; cases hl
      have hl1s := (hrest s (by omega)).1
      refine ⟨{ (h.alloc 4).1 with live := upd (h.alloc 4).1.live s false }, { q with buf := some h.nid, cap := 4 }, ?_,
        ⟨hrl.1, show q.len ≤ 4 by omega, Or.inr (show q.head < 4 by omega), ?_, hs1, fun i hi => by simp at hi⟩,
        show q.len < 4 by omega, fun b hb' => ?_, Or.inr ⟨rfl, fun d hd => by cases hd; simp [upd]⟩,
        fun b hb' hlt => ⟨?_, (hrest b (by omega)).2.2⟩⟩
      · rw [dqEnsure, ite_eq_right hfree, ite_eq_left hcap, hb]
        simp only [freeB, Heap.free, hl1s, hl, ↓reduceIte, Option.map_some]; rfl
      · show (upd (h.alloc 4).1.live s false) h.nid = true
        simp only [upd, ite_eq_right (show h.nid ≠ s by omega)]; exact hl1
      · show (upd (h.alloc 4).1.live s false) b = false
        simp only [upd]; split
        · rfl
        · exact alloc_wf hw 4 b hb'
      · have hbs : b ≠ s := fun e => hb' (by rw [e])
        show (upd (h.alloc 4).1.live s false) b = h.live b
        simp only [upd, ite_eq_right hbs]; exact (hrest b (by omega)).1
  · -- the block reallocated, the wrapped run moved behind the old end
    obtain ⟨s, hb, hlen, hle, hhd, hl, hsz, hc⟩ := rep_block hr (by omega)
    have heq : q.len = q.cap := by omega
    have hhd' : q.head < q.cap := by omega
    obtain ⟨h1, e1, hsn, hw1, hn1, hl1, hdead, hs1, hc1, hrest⟩ := realloc_spec hw hl (2 * q.cap)
    -- slot `j` of the old ring is set: element `j - head` or the one `cap` on
    have hslot : ∀ j, j < q.head → h.cell s j = es[q.cap - q.head + j]? := by
      intro j hj
      have := hc (q.cap - q.head + j) (by omega)
      rw [show q.head + (q.cap - q.head + j) = j + q.cap by omega, Nat.add_mod_right,
        Nat.mod_eq_of_lt (by omega)] at this
      rw [this, List.getElem?_eq_getElem (by omega)]
    obtain ⟨h2, e2, hlv, hsz2, hn2, hoth, hcell⟩ := moveRun_ok (c := q.cap) q.head h1 hl1 (by omega) (by rw [hs1]; omega)
      (fun i hi => by
        rw [hc1 i (by omega) (by omega), hslot i hi, List.getElem?_eq_getElem (by omega)]; rfl)
    refine ⟨h2, { q with buf := some h.nid, cap := 2 * q.cap }, ?_,
      ⟨hlen, show q.len ≤ 2 * q.cap by omega, Or.inr (show q.head < 2 * q.cap by omega), by rw [hlv]; exact hl1,
        by rw [hsz2]; exact hs1, fun i hi => ?_⟩,
      show q.len < 2 * q.cap by omega, fun b hb' => by rw [hlv]; exact hw1 b (by rw [← hn2]; exact hb'),
      Or.inr ⟨rfl, fun d hd => by rw [hb] at hd; cases hd; rw [hlv]; exact hdead⟩, fun b hb' hlt => ?_⟩
    · rw [dqEnsure, ite_eq_right hfree, ite_eq_right hcap, hb]
      simp only [growB, Option.bind_some, e1, e2, Option.map_some]
    · show h2.cell h.nid ((q.head + i) % (2 * q.cap)) = some es[i]
      rw [Nat.mod_eq_of_lt (by omega), hcell]
      have hold := hc i hi
      by_cases hwr : q.cap ≤ q.head + i
      · rw [ite_eq_left (by omega), hc1 _ (by omega) (by omega), hslot _ (by omega),
          show q.cap - q.head + (q.head + i - q.cap) = i by omega, List.getElem?_eq_getElem hi]
      · rw [ite_eq_right (by omega), hc1 _ (by omega) (by omega)]
        rw [Nat.mod_eq_of_lt (by omega)] at hold; exact hold
    · have hbs : b ≠ s := fun e => hb' (by rw [hb, e])
      obtain ⟨r1, r2⟩ := hrest b hbs (by omega)
      exact ⟨by rw [hlv]; exact r1, by rw [hoth b (by omega)]; exact r2⟩

/-- `deque_push_back` on a represented deque succeeds and represents
    `es ++ [x]`. Only its own buffer changes, or a fresh one and the old
    one's release. -/
theorem pushBack_ok {h : Heap α} {q : Ctl} {es : List α} (x : α) (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqPushBack h q x = some (h', q') ∧ DqRep h' q' (es ++ [x]) ∧ h'.WF ∧
      ∀ b, q.buf ≠ some b → b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  obtain ⟨h1, q1, e1, hr1, hfree, hw1, hwhich, hframe⟩ := ensure_ok hw hr
  obtain ⟨d, hd, hlen, hle, hhd, hl, hsz, hc⟩ := rep_block hr1 (by omega)
  have hwr : wrap (q1.head + q1.len) q1.cap = (q1.head + q1.len) % q1.cap := wrap_mod (by omega)
  have hp : (q1.head + q1.len) % q1.cap < h1.size d := by rw [hsz]; exact Nat.mod_lt _ (by omega)
  have hin : h1.live d = true ∧ (q1.head + q1.len) % q1.cap < h1.size d := ⟨hl, hp⟩
  have hb1 : ∀ b, q.buf ≠ some b → b < h.nid → b ≠ d := by
    intro b hb hlt e; subst e; rcases hwhich with ⟨rfl, -⟩ | ⟨e', -⟩
    · exact hb hd
    · rw [hd] at e'; cases e'; omega
  refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) ((q1.head + q1.len) % q1.cap) (some x)) },
    { q1 with len := q1.len + 1 }, ?_, (rep_in (q := { q1 with len := q1.len + 1 }) hd).mpr
      ⟨by simp [hlen], by simp; omega, hhd, hl, hsz, fun i hi => ?_⟩,
    fun b hb => hw1 b hb, fun b hb hlt => ⟨(hframe b hb hlt).1, ?_⟩⟩
  · simp only [dqPushBack, e1, hd, storeB, Option.bind_some, hwr, Heap.store, hin, and_self, ↓reduceIte, Option.map_some]
  · show (upd h1.cell d _) d _ = _
    simp only [upd, ↓reduceIte]
    simp only [List.length_append, List.length_singleton] at hi
    by_cases hil : i = es.length
    · subst hil; rw [ite_eq_left (by rw [hlen])]; simp
    · have hne : (q1.head + i) % q1.cap ≠ (q1.head + q1.len) % q1.cap := fun e =>
        hil (by have := ring_inj (by omega) (by omega) e; omega)
      rw [ite_eq_right hne, hc i (by omega), List.getElem_append_left (by omega)]
  · show (upd h1.cell d _) b = h.cell b
    simp only [upd, ite_eq_right (hb1 b hb hlt)]; exact (hframe b hb hlt).2

/-- `deque_push_front` on a represented deque succeeds and represents
    `x :: es`. Only its own buffer changes, or a fresh one and the old
    one's release. -/
theorem pushFront_ok {h : Heap α} {q : Ctl} {es : List α} (x : α) (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqPushFront h q x = some (h', q') ∧ DqRep h' q' (x :: es) ∧ h'.WF ∧
      ∀ b, q.buf ≠ some b → b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  obtain ⟨h1, q1, e1, hr1, hfree, hw1, hwhich, hframe⟩ := ensure_ok hw hr
  obtain ⟨d, hd, hlen, hle, hhd, hl, hsz, hc⟩ := rep_block hr1 (by omega)
  have hcap : 0 < q1.cap := by omega
  -- the slot before the head is the one `cap - 1` past it
  have hbef : before q1 = (q1.head + q1.cap - 1) % q1.cap := by
    unfold before; split
    · rw [Nat.mod_eq_of_lt (by omega)]; omega
    · rw [show q1.head + q1.cap - 1 = q1.head - 1 + q1.cap by omega, Nat.add_mod_right, Nat.mod_eq_of_lt (by omega)]
  generalize hnh : (q1.head + q1.cap - 1) % q1.cap = nh at hbef
  have hnhlt : nh < q1.cap := by rw [← hnh]; exact Nat.mod_lt _ hcap
  have hin : h1.live d = true ∧ nh < h1.size d := ⟨hl, by rw [hsz]; exact hnhlt⟩
  have hb1 : ∀ b, q.buf ≠ some b → b < h.nid → b ≠ d := by
    intro b hb hlt e; subst e; rcases hwhich with ⟨rfl, -⟩ | ⟨e', -⟩
    · exact hb hd
    · rw [hd] at e'; cases e'; omega
  -- slot `j + 1` from the new head is slot `j` from the old one
  have hshift : ∀ j, (nh + (j + 1)) % q1.cap = (q1.head + j) % q1.cap := by
    intro j; rw [← hnh, Nat.mod_add_mod, show q1.head + q1.cap - 1 + (j + 1) = q1.head + j + q1.cap by omega,
      Nat.add_mod_right]
  have hnh' : nh = (q1.head + (q1.cap - 1)) % q1.cap := by rw [← hnh]; congr 1; omega
  refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) nh (some x)) },
    { q1 with head := nh, len := q1.len + 1 }, ?_, (rep_in (q := { q1 with head := nh, len := q1.len + 1 }) hd).mpr
      ⟨by simp [hlen], by simp; omega, Or.inr hnhlt, hl, hsz, fun i hi => ?_⟩,
    fun b hb => hw1 b hb, fun b hb hlt => ⟨(hframe b hb hlt).1, ?_⟩⟩
  · simp only [dqPushFront, e1, hbef, hd, storeB, Option.bind_some, Heap.store, hin, and_self, ↓reduceIte, Option.map_some]
  · show (upd h1.cell d _) d _ = _
    simp only [upd, ↓reduceIte]
    cases i with
    | zero => rw [Nat.add_zero, Nat.mod_eq_of_lt hnhlt, ite_eq_left rfl]; rfl
    | succ j =>
      simp only [List.length_cons] at hi
      rw [hshift j]
      have hne : (q1.head + j) % q1.cap ≠ nh := fun e => by
        rw [hnh'] at e; have := ring_inj (by omega) (by omega) e; omega
      rw [ite_eq_right hne, hc j (by omega)]; rfl
  · show (upd h1.cell d _) b = h.cell b
    simp only [upd, ite_eq_right (hb1 b hb hlt)]; exact (hframe b hb hlt).2

/-- `deque_pop_front` on a represented deque succeeds: none when empty,
    else the first element, with the rest represented. The heap is not
    changed. -/
theorem popFront_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) :
    ∃ r q', dqPopFront h q = some (r, q') ∧ r = es.head? ∧ DqRep h q' es.tail := by
  have hrl := (rep_len hr).1
  cases es with
  | nil => exact ⟨none, q, by simp [dqPopFront, hrl], rfl, hr⟩
  | cons y t =>
    have hle' := (rep_len hr).2
    simp only [List.length_cons] at hrl
    obtain ⟨d, hd, hlen, hle, hhd, hl, hsz, hc⟩ := rep_block hr (by omega)
    have hcap : 0 < q.cap := by omega
    have hhd' : q.head < q.cap := by omega
    have hy : h.cell d q.head = some y := by
      have := hc 0 (by simp); rw [Nat.add_zero, Nat.mod_eq_of_lt hhd'] at this; exact this
    have hload : loadB h q.buf q.head = some y := by
      simp only [hd, loadB, Option.bind_some, Heap.load, hl, hsz, true_and]; rw [ite_eq_left hhd']; exact hy
    refine ⟨some y, { q with head := (q.head + 1) % q.cap, len := q.len - 1 }, ?_, rfl,
      (rep_in (q := { q with head := (q.head + 1) % q.cap, len := q.len - 1 }) hd).mpr
        ⟨by simp; omega, by simp; omega, Or.inr (Nat.mod_lt _ hcap), hl, hsz, fun i hi => ?_⟩⟩
    · simp only [dqPopFront, show q.len ≠ 0 by omega, ↓reduceIte, hload, wrap_mod (show q.head + 1 < 2 * q.cap by omega)]
    · show h.cell d (((q.head + 1) % q.cap + i) % q.cap) = _
      rw [Nat.mod_add_mod, show q.head + 1 + i = q.head + (i + 1) by omega, hc (i + 1) (by simp at hi ⊢; omega)]
      rfl

/-- `deque_pop_back` on a represented deque succeeds: none when empty,
    else the last element, with the rest represented. The heap is not
    changed. -/
theorem popBack_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) :
    ∃ r q', dqPopBack h q = some (r, q') ∧ r = es.getLast? ∧ DqRep h q' es.dropLast := by
  have hrl := rep_len hr
  by_cases h0 : es = []
  · subst h0
    exact ⟨none, q, by simp [dqPopBack, hrl.1], rfl, hr⟩
  · have hpos : 0 < es.length := List.length_pos_iff.mpr h0
    have hcap : 0 < q.cap := by omega
    obtain ⟨d, hd, hlen, hle, hhd, hl, hsz, hc⟩ := rep_block hr hcap
    have hload : loadB h q.buf (wrap (q.head + (q.len - 1)) q.cap) = some es[es.length - 1] := by
      rw [wrap_mod (by omega), show q.len - 1 = es.length - 1 by omega]
      simp only [hd, loadB, Option.bind_some, Heap.load, hl, true_and]
      rw [ite_eq_left (by rw [hsz]; exact Nat.mod_lt _ hcap)]; exact hc _ (by omega)
    refine ⟨some es[es.length - 1], { q with len := q.len - 1 }, ?_, ?_,
      (rep_in (q := { q with len := q.len - 1 }) hd).mpr
        ⟨by simp; omega, by simp; omega, hhd, hl, hsz, fun i hi => ?_⟩⟩
    · simp only [dqPopBack, show q.len ≠ 0 by omega, ↓reduceIte, hload]
    · rw [List.getLast?_eq_getElem?, List.getElem?_eq_getElem (by omega)]
    · simp only [List.length_dropLast] at hi
      rw [List.getElem_dropLast]; exact hc i (by omega)

/-- `deque_get d idx` on a represented deque succeeds and answers the
    list's element `idx` (none outside it). The heap is not changed. -/
theorem get_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) (idx : Int) :
    dqGet h q idx = some (if 0 ≤ idx then es[idx.toNat]? else none) := by
  obtain ⟨hlen, hle⟩ := rep_len hr
  by_cases hout : idx < 0 ∨ (q.len : Int) ≤ idx
  · simp only [dqGet, hout, ↓reduceIte]
    congr 1
    split
    · rw [List.getElem?_eq_none (by omega)]
    · rfl
  · have hi : idx.toNat < es.length := by omega
    obtain ⟨d, hd, _, _, hhd, hl, hsz, hc⟩ := rep_block hr (by omega)
    have hlt : (q.head + idx.toNat) % q.cap < h.size d := by rw [hsz]; exact Nat.mod_lt _ (by omega)
    simp only [dqGet, hout, ↓reduceIte, hd, loadB, Option.bind_some,
      wrap_mod (show q.head + idx.toNat < 2 * q.cap by omega), Heap.load, hl, true_and]
    rw [ite_eq_left hlt, hc _ hi, ite_eq_left (by omega), List.getElem?_eq_getElem hi]; rfl

/-- `Deque_clone` stopped after any `k` of its copies (a panic in an
    element's `_clone`, AGORA-1083) holds exactly the first `k` elements'
    duplicates, in a block of its own (none for an empty deque's copy), with
    the copy's count `k`; the original is untouched. -/
theorem clone_prefix {h : Heap α} {q : Ctl} {es : List α} (dup : α → α) (hw : h.WF) (hr : DqRep h q es)
    (k : Nat) (hk : k ≤ q.len) :
    ∃ h' q', dqCloneTo dup h q k = some (h', q') ∧ DqRep h' q' ((es.take k).map dup) ∧ h'.WF ∧
      q'.buf = (if q.len = 0 then none else some h.nid) ∧ (∀ d, q'.buf = some d → q.buf ≠ some d) ∧
      DqRep h' q es ∧ ∀ b, b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  by_cases hq0 : q.len = 0
  · have hk0 : k = 0 := by omega
    subst hk0
    exact ⟨h, dqNew, by rw [dqCloneTo, ite_eq_left hq0], new_ok h, hw, by rw [ite_eq_left hq0]; rfl,
      (fun d hd => by cases hd), hr, fun _ _ => ⟨rfl, rfl⟩⟩
  obtain ⟨e2, hl1, hs1, hn1, hrest⟩ := alloc_spec h q.len
  obtain ⟨s, hb, hlen, hle, hhd, hl, hsz, hc⟩ := rep_block hr (by have := (rep_len hr).2; omega)
  have hbuf : s < h.nid := Nat.lt_of_not_le fun hc' => by rw [hw _ hc'] at hl; cases hl
  have hsd : s ≠ h.nid := by omega
  obtain ⟨hl1s, hs1s, hc1s⟩ := hrest s hsd
  obtain ⟨h2, ec, hlv, hsz2, hn2, hoth, hcell⟩ := copyRing_ok dup (hd := q.head) (c := q.cap) hsd k (h.alloc q.len).1
    (by rw [hl1s]; exact hl) hl1 (by rw [hs1]; omega) (fun i hi => by
      rw [hs1s, hc1s, hsz]
      refine ⟨by omega, Nat.mod_lt _ (by omega), ?_⟩
      rw [hc i (by omega)]; rfl)
  refine ⟨h2, ⟨some h.nid, q.len, 0, k⟩, ?_, ⟨by simp; omega, hk, Or.inr (show 0 < q.len by omega),
    by rw [hlv]; exact hl1, by rw [hsz2]; exact hs1, fun i hi => ?_⟩, ?_, by rw [ite_eq_right hq0],
    (fun d hd => by cases hd; rw [hb]; simp only [ne_eq, Option.some.injEq]; exact hsd),
    (rep_in hb).mpr
      ⟨hlen, hle, hhd, by rw [hlv, hl1s]; exact hl, by rw [hsz2, hs1s]; exact hsz, fun i hi => ?_⟩,
    fun b hb => ⟨?_, ?_⟩⟩
  · rw [dqCloneTo, ite_eq_right hq0, hb]; simp only [e2, ec, Option.map_some]
  · simp only [List.length_map, List.length_take] at hi
    show h2.cell h.nid ((0 + i) % q.len) = _
    rw [Nat.zero_add, Nat.mod_eq_of_lt (by omega), hcell i, ite_eq_left (by omega), hc1s, hc i (by omega)]
    simp
  · intro b hb; rw [hlv]; exact alloc_wf hw q.len b (by rw [hn1]; rw [hn2] at hb; exact hb)
  · rw [hoth s hsd, hc1s]; exact hc i hi
  · rw [hlv]; exact (hrest b (by omega)).1
  · rw [hoth b (by omega)]; exact (hrest b (by omega)).2.2

/-- `Deque_clone` on a represented deque succeeds: a copy of every
    element, duplicated, in a block of its own. -/
theorem clone_ok {h : Heap α} {q : Ctl} {es : List α} (dup : α → α) (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqClone dup h q = some (h', q') ∧ DqRep h' q' (es.map dup) ∧ h'.WF ∧
      (∀ d, q'.buf = some d → q.buf ≠ some d) ∧ DqRep h' q es := by
  obtain ⟨h', q', e, hr', hw', -, hne, hro, -⟩ := clone_prefix dup hw hr q.len (Nat.le_refl _)
  rw [(rep_len hr).1, List.take_length] at hr'
  exact ⟨h', q', e, hr', hw', hne, hro⟩

/-- The buffer's release succeeds on a represented deque, and after it no
    read or store reaches the block. With no block it changes nothing. -/
theorem free_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) :
    ∃ h', dqFree h q = some h' ∧
      (∀ d, q.buf = some d → h'.live d = false ∧ (∀ i, h'.load d i = none) ∧ h'.free d = none) ∧
      (q.buf = none → h' = h) ∧ ∀ b, q.buf ≠ some b → h'.live b = h.live b := by
  cases hb : q.buf with
  | none => exact ⟨h, by simp only [dqFree, freeB, hb], ⟨fun d hd => by simp at hd, fun _ => rfl, fun _ _ => rfl⟩⟩
  | some s =>
    have hl := ((rep_in hb).mp hr).2.2.2.1
    refine ⟨{ h with live := upd h.live s false }, by simp [dqFree, freeB, hb, Heap.free, hl],
      ⟨fun d hd => ?_, fun e => by simp at e, fun b hne => ?_⟩⟩
    · simp only [Option.some.injEq] at hd; subst hd; exact ⟨by simp [upd], fun i => by simp [Heap.load, upd], by simp [Heap.free, upd]⟩
    · have : b ≠ s := fun e => hne (by rw [e])
      simp [upd, this]

end DQ

end B
