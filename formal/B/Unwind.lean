module

public import B.Map

@[expose] public section

/-!
# B11: a caller's closure that panics part-way through a library move (AGORA-1063)

Some library routines call the caller's closure while they move the
container's elements bitwise: `sort_by`'s comparator, `btree_remove`'s
comparator, `map_set` / `set_add`'s `hash_fn` while the table is rehashed,
`map_clone_with`'s `clone_k` / `clone_v`. The closure may panic, and a
`recover` frame above may catch it; the unwind then drops the container as
it is at that call (A2's unwind drops each binding's value once). So the
obligation on each routine is a property of the state at every call of
the closure, not only of the state at the end:

> whenever the caller's closure runs, the container holds each of its
> elements exactly once and its counts are right.

Each model below records the state at each call (its *trace*); the
closure is an arbitrary function (its answers are any answers), and a
panic at the k-th call leaves the k-th state of the trace. The theorems
say every state of the trace — and the state at the end — is one the
container's drop takes, each element once:

* `__sort_insertion` (`insertion_ok`): `x` sinks by swaps with its left
  neighbour, so the slice is a permutation of its input at every
  comparison;
* `__sort_merge_tail` (`merge_ok`): the elements not yet merged are the
  left run's unmoved prefix and the right run's prefix in the block; the
  hole between them is exactly the block's prefix long, and the hole
  record's drop (`SortMergeHole_drop`) copies the block's prefix into it,
  so the Vec holds a permutation of its input at every comparison;
* `__map_grow` / `__set_grow` (`grow_commit_ok`): the new table is built
  aside and installed last, so at every `hash_fn` call the map's table is
  the old one, every entry once, its count right; on completion the
  installed table is `grow_ok`'s;
* `map_clone_with` (`clone_ok`): a slot's state is written only once its
  key and value are stored, so a slot the clone's drop reads as occupied
  always holds a key and a value, and the count is the number of such
  slots, at every call of `clone_k` / `clone_v`;
* `btree_remove` (`remove_ok`): the comparator runs only before anything
  of the tree moves; the predecessor or successor leaves its subtree by a
  descent that compares nothing (`__bt_pop_max` / `__bt_pop_min`), so at
  every comparison the tree's entries are its entries before the call,
  each once.
-/

namespace B

/-! ### A trace whose every state is a permutation of the input -/

/-- A run of a routine over a list: the states at the closure's calls, and
    the state at the end. Every one is a permutation of `l`. -/
def PermRun {α : Type} (l : List α) (r : List (List α) × List α) : Prop :=
  (∀ s ∈ r.1, s.Perm l) ∧ r.2.Perm l

theorem PermRun.trans {α : Type} {l : List α} {t1 t2 : List (List α)} {l1 l2 : List α}
    (h1 : PermRun l (t1, l1)) (h2 : PermRun l1 (t2, l2)) : PermRun l (t1 ++ t2, l2) := by
  refine ⟨fun s hs => ?_, h2.2.trans h1.2⟩
  rcases List.mem_append.mp hs with hs | hs
  · exact h1.1 s hs
  · exact (h2.1 s hs).trans h1.2

/-! ### `__sort_insertion`: `x` sinks by swaps -/

/-- Swap the elements at `j` and `j + 1`:
    `= . data j+1 . data j` then `= . data j x`, where `x` is
    `data[j+1]`'s bit copy. -/
def swapAdj {α : Type} (l : List α) (j : Nat) : List α :=
  match l.drop j with
  | a :: b :: rest => l.take j ++ b :: a :: rest
  | _ => l

theorem swapAdj_perm {α : Type} (l : List α) (j : Nat) : (swapAdj l j).Perm l := by
  unfold swapAdj
  split
  · rename_i a b rest h
    have hl : l = l.take j ++ a :: b :: rest := by rw [← h, List.take_append_drop]
    conv => rhs; rw [hl]
    exact List.Perm.append_left _ (List.Perm.swap a b rest)
  · exact List.Perm.refl _

theorem swapAdj_length {α : Type} (l : List α) (j : Nat) : (swapAdj l j).length = l.length :=
  (swapAdj_perm l j).length_eq

/-- The inner loop: `x` is at slot `j + 1`. The comparison of its left
    neighbour with it is a call of the closure `gt` (the trace records the
    slice there); when the neighbour is greater they swap and `x` goes on
    from slot `j`. (`gt a b` is `cmp a b > 0`.) -/
def sink {α : Type} (gt : α → α → Bool) : Nat → List α → List (List α) × List α
  | 0, l => ([], l)
  | j + 1, l =>
    match l[j]?, l[j + 1]? with
    | some a, some b =>
      if gt a b then
        let r := sink gt j (swapAdj l j)
        (l :: r.1, r.2)
      else ([l], l)
    | _, _ => ([], l)

theorem sink_ok {α : Type} (gt : α → α → Bool) : ∀ j (l : List α), PermRun l (sink gt j l) := by
  intro j
  induction j with
  | zero => intro l; exact ⟨(fun _ h => nomatch h), List.Perm.refl _⟩
  | succ j ih =>
    intro l
    unfold sink
    split
    · rename_i a b _ _
      split
      · obtain ⟨h1, h2⟩ := ih (swapAdj l j)
        refine ⟨fun s hs => ?_, h2.trans (swapAdj_perm l j)⟩
        rcases List.mem_cons.mp hs with hs | hs
        · subst hs; exact List.Perm.refl _
        · exact (h1 s hs).trans (swapAdj_perm l j)
      · exact ⟨fun s hs => by simp at hs; subst hs; exact List.Perm.refl _, List.Perm.refl _⟩
    · exact ⟨(fun _ h => nomatch h), List.Perm.refl _⟩

/-- The outer loop: slots `i`, `i + 1`, … of the slice, each sunk in turn
    (`fuel` bounds the slots left). -/
def insLoop {α : Type} (gt : α → α → Bool) : Nat → Nat → List α → List (List α) × List α
  | _, 0, l => ([], l)
  | i, f + 1, l =>
    if i < l.length then
      let r1 := sink gt i l
      let r2 := insLoop gt (i + 1) f r1.2
      (r1.1 ++ r2.1, r2.2)
    else ([], l)

theorem insLoop_ok {α : Type} (gt : α → α → Bool) : ∀ f i (l : List α), PermRun l (insLoop gt i f l) := by
  intro f
  induction f with
  | zero => intro _ l; exact ⟨(fun _ h => nomatch h), List.Perm.refl _⟩
  | succ f ih =>
    intro i l
    unfold insLoop
    split
    · exact PermRun.trans (sink_ok gt i l) (ih (i + 1) _)
    · exact ⟨(fun _ h => nomatch h), List.Perm.refl _⟩

/-- `__sort_insertion` over a slice `l` (`data[lo..=hi]`). -/
def insertion {α : Type} (gt : α → α → Bool) (l : List α) : List (List α) × List α :=
  insLoop gt 1 l.length l

/-- At every comparison `__sort_insertion` makes, and at its end, the slice
    holds a permutation of its input: a comparator that panics at any call
    leaves the Vec one its drop takes, each element once. -/
theorem insertion_ok {α : Type} (gt : α → α → Bool) (l : List α) : PermRun l (insertion gt l) :=
  insLoop_ok gt _ _ l

/-! ### `__sort_merge_tail`: the hole and its record

`data[0..run)` and `data[run..n)` are sorted runs `L` and `R`; `R` is copied
bitwise to the block `bp`. Merging from the back, the state is the left
run's unmoved prefix `data[0..=i]`, the block's prefix `bp[0..=j]` (the
right-run elements not yet placed), and the merged suffix `data[k+1..n)`;
the slots `data[i+1..=k]` between are the hole, holding nothing of their
own. The model keeps the three parts as lists, and the code's indices
beside them. -/

/-- The merge's state: the three parts and the code's `i`, `j`, `k`. -/
structure MState (α : Type) where
  left : List α
  right : List α
  out : List α
  i : Int
  j : Int
  k : Int

/-- What the Vec holds once the hole record's drop has copied
    `bp[0 ..= j]` to `data[i+1 ..]`: the unmoved left part, the block's
    prefix, the merged suffix. -/
def MState.fill {α : Type} (s : MState α) : List α := s.left ++ s.right ++ s.out

/-- The code's indices name the parts: `data[0..=i]` is `left`,
    `bp[0..=j]` is `right`, the hole is `data[i+1 ..= i+j+1]` — the record's
    drop copies `j + 1` elements to `data + i + 1` — and `data[k+1..)` is
    `out`, from `k = i + j + 1` on. -/
def MState.Idx {α : Type} (s : MState α) : Prop :=
  s.i + 1 = s.left.length ∧ s.j + 1 = s.right.length ∧ s.k = s.i + s.j + 1

/-- One step of the loop `~ >= j 0`: when `i ≥ 0`, the comparison of
    `data[i]` with `bp[j]` is a call of the closure; `data[k]` gets the
    greater (the left one when the comparator says it is greater). -/
def mstep {α : Type} (gt : α → α → Bool) (s : MState α) (a b : α) (lrest rrest : List α) :
    MState α :=
  if gt a b then { s with left := lrest, out := a :: s.out, i := s.i - 1, k := s.k - 1 }
  else { s with right := rrest, out := b :: s.out, j := s.j - 1, k := s.k - 1 }

/-- The merge loop (`fuel` bounds the steps): the trace records the filled
    Vec at each comparison. -/
def mloop {α : Type} (gt : α → α → Bool) : Nat → MState α → List (List α) × MState α
  | 0, s => ([], s)
  | f + 1, s =>
    match s.right.reverse with
    | [] => ([], s)
    | b :: rrev =>
      match s.left.reverse with
      | [] =>
        -- `i < 0`: no comparison; `data[k]` gets `bp[j]`.
        let s1 := { s with right := rrev.reverse, out := b :: s.out, j := s.j - 1, k := s.k - 1 }
        mloop gt f s1
      | a :: lrev =>
        let r := mloop gt f (mstep gt s a b lrev.reverse rrev.reverse)
        (s.fill :: r.1, r.2)

theorem mstep_fill {α : Type} (gt : α → α → Bool) (s : MState α) {a b : α} {lrev rrev : List α}
    (hl : s.left.reverse = a :: lrev) (hr : s.right.reverse = b :: rrev) :
    (mstep gt s a b lrev.reverse rrev.reverse).fill.Perm s.fill := by
  have hl' : s.left = lrev.reverse ++ [a] := by
    rw [← List.reverse_reverse s.left, hl]; simp
  have hr' : s.right = rrev.reverse ++ [b] := by
    rw [← List.reverse_reverse s.right, hr]; simp
  unfold mstep MState.fill
  split
  · -- lrev' ++ (rrev' ++ [b]) ++ a :: out  is a permutation of  lrev' ++ [a] ++ (rrev' ++ [b]) ++ out
    show List.Perm (lrev.reverse ++ s.right ++ a :: s.out) (s.left ++ s.right ++ s.out)
    rw [hl']
    simp only [List.append_assoc, List.singleton_append]
    refine List.Perm.append_left _ ?_
    exact List.perm_middle
  · show List.Perm (s.left ++ rrev.reverse ++ b :: s.out) (s.left ++ s.right ++ s.out)
    rw [hr']
    simp

theorem mstep_idx {α : Type} (gt : α → α → Bool) (s : MState α) {a b : α} {lrev rrev : List α}
    (hl : s.left.reverse = a :: lrev) (hr : s.right.reverse = b :: rrev) (hi : s.Idx) :
    (mstep gt s a b lrev.reverse rrev.reverse).Idx := by
  have hll : s.left.length = lrev.length + 1 := by
    rw [← List.length_reverse, hl]; simp
  have hrl : s.right.length = rrev.length + 1 := by
    rw [← List.length_reverse (as := s.right), hr]; simp
  obtain ⟨h1, h2, h3⟩ := hi
  unfold mstep MState.Idx
  split <;> simp only [List.length_reverse] <;> omega

theorem mloop_ok {α : Type} (gt : α → α → Bool) :
    ∀ f (s : MState α), s.Idx →
      (∀ t ∈ (mloop gt f s).1, t.Perm s.fill) ∧ (mloop gt f s).2.fill.Perm s.fill ∧ (mloop gt f s).2.Idx := by
  intro f
  induction f with
  | zero => intro s hi; exact ⟨(fun _ h => nomatch h), List.Perm.refl _, hi⟩
  | succ f ih =>
    intro s hi
    unfold mloop
    split
    · exact ⟨(fun _ h => nomatch h), List.Perm.refl _, hi⟩
    · rename_i b rrev hr
      split
      · rename_i hl
        have hl0 : s.left = [] := List.reverse_eq_nil_iff.mp hl
        have hr' : s.right = rrev.reverse ++ [b] := by
          rw [← List.reverse_reverse s.right, hr]; simp
        let s1 : MState α := { s with right := rrev.reverse, out := b :: s.out, j := s.j - 1, k := s.k - 1 }
        have hp : s1.fill.Perm s.fill := by
          show List.Perm (s.left ++ rrev.reverse ++ b :: s.out) (s.left ++ s.right ++ s.out)
          rw [hr']; simp
        have hi1 : s1.Idx := by
          obtain ⟨h1, h2, h3⟩ := hi
          have hrl : s.right.length = rrev.length + 1 := by rw [hr']; simp
          refine ⟨h1, ?_, ?_⟩
          · show s.j - 1 + 1 = (rrev.reverse).length; simp; omega
          · show s.k - 1 = s.i + (s.j - 1) + 1; omega
        obtain ⟨a1, a2, a3⟩ := ih s1 hi1
        exact ⟨fun t ht => (a1 t ht).trans hp, a2.trans hp, a3⟩
      · rename_i a lrev hl
        have hp := mstep_fill gt s hl hr
        obtain ⟨a1, a2, a3⟩ := ih _ (mstep_idx gt s hl hr hi)
        refine ⟨fun t ht => ?_, a2.trans hp, a3⟩
        rcases List.mem_cons.mp ht with ht | ht
        · subst ht; exact List.Perm.refl _
        · exact (a1 t ht).trans hp

theorem mstep_len {α : Type} (gt : α → α → Bool) (s : MState α) {a b : α} {lrev rrev : List α}
    (hl : s.left.reverse = a :: lrev) (hr : s.right.reverse = b :: rrev) :
    (mstep gt s a b lrev.reverse rrev.reverse).left.length + (mstep gt s a b lrev.reverse rrev.reverse).right.length + 1 =
      s.left.length + s.right.length := by
  have hll : s.left.length = lrev.length + 1 := by rw [← List.length_reverse, hl]; simp
  have hrl : s.right.length = rrev.length + 1 := by rw [← List.length_reverse (as := s.right), hr]; simp
  unfold mstep
  split <;> simp only [List.length_reverse] <;> omega

/-- With fuel for every element, the loop ends with the block's part empty:
    the hole record's drop then copies nothing. -/
theorem mloop_right {α : Type} (gt : α → α → Bool) :
    ∀ f (s : MState α), s.left.length + s.right.length ≤ f → (mloop gt f s).2.right = [] := by
  intro f
  induction f with
  | zero => intro s h; show s.right = []; exact List.eq_nil_of_length_eq_zero (by omega)
  | succ f ih =>
    intro s h
    unfold mloop
    split
    · rename_i hr; exact List.reverse_eq_nil_iff.mp hr
    · rename_i b rrev hr
      have hrl : s.right.length = rrev.length + 1 := by rw [← List.length_reverse (as := s.right), hr]; simp
      split
      · exact ih _ (by simp only [List.length_reverse]; omega)
      · rename_i a lrev hl
        exact ih _ (by have := mstep_len gt s hl hr; omega)

/-- The merge's start: `R` is in the block and still in `data[run..n)`;
    the record says `i = run - 1`, `j = t - 1`, `k = n - 1`. -/
def mstart {α : Type} (L R : List α) : MState α :=
  ⟨L, R, [], L.length - 1, R.length - 1, L.length + R.length - 1⟩

/-- `__sort_merge_tail`'s loop over the runs `L` and `R`. -/
def merge {α : Type} (gt : α → α → Bool) (L R : List α) : List (List α) × MState α :=
  mloop gt (L.length + R.length) (mstart L R)

/-- At every comparison `__sort_merge_tail` makes, what the Vec holds once
    the hole record's drop has run is a permutation of its input `L ++ R`,
    and the record's indices name exactly the hole; at the end the block's
    part is empty (the record's drop copies nothing) and the Vec holds a
    permutation of `L ++ R`. -/
theorem merge_ok {α : Type} (gt : α → α → Bool) (L R : List α) :
    (∀ t ∈ (merge gt L R).1, t.Perm (L ++ R)) ∧ (merge gt L R).2.fill.Perm (L ++ R) ∧
      (merge gt L R).2.Idx ∧ (merge gt L R).2.right = [] := by
  have hi : (mstart L R).Idx := by
    refine ⟨by simp [mstart], by simp [mstart], by simp [mstart]; omega⟩
  have hf : (mstart L R).fill = L ++ R := by simp [mstart, MState.fill]
  obtain ⟨a1, a2, a3⟩ := mloop_ok gt (L.length + R.length) (mstart L R) hi
  rw [hf] at a1 a2
  exact ⟨a1, a2, a3, mloop_right gt _ _ (by simp [mstart])⟩

/-! ### `__map_grow` / `__set_grow`: commit last -/

section Grow

variable {K V : Type}

/-- `__map_grow`'s walk over the old entries, building the new table aside
    (`side`): `hash e.1 = none` is a `hash_fn` call that panics. The map's
    own table is not touched; the answer is the side table when every call
    has returned, `none` when one panicked. -/
def growWalk (hash : K → Option Nat) : Tab K V → List (K × V) → Option (Tab K V)
  | side, [] => some side
  | side, e :: es => match hash e.1 with
    | none => none
    | some h => match findEmpty side h 0 side.cap with
      | some i => growWalk hash (side.put i (.full e.1 e.2)) es
      | none => none

/-- What `__map_grow` leaves the map holding: the new table, installed once
    the walk is over, or — the walk stopped at a panic — the old one. -/
def growCommit (hash : K → Option Nat) (t : Tab K V) (n : Nat) : Tab K V :=
  match growWalk hash (Tab.fresh n) t.entries with
  | some side => side
  | none => t

theorem growWalk_panic (hash : K → Option Nat) :
    ∀ (es : List (K × V)) (side : Tab K V), (∃ e ∈ es, hash e.1 = none) → growWalk hash side es = none := by
  intro es
  induction es with
  | nil => intro _ h; obtain ⟨_, he, _⟩ := h; cases he
  | cons e0 es ih =>
    intro side h
    obtain ⟨e, he, hn⟩ := h
    simp only [growWalk]
    cases h0 : hash e0.1 with
    | none => rfl
    | some h =>
      simp only
      cases hf : findEmpty side h 0 side.cap with
      | none => rfl
      | some i =>
        simp only
        rcases List.mem_cons.mp he with he | he
        · subst he; rw [hn] at h0; cases h0
        · exact ih _ ⟨e, he, hn⟩

theorem growWalk_all (hash : K → Option Nat) :
    ∀ (es : List (K × V)) (side : Tab K V), (∀ e ∈ es, (hash e.1).isSome) →
      growWalk hash side es = moveAll (fun k => (hash k).getD 0) side es := by
  intro es
  induction es with
  | nil => intro _ _; rfl
  | cons e0 es ih =>
    intro side h
    obtain ⟨h0, hrest⟩ := List.forall_mem_cons.mp h
    cases hh : hash e0.1 with
    | none => rw [hh] at h0; cases h0
    | some hv =>
      simp only [growWalk, moveAll, moveIn, hh, Option.getD_some]
      cases findEmpty side hv 0 side.cap with
      | none => rfl
      | some i => exact ih _ hrest

/-- `__map_grow` with a `hash_fn` that may panic at any call. Whenever it
    runs, the map's table is the old one — every entry once, its count
    right — so a panic leaves the map so: B4's rehash with a panic is no
    longer outside the model. When every call returns, the installed table
    holds exactly the old entries, each once, with no tombstones
    (`grow_ok`). (`__set_grow` is the same walk over keys alone.) -/
theorem grow_commit_ok (hash : K → Option Nat) (t : Tab K V) {n : Nat} (hroom : t.entries.length < n) :
    ((∃ e ∈ t.entries, hash e.1 = none) → growCommit hash t n = t) ∧
      ((∀ e ∈ t.entries, (hash e.1).isSome) →
        (growCommit hash t n).cap = n ∧ (growCommit hash t n).entries.Perm t.entries ∧
          ∀ i, i < (growCommit hash t n).cap → (growCommit hash t n).s i ≠ .tomb) := by
  refine ⟨fun hp => ?_, fun ha => ?_⟩
  · simp only [growCommit, growWalk_panic hash t.entries (Tab.fresh n) hp]
  · obtain ⟨t', he, hcap, hperm, hnt⟩ := grow_ok (fun k => (hash k).getD 0) t hroom
    have hw := growWalk_all hash t.entries (Tab.fresh n) ha
    rw [he] at hw
    simp only [growCommit, hw]
    exact ⟨hcap, hperm, hnt⟩

end Grow

/-! ### `map_clone_with`: a slot is marked once it is filled

The clone's three blocks, modelled apart: a state per slot (0 empty,
1 tombstone, 2 occupied), and a key and a value per slot, `none` for the
zero bytes a fresh block holds. The clone's drop reads a slot's key and
value exactly when its state says occupied. -/

section Clone

variable {K V : Type}

/-- The clone under construction. -/
structure CTab (K V : Type) where
  st : Nat → Nat
  ks : Nat → Option K
  vs : Nat → Option V
  len : Nat

/-- The occupied slots below `i`. -/
def CTab.occ (c : CTab K V) (i : Nat) : Nat := (List.range i).countP fun p => c.st p == 2

/-- A clone its drop takes, walked up to slot `i`: an occupied slot holds a
    key and a value, the slots from `i` on are empty, and the count is the
    number of occupied slots. -/
def CTab.Ok (c : CTab K V) (i : Nat) : Prop :=
  (∀ p, c.st p = 2 → (c.ks p).isSome ∧ (c.vs p).isSome) ∧ (∀ p, i ≤ p → c.st p = 0) ∧ c.len = c.occ i

/-- The walk over the source's slots from `i` (`fuel` slots left). At an
    occupied slot, `clone_k` and then `clone_v` run — two calls, each
    seeing the clone as it is (the trace records it twice; at the second
    the copied key is an owned binding of the frame) — then both copies are
    stored and only then is the slot marked and counted. -/
def cloneWalk (ck : K → K) (cv : V → V) (src : Tab K V) : Nat → Nat → CTab K V →
    List (Nat × CTab K V) × CTab K V
  | _, 0, c => ([], c)
  | i, f + 1, c => match src.s i with
    | .full k v =>
      let c' : CTab K V := ⟨fun p => if p = i then 2 else c.st p, fun p => if p = i then some (ck k) else c.ks p,
        fun p => if p = i then some (cv v) else c.vs p, c.len + 1⟩
      let r := cloneWalk ck cv src (i + 1) f c'
      ((i, c) :: (i, c) :: r.1, r.2)
    | .tomb => cloneWalk ck cv src (i + 1) f ⟨fun p => if p = i then 1 else c.st p, c.ks, c.vs, c.len⟩
    | .empty => cloneWalk ck cv src (i + 1) f c

theorem occ_set (c : CTab K V) (i x : Nat) (st' : Nat → Nat) (h : ∀ p, st' p = if p = i then x else c.st p) :
    (List.range (i + 1)).countP (fun p => st' p == 2) = c.occ i + (if x = 2 then 1 else 0) := by
  rw [List.range_succ, List.countP_append]
  unfold CTab.occ
  congr 1
  · apply List.countP_congr
    intro p hp
    have : p ≠ i := by have := List.mem_range.mp hp; omega
    rw [h p]; simp [this]
  · simp only [List.countP_cons, List.countP_nil, h i]; by_cases hx : x = 2 <;> simp [hx]

theorem cloneWalk_ok (ck : K → K) (cv : V → V) (src : Tab K V) :
    ∀ f i (c : CTab K V), c.Ok i →
      (∀ q ∈ (cloneWalk ck cv src i f c).1, q.2.Ok q.1) ∧ ∃ j, (cloneWalk ck cv src i f c).2.Ok j := by
  intro f
  induction f with
  | zero => intro i c h; exact ⟨(fun _ hq => nomatch hq), i, h⟩
  | succ f ih =>
    intro i c h
    obtain ⟨hfill, hfree, hlen⟩ := h
    simp only [cloneWalk]
    split
    · rename_i k v _
      have h' : CTab.Ok ⟨fun p => if p = i then 2 else c.st p, fun p => if p = i then some (ck k) else c.ks p,
          fun p => if p = i then some (cv v) else c.vs p, c.len + 1⟩ (i + 1) := by
        refine ⟨fun p hp => ?_, fun p hp => ?_, ?_⟩
        · by_cases hpi : p = i
          · simp [hpi]
          · simp only [hpi, ite_false] at hp ⊢; exact hfill p hp
        · have hpi : p ≠ i := by omega
          simp only [hpi, ite_false]; exact hfree p (by omega)
        · simp only [CTab.occ]
          rw [occ_set c i 2 _ (fun _ => rfl), hlen]; simp
      obtain ⟨r1, r2⟩ := ih (i + 1) _ h'
      refine ⟨fun q hq => ?_, r2⟩
      rcases List.mem_cons.mp hq with hq | hq
      · subst hq; exact ⟨hfill, hfree, hlen⟩
      rcases List.mem_cons.mp hq with hq | hq
      · subst hq; exact ⟨hfill, hfree, hlen⟩
      · exact r1 q hq
    · have h' : CTab.Ok (⟨fun p => if p = i then 1 else c.st p, c.ks, c.vs, c.len⟩ : CTab K V) (i + 1) := by
        refine ⟨fun p hp => ?_, fun p hp => ?_, ?_⟩
        · by_cases hpi : p = i
          · simp [hpi] at hp
          · simp only [hpi, ite_false] at hp; exact hfill p hp
        · have hpi : p ≠ i := by omega
          simp only [hpi, ite_false]; exact hfree p (by omega)
        · simp only [CTab.occ]
          rw [occ_set c i 1 _ (fun _ => rfl), hlen]; simp
      exact ih (i + 1) _ h'
    · have h' : c.Ok (i + 1) := by
        refine ⟨hfill, fun p hp => hfree p (by omega), ?_⟩
        rw [hlen]; unfold CTab.occ
        have := occ_set c i (c.st i) c.st (fun p => by split <;> simp_all)
        unfold CTab.occ at this
        rw [this, hfree i (Nat.le_refl _)]; simp
      exact ih (i + 1) c h'

/-- `map_clone_with` from a fresh clone (every slot empty, zero bytes,
    count 0): at every call of `clone_k` / `clone_v`, and at the end, a slot
    the clone's drop reads as occupied holds a key and a value, and the
    count is the number of such slots. So a closure that panics at any call
    leaves a clone whose drop drops exactly what was made, each once, and
    runs no destructor on zero bytes. -/
theorem clone_ok (ck : K → K) (cv : V → V) (src : Tab K V) :
    let c0 : CTab K V := ⟨fun _ => 0, fun _ => none, fun _ => none, 0⟩
    (∀ q ∈ (cloneWalk ck cv src 0 src.cap c0).1, q.2.Ok q.1) ∧
      ∃ j, (cloneWalk ck cv src 0 src.cap c0).2.Ok j := by
  intro c0
  exact cloneWalk_ok ck cv src src.cap 0 c0 ⟨(fun _ h => nomatch h), (fun _ _ => rfl), rfl⟩

end Clone


/-! ### `btree_remove`: the comparator sees the tree whole

A node is its pieces — each kid with the separator after it — and its last
kid; a leaf is its entries. `flat` is the tree's entries in order, each
once: what the tree's drop drops. The fixups (`__bt_fixup`'s borrows from
either sibling, `__bt_merge`) are moves of whole entries and kids between
neighbouring nodes, and each keeps `flat` (`applyFix_flat`). The code's
choices (which fixup, which path) follow from node sizes and the
comparator's answers: the model takes any choice, so the theorems hold for
whatever the comparator answers. -/

namespace BTreeM

inductive BT (E : Type) where
  | leaf (es : List E)
  | node (ps : List (BT E × E)) (kl : BT E)

variable {E : Type}

mutual
def BT.flat : BT E → List E
  | .leaf es => es
  | .node ps kl => flatPs ps ++ kl.flat
def flatPs : List (BT E × E) → List E
  | [] => []
  | (k, e) :: r => k.flat ++ e :: flatPs r
end

theorem flatPs_append (a b : List (BT E × E)) : flatPs (a ++ b) = flatPs a ++ flatPs b := by
  induction a with
  | nil => simp [flatPs]
  | cons x a ih => obtain ⟨k, e⟩ := x; simp [flatPs, ih]

/-! Moves between two neighbouring kids `a` and `b` around their separator `s`. -/

/-- `b` borrows from its left sibling `a` (__bt_fixup's first case). -/
def borrowL : BT E → E → BT E → Option (BT E × E × BT E)
  | .leaf es, s, .leaf esc =>
    match es.getLast? with
    | some el => some (.leaf es.dropLast, el, .leaf (s :: esc))
    | none => none
  | .node psl kk, s, .node psc kcl =>
    match psl.getLast? with
    | some (kx, el) => some (.node psl.dropLast kx, el, .node ((kk, s) :: psc) kcl)
    | none => none
  | _, _, _ => none

/-- `a` borrows from its right sibling `b` (__bt_fixup's second case). -/
def borrowR : BT E → E → BT E → Option (BT E × E × BT E)
  | .leaf esc, s, .leaf (er :: ers) => some (.leaf (esc ++ [s]), er, .leaf ers)
  | .node psc kcl, s, .node ((kf, er) :: psr) krl => some (.node (psc ++ [(kcl, s)]) kf, er, .node psr krl)
  | _, _, _ => none

/-- `a`, `s` and `b` become one kid (__bt_merge). -/
def mergeK : BT E → E → BT E → Option (BT E)
  | .leaf es, s, .leaf esc => some (.leaf (es ++ s :: esc))
  | .node psl kll, s, .node psc kcl => some (.node (psl ++ (kll, s) :: psc) kcl)
  | _, _, _ => none

theorem getLast_split {α : Type} {l : List α} {x : α} (h : l.getLast? = some x) : l = l.dropLast ++ [x] := by
  have hne : l ≠ [] := by intro h0; subst h0; simp at h
  rw [List.getLast?_eq_some_getLast hne] at h
  cases h
  exact (List.dropLast_concat_getLast hne).symm

theorem borrowL_flat {a b a' b' : BT E} {s s' : E} (h : borrowL a s b = some (a', s', b')) :
    a'.flat ++ s' :: b'.flat = a.flat ++ s :: b.flat := by
  unfold borrowL at h
  split at h
  · rename_i es esc
    split at h
    · rename_i el hl
      cases h
      have := getLast_split hl
      conv => rhs; rw [this]
      simp [BT.flat]
    · cases h
  · rename_i psl kk psc kcl
    split at h
    · rename_i kx el hl
      cases h
      have := getLast_split hl
      conv => rhs; rw [this]
      simp [BT.flat, flatPs, flatPs_append]
    · cases h
  · cases h

theorem borrowR_flat {a b a' b' : BT E} {s s' : E} (h : borrowR a s b = some (a', s', b')) :
    a'.flat ++ s' :: b'.flat = a.flat ++ s :: b.flat := by
  unfold borrowR at h
  split at h
  · cases h; simp [BT.flat]
  · cases h; simp [BT.flat, flatPs, flatPs_append]
  · cases h

theorem mergeK_flat {a b m : BT E} {s : E} (h : mergeK a s b = some m) :
    m.flat = a.flat ++ s :: b.flat := by
  unfold mergeK at h
  split at h
  · cases h; simp [BT.flat]
  · cases h; simp [BT.flat, flatPs, flatPs_append]
  · cases h

/-! A node's windows: separator `j` and the kids on either side. -/

/-- Split a node's pieces at separator `j`: `ps = pre ++ (a, s) :: rest`, and
    `b` is the kid after `s` (the next piece's, or the last kid). -/
def win (ps : List (BT E × E)) (kl : BT E) (j : Nat) : Option (BT E × E × BT E) :=
  match ps.drop j with
  | (a, s) :: (b, _) :: _ => some (a, s, b)
  | [(a, s)] => some (a, s, kl)
  | [] => none

/-- The node with window `j` replaced by `a s b`. -/
def setWin (ps : List (BT E × E)) (kl : BT E) (j : Nat) (a : BT E) (s : E) (b : BT E) :
    List (BT E × E) × BT E :=
  match ps.drop j with
  | _ :: (_, s2) :: rest => (ps.take j ++ (a, s) :: (b, s2) :: rest, kl)
  | [_] => (ps.take j ++ [(a, s)], b)
  | [] => (ps, kl)

/-- The node with window `j` replaced by the one kid `m`. -/
def mergeWin (ps : List (BT E × E)) (kl : BT E) (j : Nat) (m : BT E) : List (BT E × E) × BT E :=
  match ps.drop j with
  | _ :: (_, s2) :: rest => (ps.take j ++ (m, s2) :: rest, kl)
  | [_] => (ps.take j, m)
  | [] => (ps, kl)

def nflat (n : List (BT E × E) × BT E) : List E := (BT.node n.1 n.2).flat

theorem win_ctx {ps : List (BT E × E)} {kl a b : BT E} {s : E} {j : Nat} (h : win ps kl j = some (a, s, b)) :
    ∃ X Y, (BT.node ps kl).flat = X ++ a.flat ++ s :: b.flat ++ Y ∧
      (∀ a' s' b', nflat (setWin ps kl j a' s' b') = X ++ a'.flat ++ s' :: b'.flat ++ Y) ∧
      (∀ m, nflat (mergeWin ps kl j m) = X ++ m.flat ++ Y) := by
  have hps : ps = ps.take j ++ ps.drop j := (List.take_append_drop j ps).symm
  unfold win at h
  split at h
  · rename_i a0 s0 b0 x rest hd
    cases h
    refine ⟨flatPs (ps.take j), x :: flatPs rest ++ kl.flat, ?_, ?_, ?_⟩
    · conv => lhs; rw [hps, hd]
      simp [BT.flat, flatPs, flatPs_append]
    · intro a' s' b'; simp [setWin, hd, nflat, BT.flat, flatPs, flatPs_append]
    · intro m; simp [mergeWin, hd, nflat, BT.flat, flatPs, flatPs_append]
  · rename_i a0 s0 hd
    cases h
    refine ⟨flatPs (ps.take j), [], ?_, ?_, ?_⟩
    · conv => lhs; rw [hps, hd]
      simp [BT.flat, flatPs, flatPs_append]
    · intro a' s' b'; simp [setWin, hd, nflat, BT.flat, flatPs, flatPs_append]
    · intro m; simp [mergeWin, hd, nflat, BT.flat]
  · cases h

/-- What a fixup does to a window: borrow either way, or merge. -/
inductive Fix where
  | none
  | borrowL (j : Nat)
  | borrowR (j : Nat)
  | merge (j : Nat)

/-- Apply a fixup to a node (one that cannot apply leaves it as it is). -/
def applyFix (f : Fix) (ps : List (BT E × E)) (kl : BT E) : List (BT E × E) × BT E :=
  match f with
  | .none => (ps, kl)
  | .borrowL j => match win ps kl j with
    | some (a, s, b) => match borrowL a s b with
      | some (a', s', b') => setWin ps kl j a' s' b'
      | none => (ps, kl)
    | none => (ps, kl)
  | .borrowR j => match win ps kl j with
    | some (a, s, b) => match borrowR a s b with
      | some (a', s', b') => setWin ps kl j a' s' b'
      | none => (ps, kl)
    | none => (ps, kl)
  | .merge j => match win ps kl j with
    | some (a, s, b) => match mergeK a s b with
      | some m => mergeWin ps kl j m
      | none => (ps, kl)
    | none => (ps, kl)

/-- A fixup moves entries between nodes and keeps every one, in order. -/
theorem applyFix_flat (f : Fix) (ps : List (BT E × E)) (kl : BT E) :
    nflat (applyFix f ps kl) = (BT.node ps kl).flat := by
  unfold applyFix
  split
  · rfl
  all_goals
    split
    · rename_i a s b hw
      obtain ⟨X, Y, h0, h1, h2⟩ := win_ctx hw
      split
      · rename_i hb
        first
          | (rw [h1, h0]; simpa [List.append_assoc] using congrArg (fun P => X ++ P ++ Y) (borrowL_flat hb))
          | (rw [h1, h0]; simpa [List.append_assoc] using congrArg (fun P => X ++ P ++ Y) (borrowR_flat hb))
          | (rw [h2, h0, mergeK_flat hb]; simp)
      · rfl
    · rfl

/-! ### `__bt_pop_max` / `__bt_pop_min`: no comparison -/

/-- `__bt_pop_max`: the largest entry leaves the subtree. A fixup of the
    last kid (any the code makes: `fx`), then on down the last kid; at the
    leaf, its last entry. `fuel` bounds the depth. -/
def popMax (fx : Nat → Fix) : Nat → BT E → Option (BT E × E)
  | 0, _ => none
  | _ + 1, .leaf es => match es.getLast? with
    | some e => some (.leaf es.dropLast, e)
    | none => none
  | f + 1, .node ps kl =>
    let n := applyFix (fx f) ps kl
    match popMax fx f n.2 with
    | some (kl', e) => some (.node n.1 kl', e)
    | none => none

theorem popMax_flat (fx : Nat → Fix) : ∀ f (t t' : BT E) (e : E),
    popMax fx f t = some (t', e) → t.flat = t'.flat ++ [e] := by
  intro f
  induction f with
  | zero => intro _ _ _ h; cases h
  | succ f ih =>
    intro t t' e h
    cases t with
    | leaf es =>
      simp only [popMax] at h
      split at h
      · rename_i e0 hl; cases h; simp only [BT.flat]; exact getLast_split hl
      · cases h
    | node ps kl =>
      simp only [popMax] at h
      split at h
      · rename_i kl' e0 hp
        cases h
        have h1 := applyFix_flat (fx f) ps kl
        rw [← h1]
        simp only [nflat, BT.flat]
        rw [ih _ _ _ hp]; simp
      · cases h

/-- `__bt_pop_min`: the smallest entry leaves the subtree, down the first
    kid after its fixup. -/
def popMin (fx : Nat → Fix) : Nat → BT E → Option (E × BT E)
  | 0, _ => none
  | _ + 1, .leaf es => match es with
    | e :: rest => some (e, .leaf rest)
    | [] => none
  | f + 1, .node ps kl =>
    let n := applyFix (fx f) ps kl
    match n.1 with
    | (k0, s0) :: rest => match popMin fx f k0 with
      | some (e, k0') => some (e, .node ((k0', s0) :: rest) n.2)
      | none => none
    | [] => match popMin fx f n.2 with
      | some (e, kl') => some (e, .node [] kl')
      | none => none

theorem popMin_flat (fx : Nat → Fix) : ∀ f (t t' : BT E) (e : E),
    popMin fx f t = some (e, t') → t.flat = e :: t'.flat := by
  intro f
  induction f with
  | zero => intro _ _ _ h; cases h
  | succ f ih =>
    intro t t' e h
    cases t with
    | leaf es =>
      simp only [popMin] at h
      split at h
      · cases h; rfl
      · cases h
    | node ps kl =>
      simp only [popMin] at h
      have h1 := applyFix_flat (fx f) ps kl
      split at h
      · rename_i k0 s0 rest hn
        split at h
        · rename_i e0 k0' hp
          cases h
          rw [← h1]
          simp only [nflat, BT.flat, hn, flatPs]
          rw [ih _ _ _ hp]; simp
        · cases h
      · rename_i hn
        split at h
        · rename_i e0 kl' hp
          cases h
          rw [← h1]
          simp only [nflat, BT.flat, hn, flatPs]
          rw [ih _ _ _ hp]; simp
        · cases h

/-! ### A node's kids -/

/-- Kid `i` of a node, the entries before and after it, and the node with
    another kid in its place. -/
def kidAt (ps : List (BT E × E)) (kl : BT E) (i : Nat) :
    BT E × List E × List E × (BT E → List (BT E × E) × BT E) :=
  match ps.drop i with
  | (k, s) :: rest => (k, flatPs (ps.take i), s :: flatPs rest ++ kl.flat,
      fun k' => (ps.take i ++ (k', s) :: rest, kl))
  | [] => (kl, flatPs ps, [], fun k' => (ps, k'))

theorem kidAt_ok (ps : List (BT E × E)) (kl : BT E) (i : Nat) :
    (BT.node ps kl).flat = (kidAt ps kl i).2.1 ++ (kidAt ps kl i).1.flat ++ (kidAt ps kl i).2.2.1 ∧
      ∀ k', nflat ((kidAt ps kl i).2.2.2 k') = (kidAt ps kl i).2.1 ++ k'.flat ++ (kidAt ps kl i).2.2.1 := by
  have hps : ps = ps.take i ++ ps.drop i := (List.take_append_drop i ps).symm
  unfold kidAt
  split
  · rename_i k s rest hd
    refine ⟨?_, fun k' => ?_⟩
    · conv => lhs; rw [hps, hd]
      simp [BT.flat, flatPs, flatPs_append]
    · simp [nflat, BT.flat, flatPs, flatPs_append]
  · rename_i hd
    refine ⟨by simp [BT.flat], fun k' => by simp [nflat, BT.flat]⟩

/-! ### `btree_remove`: the comparator sees the tree whole -/

/-- What a level of `__bt_remove_rec` does once its comparisons are made
    (the comparator's answers decide it, so any choice): the key is not in
    the subtree; it is leaf entry `j`; it is inner entry `j`, replaced by
    its predecessor or its successor; or the removal goes on in kid `i`
    after a fixup `f` (the descent's `__bt_fixup`, or the merge of the two
    kids around the entry). -/
inductive Step where
  | absent
  | leafHere (j : Nat)
  | pred (j : Nat)
  | succ (j : Nat)
  | down (f : Fix) (i : Nat)

/-- `__bt_remove_rec` over the subtree `t`, the whole tree's entries being
    `X ++ t.flat ++ Y`. The trace records the whole tree's entries at each
    level's comparisons; the result is the subtree after the removal. -/
def remove (st : Nat → Step) (fx : Nat → Fix) : Nat → List E → List E → BT E →
    List (List E) × Option (BT E)
  | 0, X, Y, t => ([X ++ t.flat ++ Y], none)
  | f + 1, X, Y, t =>
    let tr0 := X ++ t.flat ++ Y
    match st f, t with
    | .leafHere j, .leaf es => match es.drop j with
      | _ :: _ => ([tr0], some (.leaf (es.take j ++ es.drop (j + 1))))
      | [] => ([tr0], none)
    | .pred j, .node ps kl => match win ps kl j with
      | some (a, _, b) => match popMax fx f a with
        | some (a', pm) => let n := setWin ps kl j a' pm b; ([tr0], some (.node n.1 n.2))
        | none => ([tr0], none)
      | none => ([tr0], none)
    | .succ j, .node ps kl => match win ps kl j with
      | some (a, _, b) => match popMin fx f b with
        | some (pm, b') => let n := setWin ps kl j a pm b'; ([tr0], some (.node n.1 n.2))
        | none => ([tr0], none)
      | none => ([tr0], none)
    | .down fop i, .node ps kl =>
      let n := applyFix fop ps kl
      let kc := kidAt n.1 n.2 i
      let r := remove st fx f (X ++ kc.2.1) (kc.2.2.1 ++ Y) kc.1
      (tr0 :: r.1, r.2.map fun k' => let m := kc.2.2.2 k'; .node m.1 m.2)
    | _, _ => ([tr0], none)

theorem remove_ok (st : Nat → Step) (fx : Nat → Fix) : ∀ f (X Y : List E) (t : BT E),
    (∀ s ∈ (remove st fx f X Y t).1, s = X ++ t.flat ++ Y) ∧
      ∀ t', (remove st fx f X Y t).2 = some t' → ∃ P e Q, t.flat = P ++ e :: Q ∧ t'.flat = P ++ Q := by
  intro f
  induction f with
  | zero =>
    intro X Y t
    exact ⟨fun s hs => List.mem_singleton.mp hs, fun _ h => nomatch h⟩
  | succ f ih =>
    intro X Y t
    have only0 : ∀ s, s ∈ [X ++ t.flat ++ Y] → s = X ++ t.flat ++ Y := fun s hs => List.mem_singleton.mp hs
    have none0 : ∀ t' : BT E, (none : Option (BT E)) = some t' →
        ∃ P e Q, t.flat = P ++ e :: Q ∧ t'.flat = P ++ Q := fun _ h => nomatch h
    cases hs : st f with
    | absent => cases t <;> simp only [remove, hs] <;> exact ⟨only0, none0⟩
    | leafHere j =>
      cases t with
      | node ps kl => simp only [remove, hs]; exact ⟨only0, none0⟩
      | leaf es =>
        simp only [remove, hs]
        cases hd : es.drop j with
        | nil => exact ⟨only0, none0⟩
        | cons x rest =>
          refine ⟨only0, fun t' h => ?_⟩
          cases h
          refine ⟨es.take j, x, rest, ?_, ?_⟩
          · simp only [BT.flat]; rw [← hd]; exact (List.take_append_drop j es).symm
          · simp only [BT.flat]; rw [← List.drop_drop, hd]; simp
    | pred j =>
      cases t with
      | leaf es => simp only [remove, hs]; exact ⟨only0, none0⟩
      | node ps kl =>
        simp only [remove, hs]
        cases hw : win ps kl j with
        | none => simp only; exact ⟨only0, none0⟩
        | some w =>
          obtain ⟨a, s, b⟩ := w
          simp only
          cases hp : popMax fx f a with
          | none => simp only; exact ⟨only0, none0⟩
          | some r =>
            obtain ⟨a', pm⟩ := r
            simp only
            refine ⟨only0, fun t' h => ?_⟩
            cases h
            obtain ⟨Xw, Yw, h0, h1, _⟩ := win_ctx hw
            refine ⟨Xw ++ a'.flat ++ [pm], s, b.flat ++ Yw, ?_, ?_⟩
            · rw [h0, popMax_flat fx f a a' pm hp]; simp
            · have := h1 a' pm b; simp only [nflat] at this; rw [this]; simp
    | succ j =>
      cases t with
      | leaf es => simp only [remove, hs]; exact ⟨only0, none0⟩
      | node ps kl =>
        simp only [remove, hs]
        cases hw : win ps kl j with
        | none => simp only; exact ⟨only0, none0⟩
        | some w =>
          obtain ⟨a, s, b⟩ := w
          simp only
          cases hp : popMin fx f b with
          | none => simp only; exact ⟨only0, none0⟩
          | some r =>
            obtain ⟨pm, b'⟩ := r
            simp only
            refine ⟨only0, fun t' h => ?_⟩
            cases h
            obtain ⟨Xw, Yw, h0, h1, _⟩ := win_ctx hw
            refine ⟨Xw ++ a.flat, s, pm :: b'.flat ++ Yw, ?_, ?_⟩
            · rw [h0, popMin_flat fx f b b' pm hp]; simp
            · have := h1 a pm b'; simp only [nflat] at this; rw [this]; simp
    | down fop i =>
      cases t with
      | leaf es => simp only [remove, hs]; exact ⟨only0, none0⟩
      | node ps kl =>
        simp only [remove, hs]
        have hn := applyFix_flat fop ps kl
        generalize applyFix fop ps kl = n at hn ⊢
        obtain ⟨hk0, hk1⟩ := kidAt_ok n.1 n.2 i
        generalize kidAt n.1 n.2 i = kc at hk0 hk1 ⊢
        obtain ⟨k, KX, KY, plug⟩ := kc
        simp only at hk0 hk1 ⊢
        have hflat : (BT.node ps kl).flat = KX ++ k.flat ++ KY := by
          rw [← hn]; exact hk0
        obtain ⟨r1, r2⟩ := ih (X ++ KX) (KY ++ Y) k
        refine ⟨fun s hs => ?_, fun t' h => ?_⟩
        · rcases List.mem_cons.mp hs with hs | hs
          · rw [hs]
          · rw [r1 s hs, hflat]; simp
        · obtain ⟨k', hk', ht'⟩ := Option.map_eq_some_iff.mp h
          obtain ⟨P, e, Q, hP, hQ⟩ := r2 k' hk'
          subst ht'
          refine ⟨KX ++ P, e, Q ++ KY, ?_, ?_⟩
          · rw [hflat, hP]; simp
          · have := hk1 k'; simp only [nflat] at this; rw [this, hQ]; simp

/-- `btree_remove` from the root: at every comparison the tree holds exactly
    its entries before the call, each once, in order — so a comparator that
    panics at any call leaves a tree its drop takes, each entry once; when
    it returns, exactly one entry (the one removed) is gone. -/
theorem btree_remove_ok (st : Nat → Step) (fx : Nat → Fix) (fuel : Nat) (t : BT E) :
    (∀ s ∈ (remove st fx fuel [] [] t).1, s = t.flat) ∧
      ∀ t', (remove st fx fuel [] [] t).2 = some t' → ∃ P e Q, t.flat = P ++ e :: Q ∧ t'.flat = P ++ Q := by
  obtain ⟨h1, h2⟩ := remove_ok st fx fuel [] [] t
  exact ⟨fun s hs => by rw [h1 s hs]; simp, h2⟩


end BTreeM

end B
