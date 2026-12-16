module

public import B.StrRt

@[expose] public section

/-!
# The runtime's printers and number texts (AGORA-1169)

`stdlib/runtime_core.c`'s calls that write a text or a number out, or that
turn a number into text:
- `nurl_print`, `nurl_println`, `nurl_eprint`, `nurl_eprintln`: the text's
  bytes up to its NUL (`strlen`, then one write of them; the `ln` ones a
  newline after them), into the output capture buffer or the stream. Neither
  is a block of the program's heap.
- `nurl_print_int`, `nurl_println_int`, `nurl_eprint_int`,
  `nurl_eprintln_int`: the number's decimal text (`nurl__int_digits`, into a
  buffer on the C stack), written the same way. They read nothing of the
  heap.
- `nurl_str_int`: the number's decimal text in a fresh block of its length
  plus one, the NUL last (`nurl_alloc`, then the digits written backwards).

The models:
- `textOutM`: the bytes a text printer writes. `strlen` (`strlenM`), then
  that many cells read (`readN`), each inside the block.
- `decText`: the decimal text of a number, a `-` first for a negative one,
  the bytes of `'0'`…`'9'`.
- `intStrM`: `nurl_str_int`. A fresh block of `(decText z).length + 1`
  cells, the text's bytes and the NUL stored into it (`putAll`).

What each answers (`textOutM_ok`, `intStrM_ok`): for a text in a live block
(`TextAt`) the printers write exactly its bytes; `nurl_str_int` allocates
one block holding the number's text and its NUL, and nothing else changes
but that block's coming to life.

(`nurl_str_to_int` is `B/StrToInt.lean`'s: NURL code since AGORA-1170, no
longer libc's `atoll`.)
-/

namespace B

/-! ### Decimal text -/

/-- The decimal digits of `n`, most significant first, as the bytes of
    `'0'`…`'9'` (48…57). -/
def decDigits (n : Nat) : List Nat :=
  if n < 10 then [48 + n] else decDigits (n / 10) ++ [48 + n % 10]
termination_by n
decreasing_by omega

theorem decDigits_ge (n : Nat) : ∀ x ∈ decDigits n, 48 ≤ x := by
  intro x hx
  rw [decDigits] at hx
  by_cases h : n < 10
  · rw [ite_eq_left h] at hx; simp at hx; omega
  · rw [ite_eq_right h] at hx
    rcases List.mem_append.mp hx with hx | hx
    · exact decDigits_ge (n / 10) x hx
    · simp at hx; omega
termination_by n
decreasing_by omega

/-- A number's decimal text: `-` (45) first for a negative one. -/
def decText (z : Int) : List Nat :=
  if z < 0 then 45 :: decDigits z.natAbs else decDigits z.natAbs

/-- No byte of a number's text is 0: it is a text. -/
theorem decText_nz (z : Int) : ∀ x ∈ decText z, x ≠ 0 := by
  intro x hx
  unfold decText at hx
  split at hx
  · rcases List.mem_cons.mp hx with rfl | hx
    · decide
    · have := decDigits_ge _ x hx; omega
  · have := decDigits_ge _ x hx; omega

/-! ### Stores and reads of a run of cells -/

/-- The bytes `xs` stored into block `d` from cell `p`, one after the other. -/
def putAll (h : Heap Nat) (d : Nat) : Nat → List Nat → Option (Heap Nat)
  | _, [] => some h
  | p, x :: xs => (h.store d p x).bind fun h1 => putAll h1 d (p + 1) xs

theorem putAll_ok {d : Nat} : ∀ (xs : List Nat) (h : Heap Nat) (p : Nat), h.live d = true →
    p + xs.length ≤ h.size d →
    ∃ h', putAll h d p xs = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ c, c ≠ d → h'.cell c = h.cell c) ∧
      ∀ j, h'.cell d j = if p ≤ j ∧ j < p + xs.length then xs[j - p]? else h.cell d j
  | [], h, p, _, _ =>
    ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun j => by rw [ite_eq_right (by simp)]⟩
  | x :: xs, h, p, hl, hs => by
    have hin : h.live d = true ∧ p < h.size d := ⟨hl, by simp at hs; omega⟩
    let h1 : Heap Nat := { h with cell := A1.upd h.cell d (A1.upd (h.cell d) p (some x)) }
    have hst : h.store d p x = some h1 := by simp only [Heap.store, hin, and_self, ↓reduceIte]; rfl
    obtain ⟨h', he, hlv, hsz, hn, hoth, hcell⟩ :=
      putAll_ok xs h1 (p + 1) hl (by simp at hs ⊢; show p + 1 + xs.length ≤ h.size d; omega)
    refine ⟨h', by simp only [putAll, hst, Option.bind_some]; exact he, hlv, hsz, hn,
      fun c hc => by rw [hoth c hc]; show A1.upd h.cell d _ c = _; simp [A1.upd, hc], fun j => ?_⟩
    rw [hcell j]
    have h1d : h1.cell d j = if j = p then some x else h.cell d j := by
      show A1.upd h.cell d _ d j = _; simp [A1.upd]
    by_cases hjp : j = p
    · subst hjp
      rw [ite_eq_right (by omega), h1d, ite_eq_left rfl, ite_eq_left (by simp)]
      simp
    · rw [h1d, ite_eq_right hjp]
      by_cases hj : p + 1 ≤ j ∧ j < p + 1 + xs.length
      · rw [ite_eq_left hj, ite_eq_left (by simp; omega)]
        have : j - p = (j - (p + 1)) + 1 := by omega
        rw [this, List.getElem?_cons_succ]
      · rw [ite_eq_right hj, ite_eq_right (by simp; omega)]

/-- `n` cells of block `b` read from cell `o`, each inside the block. -/
def readN (h : Heap Nat) (b : Nat) : Nat → Nat → Option (List Nat)
  | _, 0 => some []
  | o, n + 1 => (h.load b o).bind fun x => (readN h b (o + 1) n).map (x :: ·)

/-- A text without its first byte is a text, one cell on. -/
theorem TextAt.tail {h : Heap Nat} {b o x : Nat} {xs : List Nat} (ht : TextAt h b o (x :: xs)) :
    TextAt h b (o + 1) xs := by
  obtain ⟨hl, hlt, hc, hnz, hn⟩ := ht
  refine ⟨hl, by simp at hlt; omega, fun i hi => ?_, fun y hy => hnz y (List.mem_cons_of_mem _ hy),
    by simp at hn; rw [show o + 1 + xs.length = o + (xs.length + 1) by omega]; exact hn⟩
  have := hc (i + 1) (by simp; omega)
  rw [show o + 1 + i = o + (i + 1) by omega]; simpa using this

theorem readN_ok {h : Heap Nat} {b : Nat} : ∀ (src : List Nat) (o : Nat), TextAt h b o src →
    readN h b o src.length = some src
  | [], _, _ => rfl
  | x :: xs, o, ht => by
    have hx : h.load b o = some x := by
      obtain ⟨hl, hlt, hc, _, _⟩ := ht
      have := hc 0 (by simp)
      simp only [Heap.load, hl, true_and]
      rw [ite_eq_left (by simp at hlt; omega)]; simpa using this
    simp only [List.length_cons, readN, hx, Option.bind_some, readN_ok xs (o + 1) ht.tail,
      Option.map_some]

/-! ### The models -/

/-- The bytes a text printer writes: `strlen`, then that many cells. -/
def textOutM (h : Heap Nat) (b o : Nat) : Option (List Nat) :=
  (strlenM h b o).bind fun n => readN h b o n

/-- A text printer writes exactly the text's bytes, every read inside its
    block. -/
theorem textOutM_ok {h : Heap Nat} {b o : Nat} {src : List Nat} (ht : TextAt h b o src) :
    textOutM h b o = some src := by
  simp only [textOutM, strlenM_ok ht, Option.bind_some, readN_ok src o ht]

/-- `nurl_str_int`: a fresh block of the text's length plus one, the text
    and its NUL stored into it. The block. -/
def intStrM (h : Heap Nat) (z : Int) : Option (Heap Nat × Nat) :=
  (putAll (h.alloc ((decText z).length + 1)).1 h.nid 0 (decText z ++ [0])).map fun h2 => (h2, h.nid)

/-- `nurl_str_int` does not go wrong. Its result is a fresh block (`h.nid`)
    of the text's length plus one cells that holds the number's decimal
    text, then the NUL; nothing else changes but that block's coming to
    life. -/
theorem intStrM_ok (h : Heap Nat) (z : Int) :
    ∃ r, intStrM h z = some r ∧ r.2 = h.nid ∧ r.1.live = A1.upd h.live h.nid true ∧
      r.1.nid = h.nid + 1 ∧ r.1.size h.nid = (decText z).length + 1 ∧
      (∀ c, c ≠ h.nid → r.1.cell c = h.cell c ∧ r.1.size c = h.size c) ∧
      TextAt r.1 h.nid 0 (decText z) := by
  let h1 := (h.alloc ((decText z).length + 1)).1
  obtain ⟨h2, he, hlv, hsz, hn2, hoth, hcell⟩ := putAll_ok (d := h.nid) (decText z ++ [0]) h1 0
    (by simp [h1, Heap.alloc, A1.upd]) (by simp [h1, Heap.alloc, A1.upd])
  have hc0 : ∀ i, i ≤ (decText z).length → h2.cell h.nid i = (decText z ++ [0])[i]? := fun i hi => by
    rw [hcell i, ite_eq_left (by simp; omega), Nat.sub_zero]
  refine ⟨(h2, h.nid), by simp only [intStrM]; rw [show (h.alloc _).1 = h1 from rfl, he]; rfl, rfl,
    by rw [hlv]; rfl, by rw [hn2]; rfl, by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun c hc => ⟨by rw [hoth c hc]; simp [h1, Heap.alloc, A1.upd, hc],
      by rw [hsz]; simp [h1, Heap.alloc, A1.upd, hc]⟩, ?_⟩
  refine ⟨by rw [hlv]; simp [h1, Heap.alloc, A1.upd], by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun i hi => ?_, decText_nz z, ?_⟩
  · rw [Nat.zero_add, hc0 i (by omega), List.getElem?_append_left hi, List.getElem?_eq_getElem hi]
  · rw [Nat.zero_add, hc0 _ (Nat.le_refl _), List.getElem?_append_right (Nat.le_refl _)]; simp

/-- (AGORA-1187) A text's fresh block (`nurl_str_float`'s, of the text its
    formatter makes of the double): `nurl_alloc` of the text's length plus
    one, the text and its NUL stored into it. The block. -/
def textStrM (h : Heap Nat) (t : List Nat) : Option (Heap Nat × Nat) :=
  (putAll (h.alloc (t.length + 1)).1 h.nid 0 (t ++ [0])).map fun h2 => (h2, h.nid)

/-- `textStrM` does not go wrong on a text with no NUL. Its result is a
    fresh block (`h.nid`) of the text's length plus one cells that holds the
    text, then the NUL; nothing else changes but that block's coming to
    life (`intStrM_ok`'s, of any such text). -/
theorem textStrM_ok (h : Heap Nat) (t : List Nat) (hnz : ∀ x ∈ t, x ≠ 0) :
    ∃ r, textStrM h t = some r ∧ r.2 = h.nid ∧ r.1.live = A1.upd h.live h.nid true ∧
      r.1.nid = h.nid + 1 ∧ r.1.size h.nid = t.length + 1 ∧
      (∀ c, c ≠ h.nid → r.1.cell c = h.cell c ∧ r.1.size c = h.size c) ∧
      TextAt r.1 h.nid 0 t := by
  let h1 := (h.alloc (t.length + 1)).1
  obtain ⟨h2, he, hlv, hsz, hn2, hoth, hcell⟩ := putAll_ok (d := h.nid) (t ++ [0]) h1 0
    (by simp [h1, Heap.alloc, A1.upd]) (by simp [h1, Heap.alloc, A1.upd])
  have hc0 : ∀ i, i ≤ t.length → h2.cell h.nid i = (t ++ [0])[i]? := fun i hi => by
    rw [hcell i, ite_eq_left (by simp; omega), Nat.sub_zero]
  refine ⟨(h2, h.nid), by simp only [textStrM]; rw [show (h.alloc _).1 = h1 from rfl, he]; rfl, rfl,
    by rw [hlv]; rfl, by rw [hn2]; rfl, by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun c hc => ⟨by rw [hoth c hc]; simp [h1, Heap.alloc, A1.upd, hc],
      by rw [hsz]; simp [h1, Heap.alloc, A1.upd, hc]⟩, ?_⟩
  refine ⟨by rw [hlv]; simp [h1, Heap.alloc, A1.upd], by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun i hi => ?_, hnz, ?_⟩
  · rw [Nat.zero_add, hc0 i (by omega), List.getElem?_append_left hi, List.getElem?_eq_getElem hi]
  · rw [Nat.zero_add, hc0 _ (Nat.le_refl _), List.getElem?_append_right (Nat.le_refl _)]; simp

/-- (AGORA-1187) A text's fresh block with more after its NUL
    (`nurl_read_file`'s: the file's bytes up to the first NUL, that NUL,
    then the rest of the file, its NUL, and the cells of the buffer past
    them): `nurl_alloc` of all of it, all stored. The block. -/
def textJunkM (h : Heap Nat) (t junk : List Nat) : Option (Heap Nat × Nat) :=
  (putAll (h.alloc (t.length + 1 + junk.length)).1 h.nid 0 (t ++ [0] ++ junk)).map fun h2 => (h2, h.nid)

/-- `textJunkM` does not go wrong on a text with no NUL: `textStrM_ok`'s
    facts, of a block of the text, its NUL and what follows. -/
theorem textJunkM_ok (h : Heap Nat) (t junk : List Nat) (hnz : ∀ x ∈ t, x ≠ 0) :
    ∃ r, textJunkM h t junk = some r ∧ r.2 = h.nid ∧ r.1.live = A1.upd h.live h.nid true ∧
      r.1.nid = h.nid + 1 ∧ r.1.size h.nid = t.length + 1 + junk.length ∧
      (∀ c, c ≠ h.nid → r.1.cell c = h.cell c ∧ r.1.size c = h.size c) ∧
      TextAt r.1 h.nid 0 t := by
  let h1 := (h.alloc (t.length + 1 + junk.length)).1
  obtain ⟨h2, he, hlv, hsz, hn2, hoth, hcell⟩ := putAll_ok (d := h.nid) (t ++ [0] ++ junk) h1 0
    (by simp [h1, Heap.alloc, A1.upd]) (by simp [h1, Heap.alloc, A1.upd]; omega)
  have hc0 : ∀ i, i ≤ t.length → h2.cell h.nid i = (t ++ [0])[i]? := fun i hi => by
    rw [hcell i, ite_eq_left (by simp; omega), Nat.sub_zero,
      List.getElem?_append_left (by simp; omega)]
  refine ⟨(h2, h.nid), by simp only [textJunkM]; rw [show (h.alloc _).1 = h1 from rfl, he]; rfl, rfl,
    by rw [hlv]; rfl, by rw [hn2]; rfl, by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun c hc => ⟨by rw [hoth c hc]; simp [h1, Heap.alloc, A1.upd, hc],
      by rw [hsz]; simp [h1, Heap.alloc, A1.upd, hc]⟩, ?_⟩
  refine ⟨by rw [hlv]; simp [h1, Heap.alloc, A1.upd], by rw [hsz]; simp [h1, Heap.alloc, A1.upd]; omega,
    fun i hi => ?_, hnz, ?_⟩
  · rw [Nat.zero_add, hc0 i (by omega), List.getElem?_append_left hi, List.getElem?_eq_getElem hi]
  · rw [Nat.zero_add, hc0 _ (Nat.le_refl _), List.getElem?_append_right (Nat.le_refl _)]; simp

end B
