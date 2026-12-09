module

public import B.Vec

@[expose] public section

/-!
# B15: `Deque`, the ring buffer (`stdlib/std/deque.nu`)

A `Deque A` keeps a control record `{ RawBlock buf  i cap  i head  i len }`
in a `Box` (B13). `buf` is a block of `cap` elements. The live ones are
`len` slots of it, starting at `head` and wrapping round the end:
element `i` sits in slot `(head + i) % cap`. `deque_new` starts with no
slots (`raw_block 0`). `__dq_ensure` makes room when the ring is full. It
allocates `cap * 2` slots (4 from empty) and copies the elements across
in logical order (head reset to 0), then the assignment
`= . c buf nb` frees the old block. `deque_push_back` stores at
`(head + len) % cap`. `deque_push_front` stores at `(head - 1 + cap) %
cap`, which becomes the head. `deque_pop_front` takes the element at
`head` (`mem_take`) and moves the head on by one. `deque_pop_back` takes
the one at `(head + len - 1) % cap`. `deque_get` (and `deque_front` /
`deque_back`, built on it) reads element `idx`. Below 0 or from `len`
on, it answers none. `Deque_clone` copies the elements, each duplicated
(`mem_dup`), into a fresh block in logical order. It counts each one in
the copy as it is stored. `deque_free` / `Deque_drop` free the buffer
once the elements are gone (`RawBlock`'s drop).

The model runs that code on the provenance heap of `B/Vec.lean` and
relates a control record to the list of elements it represents
(`DqRep`): the count is the list's length, at most `cap`, the head is a
slot of the ring, the buffer is live with `cap` slots, and slot
`(head + i) % cap` holds element `i`. Every operation on a represented
deque succeeds. It touches only its own buffer, or a fresh one and the
old one's release. It represents the list the operation means: `es ++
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

/-- A deque's control record. -/
structure Ctl where
  buf : Nat
  cap : Nat
  head : Nat
  len : Nat

/-- `q` holds `es`: element `i` is in slot `(head + i) % cap` of the live
    buffer of `cap` slots. -/
def DqRep (h : Heap α) (q : Ctl) (es : List α) : Prop :=
  q.len = es.length ∧ q.len ≤ q.cap ∧ (q.cap = 0 ∨ q.head < q.cap) ∧ h.live q.buf = true ∧
    h.size q.buf = q.cap ∧ ∀ i (hi : i < es.length), h.cell q.buf ((q.head + i) % q.cap) = some es[i]

/-- Two elements of the ring never share a slot. -/
theorem ring_inj {c h a b : Nat} (ha : a < c) (hb : b < c) (e : (h + a) % c = (h + b) % c) : a = b := by
  rcases Nat.lt_trichotomy a b with hab | hab | hab
  · have := Nat.sub_mod_eq_zero_of_mod_eq e.symm
    rw [show h + b - (h + a) = b - a by omega, Nat.mod_eq_of_lt (by omega)] at this; omega
  · exact hab
  · have := Nat.sub_mod_eq_zero_of_mod_eq e
    rw [show h + a - (h + b) = a - b by omega, Nat.mod_eq_of_lt (by omega)] at this; omega

/-- The copy loop of `__dq_ensure` (`g` the identity) and of `Deque_clone`
    (`g` = `mem_dup`): slot `k` of `d` gets element `k` of the ring at
    `s`, for the first `k` elements. -/
def copyRing (g : α → α) (h : Heap α) (s d hd c : Nat) : Nat → Option (Heap α)
  | 0 => some h
  | k + 1 =>
    match copyRing g h s d hd c k with
    | none => none
    | some h1 =>
      match h1.load s ((hd + k) % c) with
      | none => none
      | some x => h1.store d k (g x)

/-- `deque_new`: an empty ring with no slots (`raw_block 0`). -/
def dqNew (h : Heap α) : Heap α × Ctl :=
  ((h.alloc 0).1, ⟨(h.alloc 0).2, 0, 0, 0⟩)

/-- `__dq_ensure`: nothing while there is a free slot; else a block of
    twice the slots (4 from none), the elements copied in order, the old
    block freed. -/
def dqEnsure (h : Heap α) (q : Ctl) : Option (Heap α × Ctl) :=
  if q.len < q.cap then some (h, q) else
  match copyRing id (h.alloc (if q.cap = 0 then 4 else 2 * q.cap)).1 q.buf
      (h.alloc (if q.cap = 0 then 4 else 2 * q.cap)).2 q.head q.cap q.len with
  | none => none
  | some h2 => (h2.free q.buf).map fun h3 =>
      (h3, ⟨(h.alloc (if q.cap = 0 then 4 else 2 * q.cap)).2, if q.cap = 0 then 4 else 2 * q.cap, 0, q.len⟩)

/-- `deque_push_back`. -/
def dqPushBack (h : Heap α) (q : Ctl) (x : α) : Option (Heap α × Ctl) :=
  match dqEnsure h q with
  | none => none
  | some (h1, q1) =>
    (h1.store q1.buf ((q1.head + q1.len) % q1.cap) x).map fun h2 => (h2, { q1 with len := q1.len + 1 })

/-- `deque_push_front`: the slot before the head, `(head - 1 + cap) % cap`,
    becomes the head. -/
def dqPushFront (h : Heap α) (q : Ctl) (x : α) : Option (Heap α × Ctl) :=
  match dqEnsure h q with
  | none => none
  | some (h1, q1) =>
    (h1.store q1.buf ((q1.head + q1.cap - 1) % q1.cap) x).map fun h2 =>
      (h2, { q1 with head := (q1.head + q1.cap - 1) % q1.cap, len := q1.len + 1 })

/-- `deque_pop_front`: none when empty; else the element at `head`, moved
    out, and the head one slot on. -/
def dqPopFront (h : Heap α) (q : Ctl) : Option (Option α × Ctl) :=
  if q.len = 0 then some (none, q) else
  match h.load q.buf q.head with
  | some x => some (some x, { q with head := (q.head + 1) % q.cap, len := q.len - 1 })
  | none => none

/-- `deque_pop_back`: none when empty; else the element at
    `(head + len - 1) % cap`, moved out. -/
def dqPopBack (h : Heap α) (q : Ctl) : Option (Option α × Ctl) :=
  if q.len = 0 then some (none, q) else
  match h.load q.buf ((q.head + (q.len - 1)) % q.cap) with
  | some x => some (some x, { q with len := q.len - 1 })
  | none => none

/-- `deque_get d idx`: none outside `[0, len)`, else element `idx`. -/
def dqGet (h : Heap α) (q : Ctl) (idx : Int) : Option (Option α) :=
  if idx < 0 ∨ (q.len : Int) ≤ idx then some none else
  (h.load q.buf ((q.head + idx.toNat) % q.cap)).map some

/-- `Deque_clone` after `k` of its copies: a block of `len` slots, the
    first `k` elements duplicated into it in order, the copy's count `k`. -/
def dqCloneTo (dup : α → α) (h : Heap α) (q : Ctl) (k : Nat) : Option (Heap α × Ctl) :=
  (copyRing dup (h.alloc q.len).1 q.buf (h.alloc q.len).2 q.head q.cap k).map fun h2 =>
    (h2, ⟨(h.alloc q.len).2, q.len, 0, k⟩)

/-- `Deque_clone`: all `len` copies. -/
def dqClone (dup : α → α) (h : Heap α) (q : Ctl) : Option (Heap α × Ctl) := dqCloneTo dup h q q.len

/-- `deque_free` / `Deque_drop`, once the elements are gone: the buffer
    freed (`RawBlock`'s drop). -/
def dqFree (h : Heap α) (q : Ctl) : Option (Heap α) := h.free q.buf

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
    (∀ i, i < k → (hd + i) % c < h.size s ∧ (h.cell s ((hd + i) % c)).isSome) →
    ∃ h', copyRing g h s d hd c k = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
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
    obtain ⟨hlt, hsome⟩ := hsrc k (by omega)
    obtain ⟨x, hx⟩ := Option.isSome_iff_exists.mp hsome
    have hload : h1.load s ((hd + k) % c) = some x := by
      simp only [Heap.load, hlv, hls, hsz, true_and]; rw [ite_eq_left hlt, hoth s hsd]; exact hx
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

/-- A represented deque's slots: element `i`'s slot is in the buffer and
    holds it. -/
theorem rep_slot {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) (i : Nat) (hi : i < es.length) :
    (q.head + i) % q.cap < h.size q.buf ∧ h.cell q.buf ((q.head + i) % q.cap) = some es[i] := by
  obtain ⟨hl, hle, _, _, hsz, hc⟩ := hr
  exact ⟨by rw [hsz]; exact Nat.mod_lt _ (by omega), hc i hi⟩

theorem new_ok {h : Heap α} (hw : h.WF) :
    DqRep (dqNew h).1 (dqNew h).2 [] ∧ (dqNew h).1.WF ∧ (dqNew h).2.buf = h.nid := by
  obtain ⟨-, hl, hs, -, -⟩ := alloc_spec h 0
  exact ⟨⟨rfl, Nat.le_refl _, Or.inl rfl, hl, hs, fun i hi => absurd hi (by simp)⟩, alloc_wf hw 0, rfl⟩

/-- `__dq_ensure` on a represented deque succeeds and leaves a free slot.
    It keeps the elements; when it grows, they move to the fresh block
    `h.nid` and the old block is freed. No other block changes. -/
theorem ensure_ok {h : Heap α} {q : Ctl} {es : List α} (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqEnsure h q = some (h', q') ∧ DqRep h' q' es ∧ q'.len < q'.cap ∧ h'.WF ∧
      (q' = q ∧ h' = h ∨ q'.buf = h.nid ∧ h'.live q.buf = false) ∧
      ∀ b, b ≠ q.buf → b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  by_cases hfree : q.len < q.cap
  · exact ⟨h, q, by simp [dqEnsure, hfree], hr, hfree, hw, Or.inl ⟨rfl, rfl⟩, fun _ _ _ => ⟨rfl, rfl⟩⟩
  · obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr
    have heq : q.len = q.cap := by omega
    have hbuf : q.buf < h.nid := Nat.lt_of_not_le fun hc' => by rw [hw _ hc'] at hl; cases hl
    generalize hnc : (if q.cap = 0 then 4 else 2 * q.cap) = nc
    have hnc' : q.len < nc := by rw [← hnc]; split <;> omega
    obtain ⟨e2, hl1, hs1, hn1, hrest⟩ := alloc_spec h nc
    have hsd : q.buf ≠ h.nid := by omega
    obtain ⟨hl1s, hs1s, hc1s⟩ := hrest q.buf hsd
    obtain ⟨h2, ec, hlv, hsz2, hn2, hoth, hcell⟩ := copyRing_ok id hsd q.len (h.alloc nc).1
      (by rw [hl1s]; exact hl) hl1 (by rw [hs1]; omega) (fun i hi => by
        rw [hs1s, hc1s, hsz]
        refine ⟨Nat.mod_lt _ (by omega), ?_⟩
        rw [hc i (by omega)]; rfl)
    have hfr : h2.free q.buf = some { h2 with live := upd h2.live q.buf false } := by
      simp [Heap.free, hlv, hl1s, hl]
    refine ⟨{ h2 with live := upd h2.live q.buf false }, ⟨h.nid, nc, 0, q.len⟩, ?_,
      ⟨hlen, show q.len ≤ nc by omega, Or.inr (show 0 < nc by omega), ?_, ?_, fun i hi => ?_⟩, hnc', ?_, Or.inr ⟨rfl, by simp [upd]⟩,
      fun b hb hlt => ⟨?_, ?_⟩⟩
    · simp only [dqEnsure, hfree, ↓reduceIte, hnc, e2, ec, hfr, Option.map_some]
    · show (upd h2.live q.buf false) h.nid = true
      simp only [upd, ite_eq_right (Ne.symm hsd)]; rw [hlv]; exact hl1
    · rw [hsz2]; exact hs1
    · show h2.cell h.nid ((0 + i) % nc) = _
      rw [Nat.zero_add, Nat.mod_eq_of_lt (by omega), hcell i, ite_eq_left (by omega), hc1s, hc i hi]; rfl
    · intro b hb
      show (upd h2.live q.buf false) b = false
      simp only [upd]; split
      · rfl
      · rw [hlv]; exact alloc_wf hw nc b (by rw [hn1]; rw [hn2] at hb; exact hb)
    · show (upd h2.live q.buf false) b = h.live b
      simp only [upd, ite_eq_right hb]; rw [hlv]; exact ((hrest b (by omega)).1)
    · rw [hoth b (by omega)]; exact (hrest b (by omega)).2.2

/-- `deque_push_back` on a represented deque succeeds and represents
    `es ++ [x]`. Only its own buffer changes, or a fresh one and the old
    one's release. -/
theorem pushBack_ok {h : Heap α} {q : Ctl} {es : List α} (x : α) (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqPushBack h q x = some (h', q') ∧ DqRep h' q' (es ++ [x]) ∧ h'.WF ∧
      ∀ b, b ≠ q.buf → b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  obtain ⟨h1, q1, e1, hr1, hfree, hw1, hwhich, hframe⟩ := ensure_ok hw hr
  obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr1
  have hp : (q1.head + q1.len) % q1.cap < h1.size q1.buf := by rw [hsz]; exact Nat.mod_lt _ (by omega)
  have hin : h1.live q1.buf = true ∧ (q1.head + q1.len) % q1.cap < h1.size q1.buf := ⟨hl, hp⟩
  have hb1 : ∀ b, b ≠ q.buf → b < h.nid → b ≠ q1.buf := by
    intro b hb hlt e; rcases hwhich with ⟨rfl, -⟩ | ⟨e', -⟩
    · exact hb e
    · omega
  refine ⟨{ h1 with cell := upd h1.cell q1.buf (upd (h1.cell q1.buf) ((q1.head + q1.len) % q1.cap) (some x)) },
    { q1 with len := q1.len + 1 }, ?_, ⟨by simp [hlen], by simp; omega, hhd, hl, hsz, fun i hi => ?_⟩,
    fun b hb => hw1 b hb, fun b hb hlt => ⟨(hframe b hb hlt).1, ?_⟩⟩
  · simp only [dqPushBack, e1, Heap.store, hin, and_self, ↓reduceIte, Option.map_some]
  · show (upd h1.cell q1.buf _) q1.buf _ = _
    simp only [upd, ↓reduceIte]
    simp only [List.length_append, List.length_singleton] at hi
    by_cases hil : i = es.length
    · subst hil; rw [ite_eq_left (by rw [hlen])]; simp
    · have hne : (q1.head + i) % q1.cap ≠ (q1.head + q1.len) % q1.cap := fun e =>
        hil (by have := ring_inj (by omega) (by omega) e; omega)
      rw [ite_eq_right hne, hc i (by omega), List.getElem_append_left (by omega)]
  · show (upd h1.cell q1.buf _) b = h.cell b
    simp only [upd, ite_eq_right (hb1 b hb hlt)]; exact (hframe b hb hlt).2

/-- `deque_push_front` on a represented deque succeeds and represents
    `x :: es`. Only its own buffer changes, or a fresh one and the old
    one's release. -/
theorem pushFront_ok {h : Heap α} {q : Ctl} {es : List α} (x : α) (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqPushFront h q x = some (h', q') ∧ DqRep h' q' (x :: es) ∧ h'.WF ∧
      ∀ b, b ≠ q.buf → b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  obtain ⟨h1, q1, e1, hr1, hfree, hw1, hwhich, hframe⟩ := ensure_ok hw hr
  obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr1
  have hcap : 0 < q1.cap := by omega
  generalize hnh : (q1.head + q1.cap - 1) % q1.cap = nh
  have hnhlt : nh < q1.cap := by rw [← hnh]; exact Nat.mod_lt _ hcap
  have hin : h1.live q1.buf = true ∧ nh < h1.size q1.buf := ⟨hl, by rw [hsz]; exact hnhlt⟩
  have hb1 : ∀ b, b ≠ q.buf → b < h.nid → b ≠ q1.buf := by
    intro b hb hlt e; rcases hwhich with ⟨rfl, -⟩ | ⟨e', -⟩
    · exact hb e
    · omega
  -- slot `j + 1` from the new head is slot `j` from the old one
  have hshift : ∀ j, (nh + (j + 1)) % q1.cap = (q1.head + j) % q1.cap := by
    intro j; rw [← hnh, Nat.mod_add_mod, show q1.head + q1.cap - 1 + (j + 1) = q1.head + j + q1.cap by omega,
      Nat.add_mod_right]
  have hnh' : nh = (q1.head + (q1.cap - 1)) % q1.cap := by rw [← hnh]; congr 1; omega
  refine ⟨{ h1 with cell := upd h1.cell q1.buf (upd (h1.cell q1.buf) nh (some x)) },
    { q1 with head := nh, len := q1.len + 1 }, ?_, ⟨by simp [hlen], by simp; omega, Or.inr hnhlt, hl, hsz,
      fun i hi => ?_⟩, fun b hb => hw1 b hb, fun b hb hlt => ⟨(hframe b hb hlt).1, ?_⟩⟩
  · simp only [dqPushFront, e1, hnh, Heap.store, hin, and_self, ↓reduceIte, Option.map_some]
  · show (upd h1.cell q1.buf _) q1.buf _ = _
    simp only [upd, ↓reduceIte]
    cases i with
    | zero => rw [Nat.add_zero, Nat.mod_eq_of_lt hnhlt, ite_eq_left rfl]; rfl
    | succ j =>
      simp only [List.length_cons] at hi
      rw [hshift j]
      have hne : (q1.head + j) % q1.cap ≠ nh := fun e => by
        rw [hnh'] at e; have := ring_inj (by omega) (by omega) e; omega
      rw [ite_eq_right hne, hc j (by omega)]; rfl
  · show (upd h1.cell q1.buf _) b = h.cell b
    simp only [upd, ite_eq_right (hb1 b hb hlt)]; exact (hframe b hb hlt).2

/-- `deque_pop_front` on a represented deque succeeds: none when empty,
    else the first element, with the rest represented. The heap is not
    changed. -/
theorem popFront_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) :
    ∃ r q', dqPopFront h q = some (r, q') ∧ r = es.head? ∧ DqRep h q' es.tail := by
  obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr
  cases es with
  | nil => exact ⟨none, q, by simp [dqPopFront, hlen], rfl, ⟨hlen, hle, hhd, hl, hsz, fun i hi => by simp at hi⟩⟩
  | cons y t =>
    simp only [List.length_cons] at hlen
    have hcap : 0 < q.cap := by omega
    have hhd' : q.head < q.cap := by omega
    have hy : h.cell q.buf q.head = some y := by
      have := hc 0 (by simp); rw [Nat.add_zero, Nat.mod_eq_of_lt hhd'] at this; exact this
    have hload : h.load q.buf q.head = some y := by
      simp only [Heap.load, hl, hsz, true_and]; rw [ite_eq_left hhd']; exact hy
    refine ⟨some y, { q with head := (q.head + 1) % q.cap, len := q.len - 1 }, ?_, rfl,
      ⟨by simp; omega, by simp; omega, Or.inr (Nat.mod_lt _ hcap), hl, hsz, fun i hi => ?_⟩⟩
    · simp only [dqPopFront, show q.len ≠ 0 by omega, ↓reduceIte, hload]
    · show h.cell q.buf (((q.head + 1) % q.cap + i) % q.cap) = _
      rw [Nat.mod_add_mod, show q.head + 1 + i = q.head + (i + 1) by omega, hc (i + 1) (by simp at hi ⊢; omega)]
      rfl

/-- `deque_pop_back` on a represented deque succeeds: none when empty,
    else the last element, with the rest represented. The heap is not
    changed. -/
theorem popBack_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) :
    ∃ r q', dqPopBack h q = some (r, q') ∧ r = es.getLast? ∧ DqRep h q' es.dropLast := by
  obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr
  by_cases h0 : es = []
  · subst h0
    exact ⟨none, q, by simp [dqPopBack, hlen], rfl, ⟨hlen, hle, hhd, hl, hsz, fun i hi => by simp at hi⟩⟩
  · have hpos : 0 < es.length := List.length_pos_iff.mpr h0
    have hcap : 0 < q.cap := by omega
    have hload : h.load q.buf ((q.head + (q.len - 1)) % q.cap) = some es[es.length - 1] := by
      rw [show q.len - 1 = es.length - 1 by omega]
      simp only [Heap.load, hl, true_and]
      rw [ite_eq_left (by rw [hsz]; exact Nat.mod_lt _ hcap)]; exact hc _ (by omega)
    refine ⟨some es[es.length - 1], { q with len := q.len - 1 }, ?_, ?_,
      ⟨by simp; omega, by simp; omega, hhd, hl, hsz, fun i hi => ?_⟩⟩
    · simp only [dqPopBack, show q.len ≠ 0 by omega, ↓reduceIte, hload]
    · rw [List.getLast?_eq_getElem?, List.getElem?_eq_getElem (by omega)]
    · simp only [List.length_dropLast] at hi
      rw [List.getElem_dropLast]; exact hc i (by omega)

/-- `deque_get d idx` on a represented deque succeeds and answers the
    list's element `idx` (none outside it). The heap is not changed. -/
theorem get_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) (idx : Int) :
    dqGet h q idx = some (if 0 ≤ idx then es[idx.toNat]? else none) := by
  obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr
  by_cases hout : idx < 0 ∨ (q.len : Int) ≤ idx
  · simp only [dqGet, hout, ↓reduceIte]
    congr 1
    split
    · rw [List.getElem?_eq_none (by omega)]
    · rfl
  · have hi : idx.toNat < es.length := by omega
    have hlt : (q.head + idx.toNat) % q.cap < h.size q.buf := by rw [hsz]; exact Nat.mod_lt _ (by omega)
    simp only [dqGet, hout, ↓reduceIte, Heap.load, hl, true_and]
    rw [ite_eq_left hlt, hc _ hi, ite_eq_left (by omega), List.getElem?_eq_getElem hi]; rfl

/-- `Deque_clone` stopped after any `k` of its copies (a panic in an
    element's `_clone`, AGORA-1083) holds exactly the first `k` elements'
    duplicates, in a block of its own, with the copy's count `k`; the
    original is untouched. -/
theorem clone_prefix {h : Heap α} {q : Ctl} {es : List α} (dup : α → α) (hw : h.WF) (hr : DqRep h q es)
    (k : Nat) (hk : k ≤ q.len) :
    ∃ h' q', dqCloneTo dup h q k = some (h', q') ∧ DqRep h' q' ((es.take k).map dup) ∧ h'.WF ∧
      q'.buf = h.nid ∧ q'.buf ≠ q.buf ∧ DqRep h' q es ∧
      ∀ b, b < h.nid → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  obtain ⟨hlen, hle, hhd, hl, hsz, hc⟩ := hr
  have hbuf : q.buf < h.nid := Nat.lt_of_not_le fun hc' => by rw [hw _ hc'] at hl; cases hl
  obtain ⟨e2, hl1, hs1, hn1, hrest⟩ := alloc_spec h q.len
  have hsd : q.buf ≠ h.nid := by omega
  obtain ⟨hl1s, hs1s, hc1s⟩ := hrest q.buf hsd
  obtain ⟨h2, ec, hlv, hsz2, hn2, hoth, hcell⟩ := copyRing_ok dup hsd k (h.alloc q.len).1
    (by rw [hl1s]; exact hl) hl1 (by rw [hs1]; omega) (fun i hi => by
      rw [hs1s, hc1s, hsz]
      refine ⟨Nat.mod_lt _ (by omega), ?_⟩
      rw [hc i (by omega)]; rfl)
  refine ⟨h2, ⟨h.nid, q.len, 0, k⟩, ?_, ⟨by simp; omega, hk, ?_, by rw [hlv]; exact hl1,
    by rw [hsz2]; exact hs1, fun i hi => ?_⟩, ?_, rfl, Ne.symm hsd,
    ⟨hlen, hle, hhd, by rw [hlv, hl1s]; exact hl, by rw [hsz2, hs1s]; exact hsz, fun i hi => ?_⟩,
    fun b hb => ⟨?_, ?_⟩⟩
  · simp only [dqCloneTo, e2, ec, Option.map_some]
  · by_cases hq0 : q.len = 0
    · exact Or.inl hq0
    · exact Or.inr (show 0 < q.len by omega)
  · simp only [List.length_map, List.length_take] at hi
    show h2.cell h.nid ((0 + i) % q.len) = _
    rw [Nat.zero_add, Nat.mod_eq_of_lt (by omega), hcell i, ite_eq_left (by omega), hc1s, hc i (by omega)]
    simp
  · intro b hb; rw [hlv]; exact alloc_wf hw q.len b (by rw [hn1]; rw [hn2] at hb; exact hb)
  · rw [hoth q.buf hsd, hc1s]; exact hc i hi
  · rw [hlv]; exact (hrest b (by omega)).1
  · rw [hoth b (by omega)]; exact (hrest b (by omega)).2.2

/-- `Deque_clone` on a represented deque succeeds: a copy of every
    element, duplicated, in a block of its own. -/
theorem clone_ok {h : Heap α} {q : Ctl} {es : List α} (dup : α → α) (hw : h.WF) (hr : DqRep h q es) :
    ∃ h' q', dqClone dup h q = some (h', q') ∧ DqRep h' q' (es.map dup) ∧ h'.WF ∧ q'.buf ≠ q.buf ∧
      DqRep h' q es := by
  obtain ⟨h', q', e, hr', hw', -, hne, hro, -⟩ := clone_prefix dup hw hr q.len (Nat.le_refl _)
  rw [hr.1, List.take_length] at hr'
  exact ⟨h', q', e, hr', hw', hne, hro⟩

/-- The buffer's release succeeds on a represented deque, and after it no
    read or store reaches the block. -/
theorem free_ok {h : Heap α} {q : Ctl} {es : List α} (hr : DqRep h q es) :
    ∃ h', dqFree h q = some h' ∧ h'.live q.buf = false ∧ (∀ i, h'.load q.buf i = none) ∧
      h'.free q.buf = none ∧ ∀ b, b ≠ q.buf → h'.live b = h.live b := by
  refine ⟨{ h with live := upd h.live q.buf false }, by simp [dqFree, Heap.free, hr.2.2.2.1], by simp [upd],
    fun i => by simp [Heap.load, upd], by simp [Heap.free, upd], fun b hb => by simp [upd, hb]⟩

end DQ

end B
