module

public import B.Map

@[expose] public section

/-!
# B11: a caller's closure that panics part-way (AGORA-1063)

Several raw library routines call a closure of the caller's in the middle
of moving elements: a comparator (`sort_by`, `btree_remove`), a hash
(`__map_grow`, `__set_grow`), a clone (`map_clone_with`). The closure is
the program's own code and may panic; a `recover` frame catches the panic,
and the unwind then drops what the container holds. So the obligation is:

  **whenever a caller's closure runs, the container holds each of its
  elements exactly once (and its counts are right).**

Each routine is modelled here as a run against an *oracle*: the closure's
answer at each call is any function of the call's arguments and of the
number of calls still to go before the one that panics (a closure may keep
state of its own, so its answers need not be a function of the arguments).
`k` such calls return, and the next one panics. A run ends in `.ok` with
what the container then holds, or in `.panic` with what it holds at the
call that panicked — what the unwind finds. Every theorem holds for every
oracle and every `k`, so for a panic at any call of any closure.

* `insSort_perm`: `__sort_insertion` (`stdlib/std/sort.nu`). The element
  being inserted steps down one slot per comparison it loses, the element
  above taking its slot, so at each call the segment is a permutation of
  the input.
* `merge_perm`: `__sort_merge_tail`. The right part is out in its block,
  and the slots between the left part still to merge and the output hold
  stale copies; the record `SortMergeHole` (a journaled binding) gives the
  right part's unmerged elements back to exactly those slots when an unwind
  drops it. At each call the Vec with that repair applied is a permutation
  of the input, and a finished merge needs no repair.
* `grow_panic` / `grow_done`: `__map_grow` (and `__set_grow`, the same code
  over keys alone). The new buffers are the frame's own until every entry
  is in: at each call the map installed is the map as it was.
* `clone_ok`: `map_clone_with`. At each call every slot of the copy marked
  occupied holds a key and a value that were written, no key or value was
  written to a slot not marked, the count is the slots marked, and the
  entries are the clones of the source's entries before the slot reached.
* The B-tree's removal is `B/BTree.lean`.

Before AGORA-1063 each of these routines ran the closure in a state the
theorems here exclude: an insertion's element out of the Vec with a
neighbour in two slots, a merge's stale copies with no record to repair
them, a rehash's new buffers installed with entries still in the old ones,
a clone's slot marked occupied before its key was made.
-/

namespace B
namespace CB

/-- What a run comes to: it finished with `s` and `k` calls still to go
    before the one that panics, or a call panicked and `s` is what the
    container held then (what the unwind finds). -/
inductive Out (σ : Type) where
  | ok (s : σ) (k : Nat)
  | panic (s : σ)

/-- The container a run leaves, either way. -/
def Out.st {σ : Type} : Out σ → σ
  | .ok s _ => s
  | .panic s => s

/-! ### `__sort_insertion`

The segment `data[lo..hi]`. Inserting `x` (read from `data[i]`), the state
is `ra`, the elements below `x`'s slot, nearest first (`data[j-1]` heads
it), and `b`, those above it up to `i`: the segment is
`ra.reverse ++ x :: b ++ rest`. A comparison `x` loses moves `data[j-1]`
up into `data[j]` and `x` into `data[j-1]` — the two stores of the loop —
so the next call sees `ra'.reverse ++ x :: a :: b`. The run stops at `lo`
(`ra` empty) or at the first comparison `x` does not lose. -/

variable {α : Type}

/-- One insertion: the segment `ra.reverse ++ x :: b` as the run leaves it. -/
def insStep (orc : Nat → α → α → Int) (x : α) : List α → List α → Nat → Out (List α)
  | [], b, k => .ok (x :: b) k
  | a :: ra, b, 0 => .panic ((a :: ra).reverse ++ x :: b)
  | a :: ra, b, k + 1 =>
    if orc k a x > 0 then insStep orc x ra (a :: b) k else .ok ((a :: ra).reverse ++ x :: b) k

/-- The sort: `s` is `data[lo..i)` (sorted so far), `r` is `data[i..hi]`. -/
def insSort (orc : Nat → α → α → Int) : List α → List α → Nat → Out (List α)
  | s, [], k => .ok s k
  | s, x :: r, k =>
    match insStep orc x s.reverse [] k with
    | .panic d => .panic (d ++ r)
    | .ok d k' => insSort orc d r k'

theorem insStep_perm (orc : Nat → α → α → Int) (x : α) :
    ∀ (ra b : List α) (k : Nat), (insStep orc x ra b k).st.Perm (ra.reverse ++ x :: b) := by
  intro ra
  induction ra with
  | nil => intro b k; simp [insStep, Out.st]
  | cons a ra ih =>
    intro b k
    cases k with
    | zero => simp [insStep, Out.st]
    | succ k =>
      simp only [insStep]
      split
      · refine (ih (a :: b) k).trans ?_
        -- ra.reverse ++ x :: a :: b  ~  ra.reverse ++ [a] ++ x :: b
        simp only [List.reverse_cons, List.append_assoc, List.singleton_append]
        exact List.Perm.append_left _ (List.Perm.swap a x b)
      · exact List.Perm.refl _

/-- At every call of the comparator — and when the sort ends — the segment
    holds each of its elements exactly once: what a panic leaves, or the
    finished run, is a permutation of `s ++ r`. -/
theorem insSort_perm (orc : Nat → α → α → Int) :
    ∀ (r s : List α) (k : Nat), (insSort orc s r k).st.Perm (s ++ r) := by
  intro r
  induction r with
  | nil => intro s k; simp [insSort, Out.st]
  | cons x r ih =>
    intro s k
    have hs := insStep_perm orc x s.reverse [] k
    simp only [List.reverse_reverse] at hs
    simp only [insSort]
    split
    · next d hd =>
      rw [hd] at hs
      simp only [Out.st] at hs ⊢
      exact List.Perm.append_right r hs |>.trans (by simp)
    · next d k' hd =>
      rw [hd] at hs
      simp only [Out.st] at hs
      exact (ih d k').trans ((List.Perm.append_right r hs).trans (by simp))

/-! ### `__sort_merge_tail`

`data[0..run)` and `data[run..n)` are each sorted; the right part is copied
into a block (`bp`) and merged from the back. The state: `rl`, the left
part still to merge, last element first (`data[i]` heads it); `rb`, the
right part's elements still to merge, last first (`bp[j]` heads it);
`stale`, the `j+1` slots `data[i+1 ..= i+j+1]`; and `o`, the output
`data[k+1..n)`. The Vec in memory is `rl.reverse ++ stale ++ o`.

A step that takes the left element writes `data[k] := data[i]`: the last
stale slot becomes output, and `data[i]`'s slot becomes the first stale
one. A step that takes the right element writes `data[k] := bp[j]`. The
record's drop (`SortMergeHole_drop`) copies `bp[0..=j]` to
`data[i+1 ..]`: it replaces `stale` with `rb.reverse` (`MergeSt.repair`). -/

/-- The merge's state. -/
structure MergeSt (α : Type) where
  rl : List α
  stale : List α
  rb : List α
  o : List α

/-- The Vec as it is in memory. -/
def MergeSt.mem (s : MergeSt α) : List α := s.rl.reverse ++ s.stale ++ s.o

/-- The Vec once the record's drop has run: `bp[0..=j]` copied over the
    `j+1` slots after `data[i]`. -/
def MergeSt.repair (s : MergeSt α) : List α :=
  s.rl.reverse ++ s.rb.reverse ++ (s.mem.drop (s.rl.length + s.rb.length))

/-- The merge loop. Taking the right element when the left part is done
    calls nothing. -/
def merge (orc : Nat → α → α → Int) : List α → List α → List α → List α → Nat → Out (MergeSt α)
  | rl, stale, [], o, k => .ok ⟨rl, stale, [], o⟩ k
  | [], stale, b :: rb, o, k => merge orc [] stale.dropLast rb (b :: o) k
  | a :: rl, stale, b :: rb, o, 0 => .panic ⟨a :: rl, stale, b :: rb, o⟩
  | a :: rl, stale, b :: rb, o, k + 1 =>
    if orc k a b > 0 then merge orc rl (a :: stale.dropLast) (b :: rb) (a :: o) k
    else merge orc (a :: rl) stale.dropLast rb (b :: o) k
termination_by rl _ rb => rl.length + rb.length

theorem merge_shape (orc : Nat → α → α → Int) :
    ∀ (n : Nat) (rl stale rb o : List α) (k : Nat), rl.length + rb.length = n →
      stale.length = rb.length →
      let s := (merge orc rl stale rb o k).st
      s.stale.length = s.rb.length ∧ s.repair.Perm (rl.reverse ++ rb.reverse ++ o) ∧
        (s.rb = [] → s.repair = s.mem) := by
  intro n
  induction n using Nat.strongRecOn with
  | _ n ih =>
  intro rl stale rb o k hn hst
  cases rb with
  | nil =>
    simp only [merge, Out.st, MergeSt.repair, MergeSt.mem]
    have : stale = [] := List.eq_nil_of_length_eq_zero (by simpa using hst)
    subst this
    refine ⟨rfl, ?_, fun _ => ?_⟩ <;> simp
  | cons b rb =>
    cases rl with
    | nil =>
      simp only [merge]
      have h := ih (rb.length) (by simp at hn; omega) [] stale.dropLast rb (b :: o) k (by simp)
        (by simp at hst ⊢; omega)
      refine ⟨h.1, h.2.1.trans ?_, h.2.2⟩
      simp
    | cons a rl =>
      cases k with
      | zero =>
        simp only [merge, Out.st]
        refine ⟨hst, ?_, fun h => by cases h⟩
        have hd : ((a :: rl).reverse ++ stale ++ o).drop ((a :: rl).length + (b :: rb).length) = o :=
          List.drop_left' (by simp at hst ⊢; omega)
        simp only [MergeSt.repair, MergeSt.mem, hd]
        exact List.Perm.refl _
      | succ k =>
        simp only [merge]
        split
        · have h := ih (rl.length + (b :: rb).length) (by simp at hn ⊢; omega) rl (a :: stale.dropLast)
            (b :: rb) (a :: o) k rfl (by simp at hst ⊢; omega)
          refine ⟨h.1, h.2.1.trans ?_, h.2.2⟩
          have hm : ((rb.reverse ++ [b]) ++ a :: o).Perm (a :: ((rb.reverse ++ [b]) ++ o)) := List.perm_middle
          simpa [List.append_assoc] using List.Perm.append_left rl.reverse hm
        · have h := ih ((a :: rl).length + rb.length) (by simp at hn ⊢; omega) (a :: rl) stale.dropLast
            rb (b :: o) k rfl (by simp at hst ⊢; omega)
          refine ⟨h.1, h.2.1.trans ?_, h.2.2⟩
          simp

/-- A merge that ends has merged the whole right part. -/
theorem merge_ok_done (orc : Nat → α → α → Int) (rl stale rb o : List α) (k : Nat) {s : MergeSt α} {k' : Nat} :
    merge orc rl stale rb o k = .ok s k' → s.rb = [] := by
  fun_induction merge orc rl stale rb o k with
  | case1 => intro h; cases h; rfl
  | case2 _ _ _ _ _ ih => exact ih
  | case3 => intro h; cases h
  | case4 _ _ _ _ _ _ _ _ ih => exact ih
  | case5 _ _ _ _ _ _ _ _ ih => exact ih

/-- At every call of the comparator, the Vec the unwind sees once the
    record's drop has run holds each of its elements exactly once; and when
    the merge ends the record has nothing to repair: the Vec in memory is
    a permutation of the input. The merge starts with the right part both
    in its block and in the slots after the left part (`stale = right`). -/
theorem merge_perm (orc : Nat → α → α → Int) (left right : List α) (k : Nat) :
    (merge orc left.reverse right right.reverse [] k).st.repair.Perm (left ++ right) ∧
      ∀ s k', merge orc left.reverse right right.reverse [] k = .ok s k' → s.mem.Perm (left ++ right) := by
  have h := merge_shape orc _ left.reverse right right.reverse [] k rfl (by simp)
  simp only [List.reverse_reverse, List.append_nil] at h
  refine ⟨h.2.1, fun s k' hs => ?_⟩
  rw [hs] at h
  simp only [Out.st] at h
  exact (h.2.2 (merge_ok_done orc _ _ _ _ _ hs)) ▸ h.2.1

/-! ### `__map_grow` (and `__set_grow`)

The new buffers are built in the frame's own blocks (`nt`) and installed
only when every entry is in; until then the map's control block names the
old ones. So the table the map holds at a `hash_fn` call is the old table
`t`, whole; the new blocks hold bitwise copies they do not own, and an
unwind releases them as memory. `__set_grow` is the same loop over keys
alone. The run's state is the table the map has installed. -/

variable {K V : Type}

/-- `__map_grow`'s loop over the old entries (in slot order) into `nt`;
    `hash_fn`'s answer for an entry is the oracle's at its call. -/
def grow (step : Nat → Nat) (orc : Nat → K → Nat) (t : Tab K V) : Tab K V → List (K × V) → Nat → Out (Tab K V)
  | nt, [], k => .ok nt k
  | _, _ :: _, 0 => .panic t
  | nt, e :: es, k + 1 =>
    match moveIn step (orc k) nt e with
    | none => .ok t k
    | some nt1 => grow step orc t nt1 es k

/-- A `hash_fn` that panics, at any call, leaves the map as it was. -/
theorem grow_panic (step : Nat → Nat) (orc : Nat → K → Nat) (t : Tab K V) :
    ∀ (es : List (K × V)) (nt : Tab K V) (k : Nat) (s : Tab K V), grow step orc t nt es k = .panic s → s = t := by
  intro es
  induction es with
  | nil => intro nt k s h; simp [grow] at h
  | cons e es ih =>
    intro nt k s h
    cases k with
    | zero => simp [grow] at h; exact h.symm
    | succ k =>
      simp only [grow] at h
      split at h
      · cases h
      · exact ih _ _ _ h

theorem grow_moveAll (step : Nat → Nat) (hash : K → Nat) (t : Tab K V) :
    ∀ (es : List (K × V)) (nt : Tab K V) (k : Nat) (s : Tab K V) (k' : Nat),
      grow step (fun _ => hash) t nt es k = .ok s k' →
        moveAll step hash nt es = some s ∨ moveAll step hash nt es = none := by
  intro es
  induction es with
  | nil =>
    intro nt k s k' h
    simp only [grow, Out.ok.injEq] at h
    obtain ⟨rfl, -⟩ := h
    left; rfl
  | cons e es ih =>
    intro nt k s k' h
    cases k with
    | zero => simp [grow] at h
    | succ k =>
      simp only [grow] at h
      simp only [moveAll]
      split at h
      · next hm => right; simp [hm]
      · next nt1 hm => simp only [hm]; exact ih _ _ _ _ h

/-- `__map_grow` into `n` slots, more than the map has entries: a `hash_fn`
    (a function of the key) that panics at any call leaves the map as it
    was; a run that ends installs a table of `n` slots holding exactly the
    old entries, each once, and no tombstone (B4's `grow_ok`). -/
theorem grow_safe {step : Nat → Nat} (hstep : ∀ h, step h % 2 = 1) (hash : K → Nat) (t : Tab K V) {n : Nat}
    (hn : Cap n) (hroom : t.entries.length < n) (k : Nat) :
    match grow step (fun _ => hash) t (Tab.fresh n) t.entries k with
    | .panic s => s = t
    | .ok s _ => s.cap = n ∧ s.entries.Perm t.entries ∧ ∀ i, i < s.cap → s.s i ≠ .tomb := by
  split
  · next s h => exact grow_panic _ _ t _ _ _ _ h
  · next s k' h =>
    obtain ⟨t', he, hcap, hperm, hnt⟩ := grow_ok hstep hash t hn hroom
    rcases grow_moveAll step hash t _ _ _ _ _ h with h1 | h1
    · rw [he] at h1; cases h1; exact ⟨hcap, hperm, hnt⟩
    · rw [he] at h1; cases h1

/-! ### `map_clone_with`

The copy's slots as memory: the state byte, and the key's and the value's
bytes, each written or not. For an occupied source slot the code calls
`clone_k` and `clone_v` into bindings of its own frame, then writes the
key, the value, the state byte and the count, with no call between; a
tombstone's state byte and the tombstone count are written as it is met.
A panic in `clone_v` leaves the key's clone a binding of the frame, which
the unwind drops: it is not the copy's. -/

/-- A slot's state byte. -/
inductive DState where
  | empty
  | tomb
  | occ
  deriving DecidableEq

/-- A slot of the copy as memory. -/
structure DSlot (K V : Type) where
  st : DState
  key : Option K
  val : Option V

/-- The copy: its slots `0..i` (the rest are still zero: empty, nothing
    written), its count of entries and of tombstones. -/
structure Dst (K V : Type) where
  slots : List (DSlot K V)
  len : Nat
  tomb : Nat

/-- What the copy's drop (`HashMap_drop`, `__map_release`) relies on: a slot
    whose state says occupied holds a key and a value that were written,
    and none other holds either; the counts are the slots so marked. -/
def Dst.ok (d : Dst K V) : Prop :=
  (∀ x ∈ d.slots, x.st = .occ → x.key.isSome ∧ x.val.isSome) ∧
  (∀ x ∈ d.slots, x.st ≠ .occ → x.key = none ∧ x.val = none) ∧
  d.len = d.slots.countP (fun x => x.st = .occ) ∧
  d.tomb = d.slots.countP (fun x => x.st = .tomb)

/-- A source slot's state byte. -/
def srcState : Slot K V → DState
  | .empty => .empty
  | .tomb => .tomb
  | .full _ _ => .occ

/-- The clone loop over the source's slots; `ck` / `cv` are the two
    closures' answers at their calls. -/
def cloneRun (ck : Nat → K → K) (cv : Nat → V → V) : List (Slot K V) → Dst K V → Nat → Out (Dst K V)
  | [], d, k => .ok d k
  | .empty :: ss, d, k => cloneRun ck cv ss ⟨d.slots ++ [⟨.empty, none, none⟩], d.len, d.tomb⟩ k
  | .tomb :: ss, d, k => cloneRun ck cv ss ⟨d.slots ++ [⟨.tomb, none, none⟩], d.len, d.tomb + 1⟩ k
  | .full _ _ :: _, d, 0 => .panic d
  | .full _ _ :: _, d, 1 => .panic d
  | .full kk vv :: ss, d, k + 2 =>
    cloneRun ck cv ss ⟨d.slots ++ [⟨.occ, some (ck (k + 1) kk), some (cv k vv)⟩], d.len + 1, d.tomb⟩ k

/-- A clone closure that panics, at any call, leaves a copy its drop can
    take — every occupied slot whole, no stray key or value, the counts
    right — laid out as the source's slots before the one reached; a run
    that ends has the source's whole layout. -/
theorem clone_ok (ck : Nat → K → K) (cv : Nat → V → V) :
    ∀ (ss : List (Slot K V)) (d : Dst K V) (k : Nat), d.ok →
      (cloneRun ck cv ss d k).st.ok ∧ ∃ m, m ≤ ss.length ∧
        (cloneRun ck cv ss d k).st.slots.map (·.st) = d.slots.map (·.st) ++ (ss.take m).map srcState ∧
        (∀ s k', cloneRun ck cv ss d k = .ok s k' → m = ss.length) := by
  intro ss
  induction ss with
  | nil => intro d k hd; exact ⟨hd, 0, by simp, by simp [cloneRun, Out.st], fun _ _ _ => rfl⟩
  | cons x ss ih =>
    intro d k hd
    obtain ⟨h1, h2, h3, h4⟩ := hd
    -- the copy with one more slot written whole is still one its drop can take
    have step : ∀ (y : DSlot K V) (l t : Nat), (y.st = .occ → y.key.isSome ∧ y.val.isSome) →
        (y.st ≠ .occ → y.key = none ∧ y.val = none) →
        l = d.len + (if y.st = .occ then 1 else 0) → t = d.tomb + (if y.st = .tomb then 1 else 0) →
        (⟨d.slots ++ [y], l, t⟩ : Dst K V).ok := by
      intro y l t hy1 hy2 hl ht
      refine ⟨fun z hz => ?_, fun z hz => ?_, ?_, ?_⟩
      · rcases List.mem_append.1 hz with hz | hz
        · exact h1 z hz
        · simp at hz; subst hz; exact hy1
      · rcases List.mem_append.1 hz with hz | hz
        · exact h2 z hz
        · simp at hz; subst hz; exact hy2
      · rw [hl, h3, List.countP_append]; by_cases hy : y.st = .occ <;> simp [hy]
      · rw [ht, h4, List.countP_append]; by_cases hy : y.st = .tomb <;> simp [hy]
    -- one source slot passed: the copy's layout grows by its state
    have go : ∀ (y : DSlot K V) (l t : Nat) (k0 k1 : Nat), y.st = srcState x →
        cloneRun ck cv (x :: ss) d k0 = cloneRun ck cv ss ⟨d.slots ++ [y], l, t⟩ k1 →
        (⟨d.slots ++ [y], l, t⟩ : Dst K V).ok →
        (cloneRun ck cv (x :: ss) d k0).st.ok ∧ ∃ m, m ≤ (x :: ss).length ∧
          (cloneRun ck cv (x :: ss) d k0).st.slots.map (·.st) =
            d.slots.map (·.st) ++ ((x :: ss).take m).map srcState ∧
          (∀ s k', cloneRun ck cv (x :: ss) d k0 = .ok s k' → m = (x :: ss).length) := by
      intro y l t k0 k1 hy e hd'
      obtain ⟨ho, m, hm, hs, hdone⟩ := ih _ k1 hd'
      refine ⟨e ▸ ho, m + 1, by simp; omega, ?_, fun s k' h => ?_⟩
      · rw [e, hs]; simp [hy]
      · rw [e] at h; simp [hdone s k' h]
    cases x with
    | empty =>
      exact go ⟨.empty, none, none⟩ d.len d.tomb k k rfl (by simp [cloneRun])
        (step _ _ _ (by simp) (by simp) (by simp) (by simp))
    | tomb =>
      exact go ⟨.tomb, none, none⟩ d.len (d.tomb + 1) k k rfl (by simp [cloneRun])
        (step _ _ _ (by simp) (by simp) (by simp) (by simp))
    | full kk vv =>
      match k with
      | 0 => exact ⟨⟨h1, h2, h3, h4⟩, 0, by simp, by simp [cloneRun, Out.st], fun _ _ h => by simp [cloneRun] at h⟩
      | 1 => exact ⟨⟨h1, h2, h3, h4⟩, 0, by simp, by simp [cloneRun, Out.st], fun _ _ h => by simp [cloneRun] at h⟩
      | k + 2 =>
        exact go ⟨.occ, some (ck (k + 1) kk), some (cv k vv)⟩ (d.len + 1) d.tomb (k + 2) k rfl
          (by simp [cloneRun]) (step _ _ _ (by simp) (by simp) (by simp) (by simp))

end CB
end B
