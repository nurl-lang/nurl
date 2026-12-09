module

public import B.Vec

@[expose] public section

/-!
# B16: the symbol table (`stdlib/core/symtab.nu`)

`nurl_sym_new` makes a table: a header of nine slots (`nurl_zalloc 72`)
naming the parallel arrays `names`, `types`, `lens` and `prev` (`cap`
entries, 64 at first), and `buckets` (`nb` slots, 4096, zeroed). Entry `k`
holds its key's copy in `names[k]` and its value's in `types[k]` (`lens[k]`
is the value's length). A bucket holds 1 + the index of the latest entry
whose key hashes to it, 0 for none, and `prev[k]` the same for the entries
before `k` in `k`'s bucket. `__sym_find` walks that chain from the key's
bucket, comparing keys (`strcmp`). `nurl_sym_get` copies out the value of
the entry it finds, or answers `` for none. `nurl_sym_def` replaces a found
entry's value in place (the old copy freed). Otherwise it grows the arrays
when full (`__sym_grow`: twice the entries, the `count` entries copied, the
old arrays freed), appends the entry, links it at the head of its bucket,
and, once there are more than twice as many entries as buckets, rehashes
(`__sym_rehash`: the buckets freed, four times as many zeroed, and every
entry relinked in order). `nurl_sym_free` frees every key and value copy,
then the arrays and the header. `SymTab` (`symtab_new`, `symtab_def`,
`symtab_get`, its `% Drop`) is the owning handle over those.

The model runs that code on the provenance heap of `B/Vec.lean`, with the
hash an arbitrary function and keys compared for equality. It relates a
table to the list of its entries (`SymRep`):
* the keys are distinct;
* the count is the list's length, at most `cap`;
* each array is a live block of its own;
* entry `k`'s cells hold its key and value;
* every bucket and `prev` slot holds exactly the link the chains above
  describe (`lastBelow`).

The links are stated slot by slot, so a chain is never walked to state
them. As a result:
* `nurl_sym_new` represents the empty list in five fresh blocks
  (`B.ST.new_ok`).
* `__sym_find`'s walk only visits entries in its bucket, each index below
  the one before, so it stops. It answers exactly the index of the entry
  with that key, or -1 (`B.ST.find_ok`, `B.ST.find_absent`).
* `nurl_sym_get` answers the bound value or none (`B.ST.get_found`,
  `B.ST.get_absent`).
* `nurl_sym_def` on a bound key represents the list with that entry's value
  replaced. It hands the old value out (to be freed) exactly once, and
  allocates and frees no block (`B.ST.def_replace`).
* `nurl_sym_def` on a new key represents the list with the entry appended,
  through any growth and any rehash. The growth copies each entry once and
  frees only the old arrays; the rehash relinks every entry
  (`B.ST.def_insert`).
* `nurl_sym_free` hands out every entry once and frees each array and the
  header once (`B.ST.free_ok`).
* No step reads or writes outside a live block, so none touches a freed
  one.

The header's nine slots are the record `Tab` (its block is live with nine
cells throughout). `lens[k]` is kept with `types[k]`: every step that writes
one writes the other at the same index, so the model folds it into the
value's cell. The key and value copies are values in the cells: a step that
frees one is a step that hands it out.
-/

namespace B

namespace ST

open A1 (upd)

variable {K V : Type} [DecidableEq K]

/-- A cell of the table's blocks: a key copy, a value copy, or a link. -/
inductive SC (K V : Type) where
  | key (k : K)
  | val (v : V)
  | num (n : Nat)

/-- The header's slots: the blocks and the counts. -/
structure Tab where
  hd : Nat
  names : Nat
  types : Nat
  prev : Nat
  bkts : Nat
  count : Nat
  cap : Nat
  nb : Nat

/-- 1 + the greatest `j < n` with `P j`, or 0. -/
def lastBelow (P : Nat → Bool) : Nat → Nat
  | 0 => 0
  | n + 1 => if P n then n + 1 else lastBelow P n

/-- The greatest `j < n` with `Q j`. -/
def findLast (Q : Nat → Bool) : Nat → Option Nat
  | 0 => none
  | n + 1 => if Q n then some n else findLast Q n

/-- Entry `j` of `es` is in bucket `b` of `nb`. -/
def inB (hash : K → Nat) (nb : Nat) (es : List (K × V)) (b j : Nat) : Bool :=
  match es[j]? with
  | some e => hash e.1 % nb == b
  | none => false

def ldNum (h : Heap (SC K V)) (b i : Nat) : Option Nat :=
  match h.load b i with
  | some (.num n) => some n
  | _ => none

def ldKey (h : Heap (SC K V)) (b i : Nat) : Option K :=
  match h.load b i with
  | some (.key k) => some k
  | _ => none

def ldVal (h : Heap (SC K V)) (b i : Nat) : Option V :=
  match h.load b i with
  | some (.val v) => some v
  | _ => none

/-- `__sym_find`'s loop from link `c`: the entry's key compared, then on to
    its `prev` link, which must lie below it. -/
def walk (h : Heap (SC K V)) (t : Tab) (name : K) : Nat → Option Int
  | 0 => some (-1)
  | c + 1 =>
    match ldKey h t.names c with
    | none => none
    | some k =>
      if k = name then some c else
      match ldNum h t.prev c with
      | none => none
      | some p => if _hp : p ≤ c then walk h t name p else none
termination_by c => c

/-- `__sym_find`: the key's bucket, then its chain. -/
def find (hash : K → Nat) (h : Heap (SC K V)) (t : Tab) (name : K) : Option Int :=
  match ldNum h t.bkts (hash name % t.nb) with
  | none => none
  | some c => walk h t name c

/-- `nurl_sym_get`: the found entry's value (copied out), or none (``). -/
def get (hash : K → Nat) (h : Heap (SC K V)) (t : Tab) (name : K) : Option (Option V) :=
  match find hash h t name with
  | none => none
  | some f => if f < 0 then some none else (ldVal h t.types f.toNat).map some

/-- `t` represents `es`: distinct keys, the count, the live blocks, the
    entries' cells and every link. -/
def SymRep (hash : K → Nat) (h : Heap (SC K V)) (t : Tab) (es : List (K × V)) : Prop :=
  (∀ i j (hi : i < es.length) (hj : j < es.length), es[i].1 = es[j].1 → i = j) ∧
  t.count = es.length ∧ t.count ≤ t.cap ∧ 0 < t.nb ∧ 0 < t.cap ∧
  [t.hd, t.names, t.types, t.prev, t.bkts].Nodup ∧
  h.live t.hd = true ∧ h.size t.hd = 9 ∧
  h.live t.names = true ∧ h.size t.names = t.cap ∧
  h.live t.types = true ∧ h.size t.types = t.cap ∧
  h.live t.prev = true ∧ h.size t.prev = t.cap ∧
  h.live t.bkts = true ∧ h.size t.bkts = t.nb ∧
  (∀ i (hi : i < es.length), h.cell t.names i = some (.key es[i].1) ∧ h.cell t.types i = some (.val es[i].2) ∧
    h.cell t.prev i = some (.num (lastBelow (inB hash t.nb es (hash es[i].1 % t.nb)) i))) ∧
  ∀ b, b < t.nb → h.cell t.bkts b = some (.num (lastBelow (inB hash t.nb es b) es.length))

/-! ### `lastBelow` and `findLast` -/

theorem lastBelow_le (P : Nat → Bool) : ∀ n, lastBelow P n ≤ n
  | 0 => Nat.le_refl _
  | n + 1 => by
    simp only [lastBelow]; split
    · exact Nat.le_refl _
    · have := lastBelow_le P n; omega

theorem lastBelow_congr {P Q : Nat → Bool} : ∀ n, (∀ j, j < n → P j = Q j) → lastBelow P n = lastBelow Q n
  | 0, _ => rfl
  | n + 1, e => by
    simp only [lastBelow, e n (by omega), lastBelow_congr n (fun j hj => e j (by omega))]

theorem findLast_none {Q : Nat → Bool} : ∀ n, (∀ j, j < n → Q j = false) → findLast Q n = none
  | 0, _ => rfl
  | n + 1, e => by simp only [findLast, e n (by omega), Bool.false_eq_true, ↓reduceIte]; exact findLast_none n
                    (fun j hj => e j (by omega))

theorem findLast_unique {Q : Nat → Bool} {j0 : Nat} (hq : Q j0 = true) (hu : ∀ j, Q j = true → j = j0) :
    ∀ n, j0 < n → findLast Q n = some j0
  | 0, h => absurd h (by omega)
  | n + 1, h => by
    simp only [findLast]
    by_cases hn : n = j0
    · subst hn; rw [ite_eq_left hq]
    · have : Q n = false := by
        cases e : Q n
        · rfl
        · exact absurd (hu n e) hn
      rw [this]; simp only [Bool.false_eq_true, ↓reduceIte]
      exact findLast_unique hq hu n (by omega)

/-! ### The walk -/

omit [DecidableEq K] in
theorem inB_eq {hash : K → Nat} {nb : Nat} {es : List (K × V)} {b j : Nat} (hj : j < es.length) :
    inB hash nb es b j = (hash es[j].1 % nb == b) := by
  simp [inB, List.getElem?_eq_getElem hj]

/-- `__sym_find`'s walk from bucket `b`'s link after the first `m` entries
    finds the latest entry below `m` in that bucket with the key, or -1. -/
theorem walk_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es)
    (name : K) (b : Nat) : ∀ m, m ≤ es.length →
    walk h t name (lastBelow (inB hash t.nb es b) m) =
      some ((findLast (fun j => inB hash t.nb es b j && decide ((es[j]?.map (·.1)) = some name)) m).elim
        (-1) (fun j => (j : Int))) := by
  obtain ⟨_, hcnt, hcap, _, _, _, _, _, hln, hsn, _, _, hlp, hsp, _, _, hcells, _⟩ := hr
  intro m
  induction m with
  | zero => intro _; simp [lastBelow, findLast, walk]
  | succ m ih =>
    intro hm
    have hmlt : m < es.length := by omega
    by_cases hp : inB hash t.nb es b m = true
    · obtain ⟨c1, _, c3⟩ := hcells m hmlt
      have hk : ldKey h t.names m = some es[m].1 := by
        simp only [ldKey, Heap.load, hln, true_and]; rw [ite_eq_left (by omega), c1]
      have hb : hash es[m].1 % t.nb = b := by rw [inB_eq hmlt] at hp; simpa using hp
      simp only [lastBelow, hp, ↓reduceIte, findLast, List.getElem?_eq_getElem hmlt, Option.map_some,
        Option.some.injEq, Bool.true_and]
      rw [walk, hk]
      by_cases hn : es[m].1 = name
      · simp [hn]
      · have hprev : ldNum h t.prev m = some (lastBelow (inB hash t.nb es b) m) := by
          simp only [ldNum, Heap.load, hlp, true_and]; rw [ite_eq_left (by omega), c3, hb]
        have hle := lastBelow_le (inB hash t.nb es b) m
        simp only [hn, ↓reduceIte, hprev, hle, ↓reduceDIte, decide_false, Bool.false_eq_true]
        exact ih (by omega)
    · have hp' : inB hash t.nb es b m = false := by simpa using hp
      simp only [lastBelow, hp', Bool.false_eq_true, ↓reduceIte, findLast, Bool.false_and]
      exact ih (by omega)

/-- `__sym_find` of a bound key answers its entry's index. -/
theorem find_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es)
    {j : Nat} (hj : j < es.length) (name : K) (hk : es[j].1 = name) : find hash h t name = some (j : Int) := by
  have hr' := hr
  obtain ⟨huniq, hcnt, _, hnb, _, _, _, _, _, _, _, _, _, _, hlb, hsb, _, hbk⟩ := hr'
  have hbl : ldNum h t.bkts (hash name % t.nb) = some (lastBelow (inB hash t.nb es (hash name % t.nb)) es.length) := by
    simp only [ldNum, Heap.load, hlb, true_and]
    rw [ite_eq_left (by rw [hsb]; exact Nat.mod_lt _ hnb), hbk _ (Nat.mod_lt _ hnb)]
  simp only [find, hbl]
  rw [walk_ok hr name _ es.length (Nat.le_refl _), findLast_unique (j0 := j) _ _ es.length hj]
  · rfl
  · simp [inB_eq hj, hk]
    exact ⟨es[j].2, by rw [List.getElem?_eq_getElem hj, ← hk]⟩
  · intro i hi
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hi
    obtain ⟨-, hi2⟩ := hi
    cases e : es[i]? with
    | none => rw [e] at hi2; simp at hi2
    | some x =>
      obtain ⟨hil, hx⟩ := List.getElem?_eq_some_iff.mp e
      rw [e] at hi2; simp at hi2
      exact huniq i j hil hj (by rw [hx, hi2, hk])

/-- `__sym_find` of an unbound key answers -1. -/
theorem find_absent {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es)
    (name : K) (hn : ∀ j (hj : j < es.length), es[j].1 ≠ name) : find hash h t name = some (-1) := by
  have hr' := hr
  obtain ⟨_, _, _, hnb, _, _, _, _, _, _, _, _, _, _, hlb, hsb, _, hbk⟩ := hr'
  have hbl : ldNum h t.bkts (hash name % t.nb) = some (lastBelow (inB hash t.nb es (hash name % t.nb)) es.length) := by
    simp only [ldNum, Heap.load, hlb, true_and]
    rw [ite_eq_left (by rw [hsb]; exact Nat.mod_lt _ hnb), hbk _ (Nat.mod_lt _ hnb)]
  simp only [find, hbl]
  rw [walk_ok hr name _ es.length (Nat.le_refl _), findLast_none]
  · rfl
  · intro i hi
    simp only [List.getElem?_eq_getElem hi, Option.map_some, Option.some.injEq, hn i hi, decide_false,
      Bool.and_false]

/-- `nurl_sym_get` of a bound key answers its value. -/
theorem get_found {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es)
    {j : Nat} (hj : j < es.length) (name : K) (hk : es[j].1 = name) : get hash h t name = some (some es[j].2) := by
  have hf := find_ok hr hj name hk
  obtain ⟨_, hcnt, hcap, _, _, _, _, _, _, _, hlt, hst, _, _, _, _, hcells, _⟩ := hr
  have hv : ldVal h t.types j = some es[j].2 := by
    simp only [ldVal, Heap.load, hlt, true_and]; rw [ite_eq_left (by omega), (hcells j hj).2.1]
  simp only [get, hf, Int.toNat_natCast, hv, Option.map_some]
  rw [ite_eq_right (by omega)]

/-- `nurl_sym_get` of an unbound key answers none (``). -/
theorem get_absent {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es)
    (name : K) (hn : ∀ j (hj : j < es.length), es[j].1 ≠ name) : get hash h t name = some none := by
  simp only [get, find_absent hr name hn]; rfl


/-! ### Stores, and the steps that change the table -/

section Gen
variable {α : Type}

/-- A heap after a store to slot `i` of block `d`. -/
def setC (h : Heap α) (d i : Nat) (x : α) : Heap α :=
  { h with cell := upd h.cell d (upd (h.cell d) i (some x)) }

theorem store_eq {h : Heap α} {d i : Nat} {x : α} (hl : h.live d = true) (hi : i < h.size d) :
    h.store d i x = some (setC h d i x) := by
  simp [Heap.store, hl, hi, setC]

theorem setC_cell (h : Heap α) (d i : Nat) (x : α) (b j : Nat) :
    (setC h d i x).cell b j = if b = d ∧ j = i then some x else h.cell b j := by
  show (upd h.cell d (upd (h.cell d) i (some x))) b j = _
  by_cases hb : b = d <;> by_cases hj : j = i <;> simp [upd, hb, hj]

theorem setC_other (h : Heap α) (d i : Nat) (x : α) {b : Nat} (hb : b ≠ d) : (setC h d i x).cell b = h.cell b := by
  funext j; rw [setC_cell, ite_eq_right (fun e => hb e.1)]

/-- `memcpy` of the first `k` cells of `s` into `d`. -/
def copyN (h : Heap α) (s d : Nat) : Nat → Option (Heap α)
  | 0 => some h
  | k + 1 =>
    match copyN h s d k with
    | none => none
    | some h1 =>
      match h1.load s k with
      | none => none
      | some x => h1.store d k x

theorem copyN_ok {s d : Nat} (hsd : s ≠ d) : ∀ (k : Nat) (h : Heap α), h.live s = true → h.live d = true →
    k ≤ h.size s → k ≤ h.size d → (∀ i, i < k → (h.cell s i).isSome) →
    ∃ h', copyN h s d k = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ d → h'.cell b = h.cell b) ∧ ∀ i, h'.cell d i = if i < k then h.cell s i else h.cell d i := by
  intro k
  induction k with
  | zero =>
    intro h _ _ _ _ _
    exact ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun i => by rw [ite_eq_right (by omega)]⟩
  | succ k ih =>
    intro h hls hld hks hkd hsome
    obtain ⟨h1, e1, hlv, hsz, hn, hoth, hcell⟩ := ih h hls hld (by omega) (by omega) (fun i hi => hsome i (by omega))
    obtain ⟨x, hx⟩ := Option.isSome_iff_exists.mp (hsome k (by omega))
    have hload : h1.load s k = some x := by
      simp only [Heap.load, hlv, hls, hsz, true_and]; rw [ite_eq_left (by omega), hoth s hsd]; exact hx
    refine ⟨setC h1 d k x, ?_, hlv, hsz, hn, fun b hb => ?_, fun i => ?_⟩
    · simp only [copyN, e1, hload]; exact store_eq (by rw [hlv]; exact hld) (by rw [hsz]; omega)
    · rw [setC_other _ _ _ _ hb]; exact hoth b hb
    · rw [setC_cell]
      by_cases hik : i = k
      · subst hik; rw [ite_eq_left ⟨rfl, rfl⟩, ite_eq_left (by omega), hx]
      · rw [ite_eq_right (fun e => hik e.2), hcell i]
        by_cases hlt : i < k
        · rw [ite_eq_left hlt, ite_eq_left (by omega)]
        · rw [ite_eq_right hlt, ite_eq_right (by omega)]

end Gen

/-- `nurl_zalloc n`: a fresh block of `n` zeroed slots. -/
def zalloc (h : Heap (SC K V)) (n : Nat) : Heap (SC K V) × Nat :=
  ({ live := upd h.live h.nid true, size := upd h.size h.nid n,
     cell := upd h.cell h.nid (fun i => if i < n then some (.num 0) else none), nid := h.nid + 1 }, h.nid)

/-- `nurl_sym_new`: the header, the three arrays of 64 entries and 4096
    zeroed buckets. -/
def symNew (h : Heap (SC K V)) : Heap (SC K V) × Tab :=
  let a := h.alloc 9
  let b := a.1.alloc 64
  let c := b.1.alloc 64
  let d := c.1.alloc 64
  let e := zalloc d.1 4096
  (e.1, ⟨a.2, b.2, c.2, d.2, e.2, 0, 64, 4096⟩)

/-- `__sym_grow`: arrays of twice the entries, the `count` entries copied
    across, the old arrays freed. -/
def grow (h : Heap (SC K V)) (t : Tab) : Option (Heap (SC K V) × Tab) :=
  let a := h.alloc (t.cap * 2)
  let b := a.1.alloc (t.cap * 2)
  let c := b.1.alloc (t.cap * 2)
  match copyN c.1 t.names a.2 t.count with
  | none => none
  | some h1 =>
    match copyN h1 t.types b.2 t.count with
    | none => none
    | some h2 =>
      match copyN h2 t.prev c.2 t.count with
      | none => none
      | some h3 =>
        match h3.free t.names with
        | none => none
        | some h4 =>
          match h4.free t.types with
          | none => none
          | some h5 => (h5.free t.prev).map fun h6 =>
              (h6, { t with names := a.2, types := b.2, prev := c.2, cap := t.cap * 2 })

/-- `__sym_rehash`'s loop: entry `k` linked at the head of its bucket of
    `nb`, for the first `k` entries. -/
def relink (hash : K → Nat) (h : Heap (SC K V)) (names prev bkts nb : Nat) : Nat → Option (Heap (SC K V))
  | 0 => some h
  | k + 1 =>
    match relink hash h names prev bkts nb k with
    | none => none
    | some h1 =>
      match ldKey h1 names k with
      | none => none
      | some nm =>
        match ldNum h1 bkts (hash nm % nb) with
        | none => none
        | some c =>
          match h1.store prev k (.num c) with
          | none => none
          | some h2 => h2.store bkts (hash nm % nb) (.num (k + 1))

/-- `__sym_rehash`: the buckets freed, four times as many zeroed, every
    entry relinked in order. -/
def rehash (hash : K → Nat) (h : Heap (SC K V)) (t : Tab) : Option (Heap (SC K V) × Tab) :=
  match h.free t.bkts with
  | none => none
  | some h1 =>
    (relink hash (zalloc h1 (t.nb * 4)).1 t.names t.prev (zalloc h1 (t.nb * 4)).2 (t.nb * 4) t.count).map
      fun h2 => (h2, { t with bkts := (zalloc h1 (t.nb * 4)).2, nb := t.nb * 4 })

/-- `nurl_sym_def`: a found entry's value replaced (the old copy handed
    out, to be freed); else the entry appended (after a growth when full),
    linked at the head of its bucket, and the buckets rehashed once there
    are more than twice as many entries. -/
def symDef (hash : K → Nat) (h : Heap (SC K V)) (t : Tab) (name : K) (v : V) :
    Option (Heap (SC K V) × Tab × Option V) :=
  match find hash h t name with
  | none => none
  | some f =>
    if 0 ≤ f then
      match ldVal h t.types f.toNat with
      | none => none
      | some old => (h.store t.types f.toNat (.val v)).map fun h1 => (h1, t, some old)
    else
      match (if t.cap ≤ t.count then grow h t else some (h, t)) with
      | none => none
      | some (h1, t1) =>
        match ldNum h1 t1.bkts (hash name % t1.nb) with
        | none => none
        | some c =>
          match h1.store t1.names t1.count (.key name) with
          | none => none
          | some h2 =>
            match h2.store t1.types t1.count (.val v) with
            | none => none
            | some h3 =>
              match h3.store t1.prev t1.count (.num c) with
              | none => none
              | some h4 =>
                match h4.store t1.bkts (hash name % t1.nb) (.num (t1.count + 1)) with
                | none => none
                | some h5 =>
                  if 2 * t1.nb < t1.count + 1 then
                    (rehash hash h5 { t1 with count := t1.count + 1 }).map fun r => (r.1, r.2, none)
                  else some (h5, { t1 with count := t1.count + 1 }, none)

/-- `nurl_sym_free`'s loop: the first `k` entries' key and value copies,
    handed out (each to `nurl_free`). -/
def collect (h : Heap (SC K V)) (t : Tab) : Nat → Option (List (K × V))
  | 0 => some []
  | k + 1 =>
    match collect h t k with
    | none => none
    | some l =>
      match ldKey h t.names k, ldVal h t.types k with
      | some a, some b => some (l ++ [(a, b)])
      | _, _ => none

/-- `nurl_sym_free`: every entry's copies handed out, then the arrays, the
    buckets and the header freed. -/
def symFree (h : Heap (SC K V)) (t : Tab) : Option (Heap (SC K V) × List (K × V)) :=
  match collect h t t.count with
  | none => none
  | some l =>
    match h.free t.names with
    | none => none
    | some h1 =>
      match h1.free t.types with
      | none => none
      | some h2 =>
        match h2.free t.prev with
        | none => none
        | some h3 =>
          match h3.free t.bkts with
          | none => none
          | some h4 => (h4.free t.hd).map fun h5 => (h5, l)


/-! ### The step theorems -/

section Gen2
variable {α : Type}

theorem alloc_live (h : Heap α) (n b : Nat) : (h.alloc n).1.live b = if b = h.nid then true else h.live b := by
  simp [Heap.alloc, upd]
theorem alloc_size (h : Heap α) (n b : Nat) : (h.alloc n).1.size b = if b = h.nid then n else h.size b := by
  simp [Heap.alloc, upd]
theorem alloc_cell (h : Heap α) (n b : Nat) :
    (h.alloc n).1.cell b = if b = h.nid then (fun _ => none) else h.cell b := by
  simp [Heap.alloc, upd]
theorem alloc_nid (h : Heap α) (n : Nat) : (h.alloc n).1.nid = h.nid + 1 := rfl
theorem alloc_id (h : Heap α) (n : Nat) : (h.alloc n).2 = h.nid := rfl

theorem free_eq {h : Heap α} {b : Nat} (hl : h.live b = true) :
    h.free b = some { h with live := upd h.live b false } := by simp [Heap.free, hl]

theorem live_lt {h : Heap α} (hw : h.WF) {b : Nat} (hl : h.live b = true) : b < h.nid :=
  Nat.lt_of_not_le fun hc => by rw [hw b hc] at hl; cases hl

end Gen2

omit [DecidableEq K] in
theorem rep_ne {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es) :
    t.hd ≠ t.names ∧ t.hd ≠ t.types ∧ t.hd ≠ t.prev ∧ t.hd ≠ t.bkts ∧ t.names ≠ t.types ∧
      t.names ≠ t.prev ∧ t.names ≠ t.bkts ∧ t.types ≠ t.prev ∧ t.types ≠ t.bkts ∧ t.prev ≠ t.bkts := by
  have hnd := hr.2.2.2.2.2.1
  simp only [List.nodup_cons, List.mem_cons, List.not_mem_nil, or_false, not_or, List.nodup_nil] at hnd
  omega

omit [DecidableEq K] in
theorem inB_append_lt {hash : K → Nat} {nb : Nat} {es : List (K × V)} {e : K × V} {b i : Nat}
    (hi : i < es.length) : inB hash nb (es ++ [e]) b i = inB hash nb es b i := by
  simp only [inB, List.getElem?_append_left hi]

omit [DecidableEq K] in
theorem inB_append_len {hash : K → Nat} {nb : Nat} {es : List (K × V)} {e : K × V} {b : Nat} :
    inB hash nb (es ++ [e]) b es.length = (hash e.1 % nb == b) := by
  simp [inB]

/-- `nurl_sym_def` of a bound key: the entry's value replaced in place, the
    old copy handed out (to be freed) once, no block allocated or freed. -/
theorem def_replace {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)}
    (hr : SymRep hash h t es) {j : Nat} (hj : j < es.length) (name : K) (hk : es[j].1 = name) (v : V) :
    ∃ h', symDef hash h t name v = some (h', t, some es[j].2) ∧ SymRep hash h' t (es.set j (name, v)) ∧
      h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧ ∀ b, b ≠ t.types → h'.cell b = h.cell b := by
  have hf := find_ok hr hj name hk
  have hne := rep_ne hr
  obtain ⟨huniq, hcnt, hle, hnb, hcap, hnd, hlh, hsh, hln, hsn, hlt, hst, hlp, hsp, hlb, hsb, hcells, hbk⟩ := hr
  have hv : ldVal h t.types j = some es[j].2 := by
    simp only [ldVal, Heap.load, hlt, true_and]; rw [ite_eq_left (by omega), (hcells j hj).2.1]
  have hkey : ∀ i (hi : i < es.length), ((es.set j (name, v))[i]'(by simpa using hi)).1 = es[i].1 := by
    intro i hi; rw [List.getElem_set]; split
    · subst_vars; rfl
    · rfl
  have hval : ∀ i (hi : i < es.length), ((es.set j (name, v))[i]'(by simpa using hi)).2 =
      if j = i then v else es[i].2 := by
    intro i hi; rw [List.getElem_set]; split <;> rfl
  have hinB : ∀ b, inB hash t.nb (es.set j (name, v)) b = inB hash t.nb es b := by
    intro b; funext i
    by_cases hi : i < es.length
    · simp only [inB, List.getElem?_eq_getElem (show i < (es.set j (name, v)).length by simpa using hi),
        List.getElem?_eq_getElem hi, hkey i hi]
    · simp only [inB, List.getElem?_eq_none (show (es.set j (name, v)).length ≤ i by simp; omega),
        List.getElem?_eq_none (show es.length ≤ i by omega)]
  refine ⟨setC h t.types j (.val v), ?_, ⟨fun a b ha hb e => ?_, by simpa using hcnt, hle, hnb, hcap, hnd,
    hlh, hsh, hln, hsn, hlt, hst, hlp, hsp, hlb, hsb, fun i hi => ?_, fun b hb => ?_⟩, rfl, rfl, rfl,
    fun b hb => setC_other _ _ _ _ hb⟩
  · simp only [symDef, hf, show (0 : Int) ≤ (j : Int) by omega, ↓reduceIte, Int.toNat_natCast, hv,
      store_eq hlt (show j < h.size t.types by omega), Option.map_some]
  · simp only [List.length_set] at ha hb
    rw [hkey a ha, hkey b hb] at e; exact huniq a b ha hb e
  · simp only [List.length_set] at hi
    obtain ⟨c1, c2, c3⟩ := hcells i hi
    refine ⟨by rw [setC_other _ _ _ _ hne.2.2.2.2.1, c1, hkey i hi], ?_, ?_⟩
    · rw [setC_cell, hval i hi]
      by_cases hji : j = i
      · subst hji; rw [ite_eq_left ⟨rfl, rfl⟩, ite_eq_left rfl]
      · rw [ite_eq_right (fun e => hji e.2.symm), ite_eq_right hji, c2]
    · rw [setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.2.2.1), c3, hinB, hkey i hi]
  · rw [setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.2.2.2.1), hbk b hb, hinB, List.length_set]

omit [DecidableEq K] in
/-- The four stores that append an entry to a table with a free slot, its
    link the bucket's old head. -/
theorem push_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es)
    (hroom : t.count < t.cap) (name : K) (hn : ∀ j (hj : j < es.length), es[j].1 ≠ name) (v : V) :
    ∃ c h2 h3 h4 h', ldNum h t.bkts (hash name % t.nb) = some c ∧ h.store t.names t.count (.key name) = some h2 ∧
      h2.store t.types t.count (.val v) = some h3 ∧ h3.store t.prev t.count (.num c) = some h4 ∧
      h4.store t.bkts (hash name % t.nb) (.num (t.count + 1)) = some h' ∧
      SymRep hash h' { t with count := t.count + 1 } (es ++ [(name, v)]) ∧ h'.live = h.live ∧
      h'.size = h.size ∧ h'.nid = h.nid ∧
      ∀ b, b ∉ [t.names, t.types, t.prev, t.bkts] → h'.cell b = h.cell b := by
  have hne := rep_ne hr
  obtain ⟨huniq, hcnt, hle, hnb, hcap, hnd, hlh, hsh, hln, hsn, hlt, hst, hlp, hsp, hlb, hsb, hcells, hbk⟩ := hr
  generalize hbh : hash name % t.nb = bh
  have hbhlt : bh < t.nb := by rw [← hbh]; exact Nat.mod_lt _ hnb
  have hc : ldNum h t.bkts bh = some (lastBelow (inB hash t.nb es bh) es.length) := by
    simp only [ldNum, Heap.load, hlb, true_and]; rw [ite_eq_left (by omega), hbk bh hbhlt]
  generalize hcv : lastBelow (inB hash t.nb es bh) es.length = c at hc
  let h2 := setC h t.names t.count (.key name)
  let h3 := setC h2 t.types t.count (.val v)
  let h4 := setC h3 t.prev t.count (.num c)
  let h5 := setC h4 t.bkts bh (.num (t.count + 1))
  have e2 : h.store t.names t.count (.key name) = some h2 := store_eq hln (by omega)
  have e3 : h2.store t.types t.count (.val v) = some h3 := store_eq hlt (show t.count < h.size t.types by omega)
  have e4 : h3.store t.prev t.count (.num c) = some h4 := store_eq hlp (show t.count < h.size t.prev by omega)
  have e5 : h4.store t.bkts bh (.num (t.count + 1)) = some h5 := store_eq hlb (show bh < h.size t.bkts by omega)
  -- the cells of h5, block by block
  have cN : h5.cell t.names = upd (h.cell t.names) t.count (some (.key name)) := by
    funext i
    show (setC (setC (setC (setC h _ _ _) _ _ _) _ _ _) _ _ _).cell t.names i = _
    rw [setC_other _ _ _ _ hne.2.2.2.2.2.2.1, setC_other _ _ _ _ hne.2.2.2.2.2.1,
      setC_other _ _ _ _ hne.2.2.2.2.1, setC_cell]
    simp only [true_and, upd]
  have cT : h5.cell t.types = upd (h.cell t.types) t.count (some (.val v)) := by
    funext i
    show (setC (setC (setC (setC h _ _ _) _ _ _) _ _ _) _ _ _).cell t.types i = _
    rw [setC_other _ _ _ _ hne.2.2.2.2.2.2.2.2.1, setC_other _ _ _ _ hne.2.2.2.2.2.2.2.1, setC_cell,
      setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.1)]
    simp only [true_and, upd]
  have cP : h5.cell t.prev = upd (h.cell t.prev) t.count (some (.num c)) := by
    funext i
    show (setC (setC (setC (setC h _ _ _) _ _ _) _ _ _) _ _ _).cell t.prev i = _
    rw [setC_other _ _ _ _ hne.2.2.2.2.2.2.2.2.2, setC_cell, setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.2.2.1),
      setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.1)]
    simp only [true_and, upd]
  have cB : h5.cell t.bkts = upd (h.cell t.bkts) bh (some (.num (t.count + 1))) := by
    funext i
    show (setC (setC (setC (setC h _ _ _) _ _ _) _ _ _) _ _ _).cell t.bkts i = _
    rw [setC_cell, setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.2.2.2.2),
      setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.2.2.2.1), setC_other _ _ _ _ (Ne.symm hne.2.2.2.2.2.2.1)]
    simp only [true_and, upd]
  have cO : ∀ b, b ∉ [t.names, t.types, t.prev, t.bkts] → h5.cell b = h.cell b := by
    intro b hb
    simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hb
    show (setC (setC (setC (setC h _ _ _) _ _ _) _ _ _) _ _ _).cell b = _
    rw [setC_other _ _ _ _ hb.2.2.2, setC_other _ _ _ _ hb.2.2.1, setC_other _ _ _ _ hb.2.1,
      setC_other _ _ _ _ hb.1]
  have hlen : (es ++ [(name, v)]).length = es.length + 1 := by simp
  refine ⟨c, h2, h3, h4, h5, hc, e2, e3, e4, e5, ⟨fun a b ha hb e => ?_, by simp [hcnt], by simp; omega, hnb, hcap, hnd, hlh, hsh, hln,
    hsn, hlt, hst, hlp, hsp, hlb, hsb, fun i hi => ?_, fun b hb => ?_⟩, rfl, rfl, rfl, cO⟩
  · rw [hlen] at ha hb
    by_cases hal : a < es.length <;> by_cases hbl : b < es.length
    · rw [List.getElem_append_left hal, List.getElem_append_left hbl] at e; exact huniq a b hal hbl e
    · rw [List.getElem_append_left hal, List.getElem_append_right (by omega)] at e
      simp at e; exact absurd e (hn a hal)
    · rw [List.getElem_append_right (by omega), List.getElem_append_left hbl] at e
      simp at e; exact absurd e.symm (hn b hbl)
    · omega
  · rw [hlen] at hi
    by_cases hil : i < es.length
    · obtain ⟨c1, c2, c3⟩ := hcells i hil
      rw [List.getElem_append_left hil]
      refine ⟨by rw [cN]; simp only [upd]; rw [ite_eq_right (by omega)]; exact c1,
        by rw [cT]; simp only [upd]; rw [ite_eq_right (by omega)]; exact c2,
        by rw [cP]; simp only [upd]; rw [ite_eq_right (by omega), c3]; congr 2
           first | exact lastBelow_congr i (fun j hj => inB_append_lt (by omega)) | exact lastBelow_congr i (fun j hj => (inB_append_lt (by omega)).symm)⟩
    · have hi' : i = es.length := by omega
      subst hi'
      rw [List.getElem_append_right (by omega)]
      simp only [Nat.sub_self, List.getElem_cons_zero]
      refine ⟨by rw [cN]; simp only [upd]; rw [ite_eq_left (by omega)],
        by rw [cT]; simp only [upd]; rw [ite_eq_left (by omega)], ?_⟩
      rw [cP]; simp only [upd]; rw [ite_eq_left (by omega), hbh, ← hcv]
      congr 2
      first | exact lastBelow_congr _ (fun j hj => inB_append_lt hj) | exact lastBelow_congr _ (fun j hj => (inB_append_lt hj).symm)
  · rw [cB, hlen]; simp only [lastBelow, upd]
    rw [inB_append_len, hbh]
    by_cases hb' : b = bh
    · subst hb'; rw [ite_eq_left rfl]; simp [hcnt]
    · rw [ite_eq_right hb', hbk b hb]
      have : (bh == b) = false := by simp [Ne.symm hb']
      rw [this]; simp only [Bool.false_eq_true, ↓reduceIte]
      congr 2
      first | exact lastBelow_congr _ (fun j hj => inB_append_lt hj) | exact lastBelow_congr _ (fun j hj => (inB_append_lt hj).symm)


omit [DecidableEq K] in
/-- `__sym_grow` on a full table: arrays of twice the entries at three
    fresh blocks, each entry's cells copied over once, the old arrays
    freed; the header and the buckets stay. -/
theorem grow_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hw : h.WF)
    (hr : SymRep hash h t es) :
    ∃ h' t', grow h t = some (h', t') ∧ SymRep hash h' t' es ∧ h'.WF ∧ t'.count < t'.cap ∧ t'.hd = t.hd ∧
      t'.bkts = t.bkts ∧ t'.nb = t.nb ∧ t'.count = t.count ∧ h.nid ≤ h'.nid ∧
      (∀ b, b < h.nid → b ∉ [t.names, t.types, t.prev] → h'.live b = h.live b ∧ h'.cell b = h.cell b) ∧
      h.nid ≤ t'.names ∧ h.nid ≤ t'.types ∧ h.nid ≤ t'.prev := by
  have hne := rep_ne hr
  obtain ⟨huniq, hcnt, hle, hnb, hcap, hnd, hlh, hsh, hln, hsn, hlt, hst, hlp, hsp, hlb, hsb, hcells, hbk⟩ := hr
  have bh := live_lt hw hlh; have bn := live_lt hw hln; have bt := live_lt hw hlt
  have bp := live_lt hw hlp; have bb := live_lt hw hlb
  generalize hnc : t.cap * 2 = nc
  -- the three fresh blocks
  let H1 := (h.alloc nc).1
  let H2 := (H1.alloc nc).1
  let H3 := (H2.alloc nc).1
  have hH3 : ∀ b, H3.live b = (if b = h.nid ∨ b = h.nid + 1 ∨ b = h.nid + 2 then true else h.live b) ∧
      H3.size b = (if b = h.nid ∨ b = h.nid + 1 ∨ b = h.nid + 2 then nc else h.size b) ∧
      H3.cell b = (if b = h.nid ∨ b = h.nid + 1 ∨ b = h.nid + 2 then (fun _ => none) else h.cell b) := by
    intro b
    simp only [H3, H2, H1, alloc_live, alloc_size, alloc_cell, alloc_nid]
    by_cases e0 : b = h.nid <;> by_cases e1 : b = h.nid + 1 <;> by_cases e2 : b = h.nid + 2 <;>
      simp [e0, e1, e2] <;> omega
  have hH3n : H3.nid = h.nid + 3 := rfl
  have old : ∀ b, b < h.nid → H3.live b = h.live b ∧ H3.size b = h.size b ∧ H3.cell b = h.cell b := by
    intro b hb; obtain ⟨a1, a2, a3⟩ := hH3 b
    rw [ite_eq_right (by omega)] at a1 a2 a3; exact ⟨a1, a2, a3⟩
  have new : ∀ b, b = h.nid ∨ b = h.nid + 1 ∨ b = h.nid + 2 → H3.live b = true ∧ H3.size b = nc ∧
      H3.cell b = fun _ => none := by
    intro b hb; obtain ⟨a1, a2, a3⟩ := hH3 b
    rw [ite_eq_left hb] at a1 a2 a3; exact ⟨a1, a2, a3⟩
  have srcN : ∀ s, s < h.nid → h.live s = true → t.count ≤ h.size s →
      (∀ i, i < t.count → (h.cell s i).isSome) → H3.live s = true ∧ t.count ≤ H3.size s ∧
        ∀ i, i < t.count → (H3.cell s i).isSome := by
    intro s hs hl hz hc
    obtain ⟨a1, a2, a3⟩ := old s hs
    exact ⟨by rw [a1]; exact hl, by rw [a2]; exact hz, fun i hi => by rw [a3]; exact hc i hi⟩
  obtain ⟨sN1, sN2, sN3⟩ := srcN t.names bn hln (by omega) (fun i hi => by rw [(hcells i (by omega)).1]; rfl)
  obtain ⟨g1, ec1, gl1, gs1, gn1, go1, gc1⟩ := copyN_ok (show t.names ≠ h.nid by omega) t.count H3 sN1
    (new _ (Or.inl rfl)).1 sN2 (by rw [(new _ (Or.inl rfl)).2.1]; omega) sN3
  obtain ⟨sT1, sT2, sT3⟩ := srcN t.types bt hlt (by omega) (fun i hi => by rw [(hcells i (by omega)).2.1]; rfl)
  obtain ⟨g2, ec2, gl2, gs2, gn2, go2, gc2⟩ := copyN_ok (show t.types ≠ h.nid + 1 by omega) t.count g1
    (by rw [gl1]; exact sT1) (by rw [gl1]; exact (new _ (Or.inr (Or.inl rfl))).1) (by rw [gs1]; exact sT2)
    (by rw [gs1, (new _ (Or.inr (Or.inl rfl))).2.1]; omega)
    (fun i hi => by rw [go1 _ (by omega)]; exact sT3 i hi)
  obtain ⟨sP1, sP2, sP3⟩ := srcN t.prev bp hlp (by omega) (fun i hi => by rw [(hcells i (by omega)).2.2]; rfl)
  obtain ⟨g3, ec3, gl3, gs3, gn3, go3, gc3⟩ := copyN_ok (show t.prev ≠ h.nid + 2 by omega) t.count g2
    (by rw [gl2, gl1]; exact sP1) (by rw [gl2, gl1]; exact (new _ (Or.inr (Or.inr rfl))).1) (by rw [gs2, gs1]; exact sP2)
    (by rw [gs2, gs1, (new _ (Or.inr (Or.inr rfl))).2.1]; omega)
    (fun i hi => by rw [go2 _ (by omega), go1 _ (by omega)]; exact sP3 i hi)
  have l3 : g3.live = H3.live := by rw [gl3, gl2, gl1]
  have f1 := free_eq (h := g3) (b := t.names) (by rw [l3]; exact sN1)
  have f2 := free_eq (h := { g3 with live := upd g3.live t.names false }) (b := t.types)
    (by show upd g3.live t.names false t.types = true; simp only [upd, ite_eq_right (Ne.symm hne.2.2.2.2.1)]
        rw [l3]; exact sT1)
  have f3 := free_eq (h := { g3 with live := upd (upd g3.live t.names false) t.types false }) (b := t.prev)
    (by show upd (upd g3.live t.names false) t.types false t.prev = true
        simp only [upd, ite_eq_right (Ne.symm hne.2.2.2.2.2.2.2.1), ite_eq_right (Ne.symm hne.2.2.2.2.2.1)]
        rw [l3]; exact sP1)
  let F : Heap (SC K V) := { g3 with live := upd (upd (upd g3.live t.names false) t.types false) t.prev false }
  have FL : ∀ b, F.live b = if b = t.names ∨ b = t.types ∨ b = t.prev then false else H3.live b := by
    intro b; show upd (upd (upd g3.live t.names false) t.types false) t.prev false b = _
    simp only [upd, l3]
    by_cases e0 : b = t.names <;> by_cases e1 : b = t.types <;> by_cases e2 : b = t.prev <;> simp [e0, e1, e2]
  have FS : F.size = H3.size := by show g3.size = H3.size; rw [gs3, gs2, gs1]
  have FC : ∀ b, F.cell b = if b = h.nid then (fun i => if i < t.count then h.cell t.names i else none)
      else if b = h.nid + 1 then (fun i => if i < t.count then h.cell t.types i else none)
      else if b = h.nid + 2 then (fun i => if i < t.count then h.cell t.prev i else none)
      else H3.cell b := by
    intro b
    show g3.cell b = _
    by_cases e0 : b = h.nid
    · subst e0
      rw [ite_eq_left rfl, go3 _ (by omega), go2 _ (by omega)]; funext i
      rw [gc1 i, (new _ (Or.inl rfl)).2.2, (old _ bn).2.2]
    · by_cases e1 : b = h.nid + 1
      · subst e1
        rw [ite_eq_right e0, ite_eq_left rfl, go3 _ (by omega)]; funext i
        rw [gc2 i, go1 _ (by omega), go1 _ (by omega), (new _ (Or.inr (Or.inl rfl))).2.2, (old _ bt).2.2]
      · by_cases e2 : b = h.nid + 2
        · subst e2
          rw [ite_eq_right e0, ite_eq_right e1, ite_eq_left rfl]; funext i
          rw [gc3 i, go2 _ (by omega), go1 _ (by omega), go2 _ (by omega), go1 _ (by omega),
            (new _ (Or.inr (Or.inr rfl))).2.2, (old _ bp).2.2]
        · rw [ite_eq_right e0, ite_eq_right e1, ite_eq_right e2, go3 _ e2, go2 _ e1, go1 _ e0]
  have FN : F.nid = h.nid + 3 := by show g3.nid = _; rw [gn3, gn2, gn1]; exact hH3n
  refine ⟨F, { t with names := h.nid, types := h.nid + 1, prev := h.nid + 2, cap := nc }, ?_,
    ⟨huniq, hcnt, by show t.count ≤ nc; omega, hnb, by show 0 < nc; omega, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_,
      ?_, ?_, fun i hi => ?_, fun b hb => ?_⟩, ?_, by show t.count < nc; omega, rfl, rfl, rfl, rfl,
      by rw [FN]; omega, fun b hb hnot => ?_, show h.nid ≤ h.nid by omega, show h.nid ≤ h.nid + 1 by omega,
      show h.nid ≤ h.nid + 2 by omega⟩
  · simp only [grow, hnc, alloc_id, alloc_nid]
    show (match copyN H3 t.names h.nid t.count with | none => none | some h1 => _) = _
    rw [ec1]; simp only []; rw [ec2]; simp only []; rw [ec3]; simp only []
    rw [f1]; simp only []; rw [f2]; simp only []; rw [f3]; rfl
  · show [t.hd, h.nid, h.nid + 1, h.nid + 2, t.bkts].Nodup
    have := hne.2.2.2.1
    simp only [List.nodup_cons, List.mem_cons, List.not_mem_nil, or_false, not_or, List.nodup_nil]
    refine ⟨⟨?_, ?_, ?_, ?_⟩, ⟨?_, ?_, ?_⟩, ⟨?_, ?_⟩, ?_, by simp⟩ <;> omega
  · show F.live t.hd = true; rw [FL, ite_eq_right (by omega), (old _ bh).1]; exact hlh
  · show F.size t.hd = 9; rw [FS, (old _ bh).2.1]; exact hsh
  · show F.live h.nid = true; rw [FL, ite_eq_right (by omega)]; exact (new _ (Or.inl rfl)).1
  · show F.size h.nid = nc; rw [FS]; exact (new _ (Or.inl rfl)).2.1
  · show F.live (h.nid + 1) = true; rw [FL, ite_eq_right (by omega)]; exact (new _ (Or.inr (Or.inl rfl))).1
  · show F.size (h.nid + 1) = nc; rw [FS]; exact (new _ (Or.inr (Or.inl rfl))).2.1
  · show F.live (h.nid + 2) = true; rw [FL, ite_eq_right (by omega)]; exact (new _ (Or.inr (Or.inr rfl))).1
  · show F.size (h.nid + 2) = nc; rw [FS]; exact (new _ (Or.inr (Or.inr rfl))).2.1
  · show F.live t.bkts = true; rw [FL, ite_eq_right (by omega), (old _ bb).1]; exact hlb
  · show F.size t.bkts = t.nb; rw [FS, (old _ bb).2.1]; exact hsb
  · obtain ⟨c1, c2, c3⟩ := hcells i hi
    refine ⟨?_, ?_, ?_⟩
    · show F.cell h.nid i = _; rw [FC, ite_eq_left rfl, ite_eq_left (by omega), c1]
    · show F.cell (h.nid + 1) i = _; rw [FC, ite_eq_right (by omega), ite_eq_left rfl, ite_eq_left (by omega), c2]
    · show F.cell (h.nid + 2) i = _
      rw [FC, ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_left rfl, ite_eq_left (by omega), c3]
  · show F.cell t.bkts b = _
    rw [FC, ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), (old _ bb).2.2]; exact hbk b hb
  · intro b hb
    rw [FL]; split
    · rfl
    · exact (hH3 b).1 ▸ (by rw [ite_eq_right (by omega)]; exact hw b (by rw [FN] at hb; omega))
  · simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hnot
    refine ⟨?_, ?_⟩
    · rw [FL, ite_eq_right (by omega), (old _ hb).1]
    · rw [FC, ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), (old _ hb).2.2]


omit [DecidableEq K] in
/-- `__sym_rehash`'s loop after `k` entries: each of them linked at the
    head of its bucket of `nb`, its `prev` the bucket's earlier head. -/
theorem relink_ok {hash : K → Nat} {es : List (K × V)} {N P B nb : Nat} (hNP : N ≠ P) (hNB : N ≠ B) (hPB : P ≠ B)
    (hnb : 0 < nb) (g : Heap (SC K V)) (hlN : g.live N = true) (hlP : g.live P = true) (hlB : g.live B = true)
    (hsN : es.length ≤ g.size N) (hsP : es.length ≤ g.size P) (hsB : g.size B = nb)
    (hcN : ∀ i (hi : i < es.length), g.cell N i = some (.key es[i].1))
    (hcB : ∀ b, b < nb → g.cell B b = some (.num 0)) :
    ∀ k, k ≤ es.length →
    ∃ g', relink hash g N P B nb k = some g' ∧ g'.live = g.live ∧ g'.size = g.size ∧ g'.nid = g.nid ∧
      (∀ b, b ≠ P → b ≠ B → g'.cell b = g.cell b) ∧
      (∀ i (hi : i < es.length), i < k →
        g'.cell P i = some (.num (lastBelow (inB hash nb es (hash es[i].1 % nb)) i))) ∧
      (∀ i, k ≤ i → g'.cell P i = g.cell P i) ∧
      ∀ b, b < nb → g'.cell B b = some (.num (lastBelow (inB hash nb es b) k)) := by
  intro k
  induction k with
  | zero =>
    intro _
    exact ⟨g, rfl, rfl, rfl, rfl, fun _ _ _ => rfl, fun i _ h0 => absurd h0 (by omega), fun _ _ => rfl,
      fun b hb => by rw [hcB b hb]; rfl⟩
  | succ k ih =>
    intro hk
    have hkl : k < es.length := by omega
    obtain ⟨g1, e1, gl, gs, gn, go, gp, gq, gb⟩ := ih (by omega)
    generalize hbh : hash es[k].1 % nb = bh
    have hbhlt : bh < nb := by rw [← hbh]; exact Nat.mod_lt _ hnb
    have hkey : ldKey g1 N k = some es[k].1 := by
      simp only [ldKey, Heap.load, gl, gs, hlN, true_and]; rw [ite_eq_left (by omega), go N hNP hNB, hcN k hkl]
    have hnum : ldNum g1 B bh = some (lastBelow (inB hash nb es bh) k) := by
      simp only [ldNum, Heap.load, gl, gs, hlB, true_and]; rw [ite_eq_left (by omega), gb bh hbhlt]
    have s1 := store_eq (h := g1) (d := P) (i := k) (x := SC.num (lastBelow (inB hash nb es bh) k))
      (by rw [gl]; exact hlP) (by rw [gs]; omega)
    have s2 := store_eq (h := setC g1 P k (SC.num (lastBelow (inB hash nb es bh) k))) (d := B) (i := bh)
      (x := SC.num (k + 1)) (by show g1.live B = true; rw [gl]; exact hlB) (by show g1.size B > bh; rw [gs]; omega)
    have hin : inB hash nb es bh k = true := by rw [inB_eq hkl]; simp [hbh]
    refine ⟨setC (setC g1 P k (SC.num (lastBelow (inB hash nb es bh) k))) B bh (SC.num (k + 1)), ?_, gl, gs, gn,
      fun b hbP hbB => ?_, fun i hi hik => ?_, fun i hik => ?_, fun b hb => ?_⟩
    · simp only [relink, e1, hkey, hbh, hnum, s1]; exact s2
    · rw [setC_other _ _ _ _ hbB, setC_other _ _ _ _ hbP]; exact go b hbP hbB
    · rw [setC_other _ _ _ _ hPB, setC_cell]
      by_cases hik' : i = k
      · subst hik'; rw [ite_eq_left ⟨rfl, rfl⟩, hbh]
      · rw [ite_eq_right (fun e => hik' e.2)]; exact gp i hi (by omega)
    · rw [setC_other _ _ _ _ hPB, setC_cell, ite_eq_right (fun e => by omega)]; exact gq i (by omega)
    · rw [setC_cell, setC_other _ _ _ _ (Ne.symm hPB)]
      simp only [lastBelow]
      by_cases hbb : b = bh
      · subst hbb; rw [ite_eq_left (by simp), hin]; rfl
      · have hout : inB hash nb es b k = false := by rw [inB_eq hkl]; simp [hbh, Ne.symm hbb]
        rw [ite_eq_right (by simpa using hbb), hout]; exact gb b hb

omit [DecidableEq K] in
/-- `__sym_rehash`: the buckets at a fresh block of four times as many,
    every entry relinked; the entries' cells and the other arrays stay. -/
theorem rehash_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hw : h.WF)
    (hr : SymRep hash h t es) :
    ∃ h' t', rehash hash h t = some (h', t') ∧ SymRep hash h' t' es ∧ h'.WF ∧ t'.hd = t.hd ∧
      t'.count = t.count ∧ t'.cap = t.cap ∧ h.nid ≤ h'.nid ∧
      ∀ b, b < h.nid → b ∉ [t.prev, t.bkts] → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  have hne := rep_ne hr
  obtain ⟨huniq, hcnt, hle, hnb, hcap, hnd, hlh, hsh, hln, hsn, hlt, hst, hlp, hsp, hlb, hsb, hcells, hbk⟩ := hr
  have bh := live_lt hw hlh; have bn := live_lt hw hln; have bt := live_lt hw hlt
  have bp := live_lt hw hlp; have bb := live_lt hw hlb
  have f1 := free_eq (h := h) hlb
  let H1 : Heap (SC K V) := { h with live := upd h.live t.bkts false }
  let Z := zalloc H1 (t.nb * 4)
  have zid : Z.2 = h.nid := rfl
  have zL : ∀ b, Z.1.live b = if b = h.nid then true else if b = t.bkts then false else h.live b := by
    intro b; show upd (upd h.live t.bkts false) h.nid true b = _
    simp only [upd]
  have zS : ∀ b, Z.1.size b = if b = h.nid then t.nb * 4 else h.size b := by
    intro b; show upd h.size h.nid (t.nb * 4) b = _; simp only [upd]
  have zC : ∀ b, Z.1.cell b = if b = h.nid then (fun i => if i < t.nb * 4 then some (.num 0) else none)
      else h.cell b := by
    intro b; show upd h.cell h.nid _ b = _; simp only [upd]
  have zN : Z.1.nid = h.nid + 1 := rfl
  have hnb4 : 0 < t.nb * 4 := by omega
  obtain ⟨g, eg, gl, gs, gn, go, gp, -, gb⟩ := relink_ok (hash := hash) (es := es) (N := t.names) (P := t.prev)
    (B := h.nid) (nb := t.nb * 4) hne.2.2.2.2.2.1 (by omega) (by omega) hnb4 Z.1
    (by rw [zL, ite_eq_right (by omega), ite_eq_right hne.2.2.2.2.2.2.1]; exact hln)
    (by rw [zL, ite_eq_right (by omega), ite_eq_right hne.2.2.2.2.2.2.2.2.2]; exact hlp)
    (by rw [zL, ite_eq_left rfl])
    (by rw [zS, ite_eq_right (by omega)]; omega) (by rw [zS, ite_eq_right (by omega)]; omega)
    (by rw [zS, ite_eq_left rfl])
    (fun i hi => by rw [zC, ite_eq_right (by omega)]; exact (hcells i hi).1)
    (fun b hb => by rw [zC, ite_eq_left rfl]; simp [hb])
    es.length (Nat.le_refl _)
  refine ⟨g, { t with bkts := h.nid, nb := t.nb * 4 }, ?_, ⟨huniq, hcnt, hle, hnb4, hcap, ?_, ?_, ?_, ?_, ?_, ?_, ?_,
    ?_, ?_, ?_, ?_, fun i hi => ?_, fun b hb => ?_⟩, ?_, rfl, rfl, rfl, by rw [gn, zN]; omega, fun b hb hnot => ?_⟩
  · simp only [rehash, f1]; show Option.map _ (relink hash Z.1 t.names t.prev Z.2 (t.nb * 4) t.count) = _
    rw [zid, hcnt, eg]; rfl
  · show [t.hd, t.names, t.types, t.prev, h.nid].Nodup
    have := hne
    simp only [List.nodup_cons, List.mem_cons, List.not_mem_nil, or_false, not_or, List.nodup_nil]
    refine ⟨⟨?_, ?_, ?_, ?_⟩, ⟨?_, ?_, ?_⟩, ⟨?_, ?_⟩, ?_, by simp⟩ <;> omega
  · show g.live t.hd = true; rw [gl, zL, ite_eq_right (by omega), ite_eq_right hne.2.2.2.1]; exact hlh
  · show g.size t.hd = 9; rw [gs, zS, ite_eq_right (by omega)]; exact hsh
  · show g.live t.names = true; rw [gl, zL, ite_eq_right (by omega), ite_eq_right hne.2.2.2.2.2.2.1]; exact hln
  · show g.size t.names = t.cap; rw [gs, zS, ite_eq_right (by omega)]; exact hsn
  · show g.live t.types = true; rw [gl, zL, ite_eq_right (by omega), ite_eq_right hne.2.2.2.2.2.2.2.2.1]; exact hlt
  · show g.size t.types = t.cap; rw [gs, zS, ite_eq_right (by omega)]; exact hst
  · show g.live t.prev = true; rw [gl, zL, ite_eq_right (by omega), ite_eq_right hne.2.2.2.2.2.2.2.2.2]; exact hlp
  · show g.size t.prev = t.cap; rw [gs, zS, ite_eq_right (by omega)]; exact hsp
  · show g.live h.nid = true; rw [gl, zL, ite_eq_left rfl]
  · show g.size h.nid = t.nb * 4; rw [gs, zS, ite_eq_left rfl]
  · obtain ⟨c1, c2, -⟩ := hcells i hi
    refine ⟨?_, ?_, gp i hi (by omega)⟩
    · show g.cell t.names i = _; rw [go _ hne.2.2.2.2.2.1 (by omega), zC, ite_eq_right (by omega)]; exact c1
    · show g.cell t.types i = _
      rw [go _ hne.2.2.2.2.2.2.2.1 (by omega), zC, ite_eq_right (by omega)]; exact c2
  · exact gb b hb
  · intro b hb; rw [gl, zL]; rw [gn, zN] at hb
    rw [ite_eq_right (by omega)]; split
    · rfl
    · exact hw b (by omega)
  · simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hnot
    refine ⟨by rw [gl, zL, ite_eq_right (by omega), ite_eq_right hnot.2], ?_⟩
    rw [go _ hnot.1 (by omega), zC, ite_eq_right (by omega)]


/-- `nurl_sym_def` of a new key: the entry appended, through a growth when
    the arrays are full and a rehash when the buckets are outnumbered. No
    block outside the table's own changes. -/
theorem def_insert {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hw : h.WF)
    (hr : SymRep hash h t es) (name : K) (hn : ∀ j (hj : j < es.length), es[j].1 ≠ name) (v : V) :
    ∃ h' t', symDef hash h t name v = some (h', t', none) ∧ SymRep hash h' t' (es ++ [(name, v)]) ∧ h'.WF ∧
      t'.hd = t.hd ∧ h.nid ≤ h'.nid ∧
      ∀ b, b < h.nid → b ∉ [t.names, t.types, t.prev, t.bkts] → h'.live b = h.live b ∧ h'.cell b = h.cell b := by
  have hf := find_absent hr name hn
  obtain ⟨h1, t1, eg, hr1, hw1, hroom, hhd1, hnid1, hfr1, hnot1⟩ :
      ∃ h1 t1, (if t.cap ≤ t.count then grow h t else some (h, t)) = some (h1, t1) ∧ SymRep hash h1 t1 es ∧
        h1.WF ∧ t1.count < t1.cap ∧ t1.hd = t.hd ∧ h.nid ≤ h1.nid ∧
        (∀ b, b < h.nid → b ∉ [t.names, t.types, t.prev, t.bkts] → h1.live b = h.live b ∧ h1.cell b = h.cell b) ∧
        (∀ b, b < h.nid → b ∉ [t.names, t.types, t.prev, t.bkts] → b ∉ [t1.names, t1.types, t1.prev, t1.bkts]) := by
    by_cases hfull : t.cap ≤ t.count
    · obtain ⟨h1, t1, e, r1, w1, room, a1, a2, -, -, a5, fr, g1, g2, g3⟩ := grow_ok hw hr
      refine ⟨h1, t1, by rw [ite_eq_left hfull]; exact e, r1, w1, room, a1, a5,
        fun b hb hnot => fr b hb (by simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hnot ⊢; omega),
        fun b hb hnot => ?_⟩
      simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hnot ⊢
      rw [a2]; omega
    · exact ⟨h, t, by rw [ite_eq_right hfull], hr, hw, by have := hr.2.2.1; omega, rfl, Nat.le_refl _,
        fun _ _ _ => ⟨rfl, rfl⟩, fun _ _ h => h⟩
  obtain ⟨c, h2, h3, h4, h5, ec, e2, e3, e4, e5, hr5, l5, -, n5, o5⟩ := push_ok hr1 hroom name hn v
  have hw5 : h5.WF := fun b hb => by rw [l5]; exact hw1 b (by rw [← n5]; exact hb)
  have hsd : symDef hash h t name v = if 2 * t1.nb < t1.count + 1 then
      (rehash hash h5 { t1 with count := t1.count + 1 }).map (fun r => (r.1, r.2, none))
      else some (h5, { t1 with count := t1.count + 1 }, none) := by
    simp only [symDef, hf, show ¬(0 : Int) ≤ -1 by omega, ↓reduceIte, eg, ec, e2, e3, e4, e5]
  have fr5 : ∀ b, b < h.nid → b ∉ [t.names, t.types, t.prev, t.bkts] → h5.live b = h.live b ∧ h5.cell b = h.cell b :=
    fun b hb hnot => ⟨by rw [l5]; exact (hfr1 b hb hnot).1, by rw [o5 b (hnot1 b hb hnot)]; exact (hfr1 b hb hnot).2⟩
  by_cases hre : 2 * t1.nb < t1.count + 1
  · obtain ⟨h6, t6, e6, hr6, hw6, hd6, -, -, n6, fr6⟩ := rehash_ok hw5 hr5
    refine ⟨h6, t6, by rw [hsd, ite_eq_left hre, e6]; rfl, hr6, hw6, hd6.trans hhd1, by omega,
      fun b hb hnot => ?_⟩
    have h1' := hnot1 b hb hnot
    simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at h1'
    obtain ⟨a1, a2⟩ := fr6 b (by omega) (by
      show b ∉ [t1.prev, t1.bkts]
      simp only [List.mem_cons, List.not_mem_nil, or_false, not_or]; exact ⟨h1'.2.2.1, h1'.2.2.2⟩)
    exact ⟨a1.trans (fr5 b hb hnot).1, a2.trans (fr5 b hb hnot).2⟩
  · exact ⟨h5, { t1 with count := t1.count + 1 }, by rw [hsd, ite_eq_right hre], hr5, hw5, hhd1, by omega, fr5⟩

omit [DecidableEq K] in
/-- `nurl_sym_free`'s loop hands out the first `k` entries, in order. -/
theorem collect_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es) :
    ∀ k, k ≤ es.length → collect h t k = some (es.take k)
  | 0, _ => by simp [collect]
  | k + 1, hk => by
    have hkl : k < es.length := by omega
    have ih := collect_ok hr k (by omega)
    obtain ⟨_, hcnt, hle, _, _, _, _, _, hln, hsn, hlt, hst, _, _, _, _, hcells, _⟩ := hr
    have k1 : ldKey h t.names k = some es[k].1 := by
      simp only [ldKey, Heap.load, hln, true_and]; rw [ite_eq_left (by omega), (hcells k hkl).1]
    have k2 : ldVal h t.types k = some es[k].2 := by
      simp only [ldVal, Heap.load, hlt, true_and]; rw [ite_eq_left (by omega), (hcells k hkl).2.1]
    simp only [collect, ih, k1, k2, List.take_add_one, List.getElem?_eq_getElem hkl, Option.toList_some]

omit [DecidableEq K] in
/-- `nurl_sym_free` hands out every entry once, in order, and frees the
    three arrays, the buckets and the header, each once. No cell changes
    and no other block's liveness. -/
theorem free_ok {hash : K → Nat} {h : Heap (SC K V)} {t : Tab} {es : List (K × V)} (hr : SymRep hash h t es) :
    ∃ h', symFree h t = some (h', es) ∧ (∀ b, b ∈ [t.hd, t.names, t.types, t.prev, t.bkts] → h'.live b = false) ∧
      (∀ b, b ∉ [t.hd, t.names, t.types, t.prev, t.bkts] → h'.live b = h.live b) ∧ h'.cell = h.cell ∧
      h'.nid = h.nid := by
  have hne := rep_ne hr
  have hc := collect_ok hr es.length (Nat.le_refl _)
  rw [List.take_length, ← hr.2.1] at hc
  obtain ⟨_, _, _, _, _, _, hlh, _, hln, _, hlt, _, hlp, _, hlb, _, _, _⟩ := hr
  let L1 := upd h.live t.names false
  let L2 := upd L1 t.types false
  let L3 := upd L2 t.prev false
  let L4 := upd L3 t.bkts false
  let L5 := upd L4 t.hd false
  have f1 : h.free t.names = some { h with live := L1 } := free_eq hln
  have f2 : ({ h with live := L1 } : Heap (SC K V)).free t.types = some { h with live := L2 } :=
    free_eq (by show upd h.live t.names false t.types = true; simp only [upd]; rw [ite_eq_right (by omega)]; exact hlt)
  have f3 : ({ h with live := L2 } : Heap (SC K V)).free t.prev = some { h with live := L3 } :=
    free_eq (by show L2 t.prev = true; simp only [L2, L1, upd]; rw [ite_eq_right (by omega), ite_eq_right (by omega)]; exact hlp)
  have f4 : ({ h with live := L3 } : Heap (SC K V)).free t.bkts = some { h with live := L4 } :=
    free_eq (by show L3 t.bkts = true; simp only [L3, L2, L1, upd]
                rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega)]; exact hlb)
  have f5 : ({ h with live := L4 } : Heap (SC K V)).free t.hd = some { h with live := L5 } :=
    free_eq (by show L4 t.hd = true; simp only [L4, L3, L2, L1, upd]
                rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega),
                  ite_eq_right (by omega)]; exact hlh)
  have hL5 : ∀ b, L5 b = if b ∈ [t.hd, t.names, t.types, t.prev, t.bkts] then false else h.live b := by
    intro b; simp only [L5, L4, L3, L2, L1, upd, List.mem_cons, List.not_mem_nil, or_false]
    by_cases e0 : b = t.hd <;> by_cases e1 : b = t.names <;> by_cases e2 : b = t.types <;>
      by_cases e3 : b = t.prev <;> by_cases e4 : b = t.bkts <;> simp [e0, e1, e2, e3, e4]
  refine ⟨{ h with live := L5 }, ?_, fun b hb => ?_, fun b hb => ?_, rfl, rfl⟩
  · simp only [symFree, hc, f1, f2, f3, f4, f5, Option.map_some]
  · show L5 b = false; rw [hL5, ite_eq_left hb]
  · show L5 b = h.live b; rw [hL5, ite_eq_right hb]

omit [DecidableEq K] in
/-- `nurl_sym_new` makes an empty table: five fresh blocks, the buckets
    zeroed. -/
theorem new_ok (hash : K → Nat) {h : Heap (SC K V)} (hw : h.WF) :
    SymRep hash (symNew (V := V) h).1 (symNew h).2 [] ∧ (symNew (V := V) h).1.WF := by
  have eT : (symNew (V := V) h).2 = ⟨h.nid, h.nid + 1, h.nid + 2, h.nid + 3, h.nid + 4, 0, 64, 4096⟩ := rfl
  rw [eT]
  refine ⟨⟨fun i _ hi => absurd hi (by simp), rfl, Nat.zero_le _, show 0 < 4096 by omega, show 0 < 64 by omega,
    ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, fun i hi => absurd hi (by simp), fun b hb => ?_⟩, fun b hb => ?_⟩
  · show [h.nid, h.nid + 1, h.nid + 2, h.nid + 3, h.nid + 4].Nodup
    simp only [List.nodup_cons, List.mem_cons, List.not_mem_nil, or_false, not_or, List.nodup_nil]
    refine ⟨⟨?_, ?_, ?_, ?_⟩, ⟨?_, ?_, ?_⟩, ⟨?_, ?_⟩, ?_, by simp⟩ <;> omega
  any_goals (simp +arith [symNew, zalloc, Heap.alloc, upd]; done)
  · have hb' : b < 4096 := hb
    simp +arith [symNew, zalloc, Heap.alloc, upd]
    exact ⟨by omega, rfl⟩
  · simp only [symNew, zalloc, Heap.alloc, upd] at hb ⊢
    rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega),
      ite_eq_right (by omega)]
    exact hw b (by omega)

end ST

end B
