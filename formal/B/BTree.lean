module

public import B.Callback

@[expose] public section

/-!
# B11, the B-tree: `btree_remove` against a comparator that panics (AGORA-1063)

`stdlib/std/btree.nu` removes a key in one pass down the tree (CLRS): at
each node `__bt_lower` and an equality test ask the caller's comparator
where the key is; a kid with the minimum of keys is first refilled from a
sibling or merged with one (`__bt_fixup`); an entry found in an inner node
gives its slot to its predecessor or successor, or, when both kids around
it are minimal, moves down into their merge.

The comparator is the caller's and may panic under a `recover`. This file
models the removal at the level of nodes and proves that **at every call
of the comparator the tree holds each of its entries exactly once — its
in-order entries are the tree's before the removal began** — and that a
removal that ends has taken exactly one entry out, or none (`remove_safe`).

The two facts that carry it:

* every fix-up (borrow from the left or right sibling, merge with either)
  leaves a node's in-order entries as they were (`fixup_flat`);
* the predecessor (successor) is taken out of its subtree by
  `__bt_pop_max` (`__bt_pop_min`) — a descent along the last (first) kids
  that calls no comparator — before it is put in the found entry's slot
  (`popMax_flat`, `popMin_flat`). Before AGORA-1063 it was copied up
  first and then removed from its leaf by a search on the comparator, with
  the key in two nodes at every call of that search.

Nodes: a leaf holds its entries; an inner node its first kid and then each
entry with the kid after it (so a node has one kid more than entries). The
recursion is bounded by a depth `fuel`: the theorems hold for every fuel,
and any fuel at least the tree's height runs the code's recursion to its
end. Node sizes (`size`), the minimum degree's arithmetic and the boxes are
the code's; what is modelled is where each entry is.
-/

namespace B
namespace BT

open B.CB (Out)

/-- A B-tree node. -/
inductive Tree (E : Type) where
  | leaf (es : List E)
  | node (k0 : Tree E) (rest : List (E × Tree E))

variable {E K : Type}

mutual
/-- The node's entries in order. -/
def Tree.flat : Tree E → List E
  | .leaf es => es
  | .node k0 rest => k0.flat ++ flatRest rest
/-- Each entry, then its kid's entries. -/
def flatRest : List (E × Tree E) → List E
  | [] => []
  | (e, c) :: rest => e :: (c.flat ++ flatRest rest)
end

theorem flatRest_append (a b : List (E × Tree E)) : flatRest (a ++ b) = flatRest a ++ flatRest b := by
  induction a with
  | nil => simp [flatRest]
  | cons x a ih => obtain ⟨e, c⟩ := x; simp [flatRest, ih]

/-- The node's number of entries (its `nkeys`). -/
def Tree.n : Tree E → Nat
  | .leaf es => es.length
  | .node _ rest => rest.length

/-! ### A node opened at one of its kids

`before`: the kids left of it, each with the entry after it, nearest first;
`c`: the kid; `after`: each entry after it with the kid after that. -/

/-- A node opened at a kid. -/
structure Z (E : Type) where
  before : List (Tree E × E)
  c : Tree E
  after : List (E × Tree E)

/-- The entries of the kids and separators before the opened kid, in order. -/
def flatB : List (Tree E × E) → List E
  | [] => []
  | (t, e) :: bs => flatB bs ++ t.flat ++ [e]

/-- A node's entries, opened at a kid. -/
def Z.flat (z : Z E) : List E := flatB z.before ++ z.c.flat ++ flatRest z.after

/-- Close the node again: the kids before go back in front. -/
def closeR : List (Tree E × E) → Tree E → List (E × Tree E) → Tree E
  | [], c, after => .node c after
  | (b, e) :: bs, c, after => closeR bs b ((e, c) :: after)

def Z.close (z : Z E) : Tree E := closeR z.before z.c z.after

theorem closeR_flat : ∀ (bs : List (Tree E × E)) (c : Tree E) (after : List (E × Tree E)),
    (closeR bs c after).flat = flatB bs ++ c.flat ++ flatRest after := by
  intro bs
  induction bs with
  | nil => intro c after; simp [closeR, flatB, Tree.flat]
  | cons x bs ih =>
    intro c after; obtain ⟨b, e⟩ := x
    simp [closeR, flatB, ih, flatRest]

theorem Z.close_flat (z : Z E) : z.close.flat = z.flat := closeR_flat _ _ _

/-- Open the node `k0 rest` at kid `p` (clamped to its last). -/
def zipAt : Tree E → List (E × Tree E) → Nat → List (Tree E × E) → Z E
  | k0, rest, 0, acc => ⟨acc, k0, rest⟩
  | k0, [], _ + 1, acc => ⟨acc, k0, []⟩
  | k0, (e, c) :: rest, p + 1, acc => zipAt c rest p ((k0, e) :: acc)

theorem zipAt_close : ∀ (rest : List (E × Tree E)) (k0 : Tree E) (p : Nat) (acc : List (Tree E × E)),
    (zipAt k0 rest p acc).close = closeR acc k0 rest := by
  intro rest
  induction rest with
  | nil => intro k0 p acc; cases p <;> rfl
  | cons x rest ih =>
    intro k0 p acc; obtain ⟨e, c⟩ := x
    cases p with
    | zero => rfl
    | succ p => simp only [zipAt]; rw [ih]; rfl

theorem zipAt_flat (k0 : Tree E) (rest : List (E × Tree E)) (p : Nat) :
    (zipAt k0 rest p []).flat = (Tree.node k0 rest).flat := by
  rw [← Z.close_flat, zipAt_close]; rfl

/-! ### The fix-ups (`__bt_fixup`, `__bt_merge`) -/

/-- Merge `l`, the separator `e` and `r` into one node (`__bt_merge`). Two
    kids of one depth are both leaves or both inner. -/
def mergeT : Tree E → E → Tree E → Option (Tree E)
  | .leaf ls, e, .leaf rs => some (.leaf (ls ++ e :: rs))
  | .node l0 lrest, e, .node r0 rrest => some (.node l0 (lrest ++ (e, r0) :: rrest))
  | _, _, _ => none

theorem mergeT_flat {l r t : Tree E} {e : E} (h : mergeT l e r = some t) :
    t.flat = l.flat ++ e :: r.flat := by
  cases l <;> cases r <;> simp [mergeT] at h <;> subst h <;> simp [Tree.flat, flatRest_append, flatRest]

theorem dropLast_getLast? {α : Type} {l : List α} {x : α} (h : l.getLast? = some x) : l.dropLast ++ [x] = l := by
  obtain ⟨ys, rfl⟩ := List.getLast?_eq_some_iff.1 h; simp

/-- Take the left sibling's last entry (and last kid) through the separator
    into `c`: the sibling `ls`, the separator `e`. -/
def borrowL : Tree E → E → Tree E → Option (Tree E × E × Tree E)
  | .leaf les, e, .leaf ces =>
    match les.getLast? with
    | some z => some (.leaf les.dropLast, z, .leaf (e :: ces))
    | none => none
  | .node l0 lrest, e, .node c0 crest =>
    match lrest.getLast? with
    | some (z, g) => some (.node l0 lrest.dropLast, z, .node g ((e, c0) :: crest))
    | none => none
  | _, _, _ => none

theorem borrowL_flat {ls c ls' c' : Tree E} {e z : E} (h : borrowL ls e c = some (ls', z, c')) :
    ls'.flat ++ z :: c'.flat = ls.flat ++ e :: c.flat := by
  cases ls with
  | leaf les =>
    cases c with
    | leaf ces =>
      simp only [borrowL] at h
      split at h
      · next z0 hz =>
        simp at h; obtain ⟨rfl, rfl, rfl⟩ := h
        have := dropLast_getLast? hz
        conv => rhs; rw [← this]
        simp [Tree.flat]
      · cases h
    | node _ _ => simp [borrowL] at h
  | node l0 lrest =>
    cases c with
    | leaf _ => simp [borrowL] at h
    | node c0 crest =>
      simp only [borrowL] at h
      split at h
      · next z0 g hz =>
        simp at h; obtain ⟨rfl, rfl, rfl⟩ := h
        have := dropLast_getLast? hz
        conv => rhs; rw [← this]
        simp [Tree.flat, flatRest_append, flatRest]
      · cases h

/-- Take the right sibling's first entry (and first kid) through the
    separator into `c`. -/
def borrowR : Tree E → E → Tree E → Option (Tree E × E × Tree E)
  | .leaf ces, e, .leaf (z :: rles) => some (.leaf (ces ++ [e]), z, .leaf rles)
  | .node c0 crest, e, .node r0 ((z, r1) :: rrest) => some (.node c0 (crest ++ [(e, r0)]), z, .node r1 rrest)
  | _, _, _ => none

theorem borrowR_flat {c rs c' rs' : Tree E} {e z : E} (h : borrowR c e rs = some (c', z, rs')) :
    c'.flat ++ z :: rs'.flat = c.flat ++ e :: rs.flat := by
  cases c with
  | leaf ces =>
    cases rs with
    | leaf rles =>
      cases rles with
      | nil => simp [borrowR] at h
      | cons z0 rles => simp [borrowR] at h; obtain ⟨rfl, rfl, rfl⟩ := h; simp [Tree.flat]
    | node _ _ => simp [borrowR] at h
  | node c0 crest =>
    cases rs with
    | leaf _ => simp [borrowR] at h
    | node r0 rrest =>
      cases rrest with
      | nil => simp [borrowR] at h
      | cons x rrest =>
        obtain ⟨z0, r1⟩ := x
        simp [borrowR] at h; obtain ⟨rfl, rfl, rfl⟩ := h
        simp [Tree.flat, flatRest_append, flatRest]

/-- `__bt_fixup` on a node opened at the kid to descend into: a kid with
    fewer than `t` (the minimum degree) entries borrows from a sibling with
    more than `t - 1`, or else merges with one. The opened kid of the
    result is the one to descend into. -/
def fixup (t : Nat) (z : Z E) : Z E :=
  if t ≤ z.c.n then z else
  match z.before, z.after with
  | (ls, e) :: bs, after =>
    if t - 1 < ls.n then
      match borrowL ls e z.c with
      | some (ls', e', c') => ⟨(ls', e') :: bs, c', after⟩
      | none => z
    else
      match after with
      | (e2, rs) :: as =>
        if t - 1 < rs.n then
          match borrowR z.c e2 rs with
          | some (c', e', rs') => ⟨(ls, e) :: bs, c', (e', rs') :: as⟩
          | none => z
        else
          match mergeT ls e z.c with
          | some m => ⟨bs, m, after⟩
          | none => z
      | [] =>
        match mergeT ls e z.c with
        | some m => ⟨bs, m, after⟩
        | none => z
  | [], (e2, rs) :: as =>
    if t - 1 < rs.n then
      match borrowR z.c e2 rs with
      | some (c', e', rs') => ⟨[], c', (e', rs') :: as⟩
      | none => z
    else
      match mergeT z.c e2 rs with
      | some m => ⟨[], m, as⟩
      | none => z
  | [], [] => z

/-- A fix-up keeps the node's entries where they were. -/
theorem fixup_flat (t : Nat) (z : Z E) : (fixup t z).flat = z.flat := by
  obtain ⟨before, c, after⟩ := z
  -- the three ways a kid is refilled, each keeping the entries
  have hbl : ∀ (ls : Tree E) (e : E) (bs : List (Tree E × E)),
      (match borrowL ls e c with
        | some (ls', e', c') => (⟨(ls', e') :: bs, c', after⟩ : Z E)
        | none => ⟨(ls, e) :: bs, c, after⟩).flat = (⟨(ls, e) :: bs, c, after⟩ : Z E).flat := by
    intro ls e bs
    cases hb : borrowL ls e c with
    | none => rfl
    | some r =>
      obtain ⟨ls', e', c'⟩ := r
      have := borrowL_flat hb
      have h2 := congrArg (· ++ flatRest after) this
      simp only [Z.flat, flatB, List.append_assoc, List.cons_append, List.nil_append] at h2 ⊢
      rw [h2]
  have hbr : ∀ (bs : List (Tree E × E)) (e2 : E) (rs : Tree E) (as : List (E × Tree E)),
      (match borrowR c e2 rs with
        | some (c', e', rs') => (⟨bs, c', (e', rs') :: as⟩ : Z E)
        | none => ⟨bs, c, (e2, rs) :: as⟩).flat = (⟨bs, c, (e2, rs) :: as⟩ : Z E).flat := by
    intro bs e2 rs as
    cases hb : borrowR c e2 rs with
    | none => rfl
    | some r =>
      obtain ⟨c', e', rs'⟩ := r
      have := borrowR_flat hb
      simp only [Z.flat, flatRest]
      have h2 : c'.flat ++ e' :: (rs'.flat ++ flatRest as) = c.flat ++ e2 :: (rs.flat ++ flatRest as) := by
        have := congrArg (· ++ flatRest as) this
        simpa using this
      simp only [List.append_assoc, h2]
  have hml : ∀ (ls : Tree E) (e : E) (bs : List (Tree E × E)),
      (match mergeT ls e c with
        | some m => (⟨bs, m, after⟩ : Z E)
        | none => ⟨(ls, e) :: bs, c, after⟩).flat = (⟨(ls, e) :: bs, c, after⟩ : Z E).flat := by
    intro ls e bs
    cases hm : mergeT ls e c with
    | none => rfl
    | some m => simp [Z.flat, flatB, mergeT_flat hm]
  have hmr : ∀ (e2 : E) (rs : Tree E) (as : List (E × Tree E)),
      (match mergeT c e2 rs with
        | some m => (⟨[], m, as⟩ : Z E)
        | none => ⟨[], c, (e2, rs) :: as⟩).flat = (⟨[], c, (e2, rs) :: as⟩ : Z E).flat := by
    intro e2 rs as
    cases hm : mergeT c e2 rs with
    | none => rfl
    | some m => simp [Z.flat, flatB, flatRest, mergeT_flat hm]
  unfold fixup
  by_cases hc : t ≤ c.n
  · simp only [hc, ↓reduceIte]
  simp only [hc, ↓reduceIte]
  cases before with
  | cons x bs =>
    obtain ⟨ls, e⟩ := x
    simp only
    by_cases hl : t - 1 < ls.n
    · simp only [hl, ↓reduceIte]; exact hbl ls e bs
    · simp only [hl, ↓reduceIte]
      cases after with
      | nil => exact hml ls e bs
      | cons y as =>
        obtain ⟨e2, rs⟩ := y
        simp only
        by_cases hr : t - 1 < rs.n
        · simp only [hr, ↓reduceIte]; exact hbr ((ls, e) :: bs) e2 rs as
        · simp only [hr, ↓reduceIte]; exact hml ls e bs
  | nil =>
    cases after with
    | nil => rfl
    | cons y as =>
      obtain ⟨e2, rs⟩ := y
      simp only
      by_cases hr : t - 1 < rs.n
      · simp only [hr, ↓reduceIte]; exact hbr [] e2 rs as
      · simp only [hr, ↓reduceIte]; exact hmr e2 rs as

/-- A fix-up at the last kid keeps it the last (`__bt_pop_max` descends
    there), and at the first keeps it the first (`__bt_pop_min`). -/
theorem fixup_after_nil (t : Nat) (z : Z E) (h : z.after = []) : (fixup t z).after = [] := by
  obtain ⟨before, c, after⟩ := z
  simp only at h; subst h
  unfold fixup
  by_cases hc : t ≤ c.n
  · simp [hc]
  simp only [hc, ↓reduceIte]
  cases before with
  | nil => rfl
  | cons x bs =>
    obtain ⟨ls, e⟩ := x
    simp only
    by_cases hl : t - 1 < ls.n
    · simp only [hl, ↓reduceIte]; cases borrowL ls e c with
      | none => rfl
      | some r => obtain ⟨_, _, _⟩ := r; rfl
    · simp only [hl, ↓reduceIte]; cases mergeT ls e c <;> rfl

theorem fixup_before_nil (t : Nat) (z : Z E) (h : z.before = []) : (fixup t z).before = [] := by
  obtain ⟨before, c, after⟩ := z
  simp only at h; subst h
  unfold fixup
  by_cases hc : t ≤ c.n
  · simp [hc]
  simp only [hc, ↓reduceIte]
  cases after with
  | nil => rfl
  | cons y as =>
    obtain ⟨e2, rs⟩ := y
    simp only
    by_cases hr : t - 1 < rs.n
    · simp only [hr, ↓reduceIte]; cases borrowR c e2 rs with
      | none => rfl
      | some r => obtain ⟨_, _, _⟩ := r; rfl
    · simp only [hr, ↓reduceIte]; cases mergeT c e2 rs <;> rfl

/-! ### `__bt_pop_max` / `__bt_pop_min`: no call of the comparator -/

/-- The last entry of the subtree out, with the subtree left: down the last
    kids, each fixed up first. -/
def popMax (t : Nat) : Nat → Tree E → Option (Tree E × E)
  | _, .leaf es =>
    match es.getLast? with
    | some x => some (.leaf es.dropLast, x)
    | none => none
  | 0, .node _ _ => none
  | f + 1, .node k0 rest =>
    let z := fixup t (zipAt k0 rest rest.length [])
    match popMax t f z.c with
    | some (c', x) => some ((⟨z.before, c', z.after⟩ : Z E).close, x)
    | none => none

/-- The first entry of the subtree out: down the first kids. -/
def popMin (t : Nat) : Nat → Tree E → Option (Tree E × E)
  | _, .leaf es =>
    match es with
    | x :: es' => some (.leaf es', x)
    | [] => none
  | 0, .node _ _ => none
  | f + 1, .node k0 rest =>
    let z := fixup t (zipAt k0 rest 0 [])
    match popMin t f z.c with
    | some (c', x) => some ((⟨z.before, c', z.after⟩ : Z E).close, x)
    | none => none

theorem zipAt_last_after : ∀ (rest : List (E × Tree E)) (k0 : Tree E) (acc : List (Tree E × E)),
    (zipAt k0 rest rest.length acc).after = [] := by
  intro rest
  induction rest with
  | nil => intro k0 acc; rfl
  | cons x rest ih => intro k0 acc; obtain ⟨e, c⟩ := x; exact ih c _

/-- `__bt_pop_max` takes the subtree's last entry out: the entries are the
    subtree's left and that one. -/
theorem popMax_flat (t : Nat) : ∀ (f : Nat) (tr tr' : Tree E) (x : E),
    popMax t f tr = some (tr', x) → tr.flat = tr'.flat ++ [x] := by
  intro f
  induction f with
  | zero =>
    intro tr tr' x h
    cases tr with
    | leaf es =>
      simp only [popMax] at h; split at h
      · next x0 hx => simp at h; obtain ⟨rfl, rfl⟩ := h; simp [Tree.flat, dropLast_getLast? hx]
      · cases h
    | node _ _ => simp [popMax] at h
  | succ f ih =>
    intro tr tr' x h
    cases tr with
    | leaf es =>
      simp only [popMax] at h; split at h
      · next x0 hx => simp at h; obtain ⟨rfl, rfl⟩ := h; simp [Tree.flat, dropLast_getLast? hx]
      · cases h
    | node k0 rest =>
      simp only [popMax] at h
      split at h
      · next c' x0 hp =>
        simp at h; obtain ⟨rfl, rfl⟩ := h
        have hc := ih _ _ _ hp
        have ha := fixup_after_nil t (zipAt k0 rest rest.length []) (zipAt_last_after rest k0 [])
        rw [Z.close_flat, ← zipAt_flat k0 rest rest.length, ← fixup_flat t]
        simp only [Z.flat, ha, flatRest, List.append_nil, hc, List.append_assoc]
      · cases h

/-- `__bt_pop_min` takes the subtree's first entry out. -/
theorem popMin_flat (t : Nat) : ∀ (f : Nat) (tr tr' : Tree E) (x : E),
    popMin t f tr = some (tr', x) → tr.flat = x :: tr'.flat := by
  intro f
  induction f with
  | zero =>
    intro tr tr' x h
    cases tr with
    | leaf es =>
      cases es with
      | nil => simp [popMin] at h
      | cons x0 es => simp [popMin] at h; obtain ⟨rfl, rfl⟩ := h; rfl
    | node _ _ => simp [popMin] at h
  | succ f ih =>
    intro tr tr' x h
    cases tr with
    | leaf es =>
      cases es with
      | nil => simp [popMin] at h
      | cons x0 es => simp [popMin] at h; obtain ⟨rfl, rfl⟩ := h; rfl
    | node k0 rest =>
      simp only [popMin] at h
      split at h
      · next c' x0 hp =>
        simp at h; obtain ⟨rfl, rfl⟩ := h
        have hc := ih _ _ _ hp
        have hb := fixup_before_nil t (zipAt k0 rest 0 []) (by cases rest <;> rfl)
        rw [Z.close_flat, ← zipAt_flat k0 rest 0, ← fixup_flat t]
        simp only [Z.flat, hb, flatB, List.nil_append, hc, List.cons_append]
      · cases h

/-! ### `__bt_remove_rec` -/

/-- What the comparator's search answers: a result and the calls still to
    go, or a panic (the tree is as it was: the search changes nothing). -/
inductive Res (α : Type) where
  | ok (a : α) (k : Nat)
  | panic

/-- The comparator's answer at a call, on the node's key `i` and `q`. -/
def cmpAt (orc : Nat → K → K → Int) (ks : List K) (q : K) (k i : Nat) : Int :=
  match ks[i]? with
  | some x => orc k x q
  | none => 0

/-- `__bt_lower`: the first entry not below `q`, by binary search over the
    node's keys; the comparator's answer at each call is the oracle's. -/
def lower (orc : Nat → K → K → Int) (ks : List K) (q : K) : Nat → Nat → Nat → Nat → Res Nat
  | lo, _, 0, k => .ok lo k
  | lo, hi, f + 1, k =>
    if lo < hi then
      match k with
      | 0 => .panic
      | k + 1 =>
        if cmpAt orc ks q k ((lo + hi) / 2) < 0 then lower orc ks q ((lo + hi) / 2 + 1) hi f k
        else lower orc ks q lo ((lo + hi) / 2) f k
    else .ok lo k

/-- The search at a node, and the equality test of the entry it found:
    where `q` is and whether it is there. -/
def find (orc : Nat → K → K → Int) (ks : List K) (q : K) (k : Nat) : Res (Nat × Bool) :=
  match lower orc ks q 0 ks.length (ks.length + 1) k with
  | .panic => .panic
  | .ok pos k1 =>
    match ks[pos]? with
    | none => .ok (pos, false) k1
    | some x =>
      match k1 with
      | 0 => .panic
      | k2 + 1 => .ok (pos, orc k2 x q == 0) k2

/-- A kid's removal, put back into its opened node. -/
def closeOut (z : Z E) : Out (Tree E × Option E) → Out (Tree E × Option E)
  | .panic (c', _) => .panic ((⟨z.before, c', z.after⟩ : Z E).close, none)
  | .ok (c', r) k => .ok ((⟨z.before, c', z.after⟩ : Z E).close, r) k

/-- `__bt_remove_rec` of `q` from the subtree `tr`, `t` the minimum degree,
    `key` an entry's key: the subtree as the run leaves it (at a panic, at
    the call that panicked) and the entry it took out. -/
def remove (t : Nat) (key : E → K) (orc : Nat → K → K → Int) (q : K) : Nat → Tree E → Nat → Out (Tree E × Option E)
  | _, .leaf es, k =>
    match find orc (es.map key) q k with
    | .panic => .panic (.leaf es, none)
    | .ok (_, false) k2 => .ok (.leaf es, none) k2
    | .ok (pos, true) k2 =>
      match es[pos]? with
      | some x => .ok (.leaf (es.eraseIdx pos), some x) k2
      | none => .ok (.leaf es, none) k2
  | 0, tr, k => .ok (tr, none) k
  | f + 1, .node k0 rest, k =>
    match find orc (rest.map (key ·.1)) q k with
    | .panic => .panic (.node k0 rest, none)
    | .ok (pos, true) k2 =>
      -- the entry is the separator after kid `pos`
      let z := zipAt k0 rest pos []
      match z.after with
      | (e, rc) :: as =>
        if t ≤ z.c.n then
          match popMax t f z.c with
          | some (lc', p) => .ok ((⟨z.before, lc', (p, rc) :: as⟩ : Z E).close, some e) k2
          | none => .ok (.node k0 rest, none) k2
        else if t ≤ rc.n then
          match popMin t f rc with
          | some (rc', p) => .ok ((⟨z.before, z.c, (p, rc') :: as⟩ : Z E).close, some e) k2
          | none => .ok (.node k0 rest, none) k2
        else
          match mergeT z.c e rc with
          | some m => closeOut ⟨z.before, m, as⟩ (remove t key orc q f m k2)
          | none => .ok (.node k0 rest, none) k2
      | [] => .ok (.node k0 rest, none) k2
    | .ok (pos, false) k2 =>
      let z := fixup t (zipAt k0 rest pos [])
      closeOut z (remove t key orc q f z.c k2)

/-- What the removal promises of a subtree: a panic, at any call of the
    comparator, leaves its entries as they were; a run that ends leaves
    them as they were, or with exactly one entry taken out (and handed
    back). -/
def Safe (tr : Tree E) : Out (Tree E × Option E) → Prop
  | .panic (tr', _) => tr'.flat = tr.flat
  | .ok (tr', none) _ => tr'.flat = tr.flat
  | .ok (tr', some x) _ => ∃ A B, tr.flat = A ++ x :: B ∧ tr'.flat = A ++ B

/-- A subtree's change in an opened node is the node's: the kids and
    entries around it stay. -/
theorem safe_close (z : Z E) (r : Out (Tree E × Option E)) (hz : Safe z.c r) :
    Safe z.close (closeOut z r) := by
  match r, hz with
  | .panic (c', _), hz => simp only [closeOut, Safe, Z.close_flat, Z.flat] at hz ⊢; rw [hz]
  | .ok (c', none) _, hz => simp only [closeOut, Safe, Z.close_flat, Z.flat] at hz ⊢; rw [hz]
  | .ok (c', some x) _, hz =>
    obtain ⟨A, B, h1, h2⟩ := hz
    refine ⟨flatB z.before ++ A, B ++ flatRest z.after, ?_, ?_⟩
    · simp [Z.close_flat, Z.flat, h1]
    · simp [Z.close_flat, Z.flat, h2]

/-- `Safe` asks only for a subtree's entries. -/
theorem safe_congr {tr tr2 : Tree E} {r : Out (Tree E × Option E)} (h : tr.flat = tr2.flat)
    (hs : Safe tr r) : Safe tr2 r := by
  match r, hs with
  | .panic (_, _), hs => simp only [Safe] at hs ⊢; rw [hs, h]
  | .ok (_, none) _, hs => simp only [Safe] at hs ⊢; rw [hs, h]
  | .ok (_, some x) _, hs => obtain ⟨A, B, h1, h2⟩ := hs; exact ⟨A, B, h ▸ h1, h2⟩

theorem eraseIdx_split {l : List E} {i : Nat} {x : E} (h : l[i]? = some x) :
    l = l.take i ++ x :: l.drop (i + 1) ∧ l.eraseIdx i = l.take i ++ l.drop (i + 1) := by
  refine ⟨?_, List.eraseIdx_eq_take_drop_succ l i⟩
  have hi : i < l.length := by
    rcases Nat.lt_or_ge i l.length with hi | hi
    · exact hi
    · simp [List.getElem?_eq_none hi] at h
  have hx : l[i] = x := by simpa [List.getElem?_eq_getElem hi] using h
  conv => lhs; rw [← List.take_append_drop i l]
  rw [List.drop_eq_getElem_cons hi, hx]

/-- **`btree_remove` against a comparator that panics.** At every call of
    the comparator the subtree holds each of its entries exactly once — a
    panic leaves its entries as they were — and a run that ends has taken
    out exactly the one entry it hands back, or none. -/
theorem remove_safe (t : Nat) (key : E → K) (orc : Nat → K → K → Int) (q : K) :
    ∀ (f : Nat) (tr : Tree E) (k : Nat), Safe tr (remove t key orc q f tr k) := by
  intro f
  induction f with
  | zero =>
    intro tr k
    cases tr with
    | leaf es =>
      simp only [remove]
      split
      · rfl
      · rfl
      · split
        · next x hx =>
          obtain ⟨h1, h2⟩ := eraseIdx_split hx
          exact ⟨_, _, h1, h2⟩
        · rfl
    | node k0 rest => rfl
  | succ f ih =>
    intro tr k
    cases tr with
    | leaf es =>
      simp only [remove]
      split
      · rfl
      · rfl
      · split
        · next x hx =>
          obtain ⟨h1, h2⟩ := eraseIdx_split hx
          exact ⟨_, _, h1, h2⟩
        · rfl
    | node k0 rest =>
      simp only [remove]
      split
      · rfl
      · next pos k2 _ =>
        -- found here: the predecessor, the successor, or the merge takes the slot
        have hzf := zipAt_flat k0 rest pos
        generalize hz : zipAt k0 rest pos [] = z at hzf
        obtain ⟨bef, lc, aft⟩ := z
        simp only
        cases aft with
        | nil => rfl
        | cons y as =>
          obtain ⟨e, rc⟩ := y
          simp only
          split
          · split
            · next lc' p hp =>
              have := popMax_flat t f _ _ _ hp
              refine ⟨flatB bef ++ lc.flat, rc.flat ++ flatRest as, ?_, ?_⟩
              · rw [← hzf]; simp [Z.flat, flatRest]
              · simp [Z.close_flat, Z.flat, flatRest, this]
            · rfl
          · split
            · split
              · next rc' p hp =>
                have := popMin_flat t f _ _ _ hp
                refine ⟨flatB bef ++ lc.flat, rc.flat ++ flatRest as, ?_, ?_⟩
                · rw [← hzf]; simp [Z.flat, flatRest]
                · simp [Z.close_flat, Z.flat, flatRest, this]
              · rfl
            · split
              · next m hm =>
                have hmf := mergeT_flat hm
                have hzm : (⟨bef, m, as⟩ : Z E).close.flat = (Tree.node k0 rest).flat := by
                  rw [← hzf, Z.close_flat]; simp [Z.flat, flatRest, hmf]
                exact safe_congr hzm (safe_close ⟨bef, m, as⟩ _ (ih m k2))
              · rfl
      · next pos k2 _ =>
        -- not here: fix the kid up, descend
        have hzf : (fixup t (zipAt k0 rest pos [])).close.flat = (Tree.node k0 rest).flat := by
          rw [Z.close_flat, fixup_flat, zipAt_flat]
        exact safe_congr hzf (safe_close _ _ (ih _ k2))

/-- `__bt_removed`: an inner root left without entries gives way to its
    only kid. -/
def shrink : Tree E → Tree E
  | .node k0 [] => k0
  | tr => tr

theorem shrink_flat (tr : Tree E) : (shrink tr).flat = tr.flat := by
  cases tr with
  | leaf _ => rfl
  | node k0 rest => cases rest <;> simp [shrink, Tree.flat, flatRest]

/-- `btree_remove`: the removal from the root, then the root's shrink. -/
def btreeRemove (t : Nat) (key : E → K) (orc : Nat → K → K → Int) (q : K) (f : Nat) (root : Tree E)
    (k : Nat) : Out (Tree E × Option E) :=
  match remove t key orc q f root k with
  | .panic r => .panic r
  | .ok (r, x) k' => .ok (shrink r, x) k'

/-- `btree_remove` against a comparator that panics at any call: the tree
    the unwind finds holds each of its entries exactly once, its entries
    as they were; a removal that ends took out exactly the one entry it
    hands back, or none. -/
theorem btreeRemove_safe (t : Nat) (key : E → K) (orc : Nat → K → K → Int) (q : K) (f : Nat)
    (root : Tree E) (k : Nat) : Safe root (btreeRemove t key orc q f root k) := by
  have h := remove_safe t key orc q f root k
  unfold btreeRemove
  revert h
  generalize remove t key orc q f root k = r
  intro h
  match r, h with
  | .panic _, h => exact h
  | .ok (r, none) _, h => simp only [Safe] at h ⊢; rw [shrink_flat, h]
  | .ok (r, some x) _, h => obtain ⟨A, B, h1, h2⟩ := h; exact ⟨A, B, h1, by rw [shrink_flat, h2]⟩

end BT
end B
