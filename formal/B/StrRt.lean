module

public import B.Vec

@[expose] public section

/-!
# The runtime's text primitives (AGORA-1164)

`nurl_str_len`, `nurl_str_cat`, `nurl_str_cat3` and `nurl_str_cat4`
(`stdlib/core/string.nu`, raw code over libc's `strlen` and `memcpy`), and
`nurl_strdup` (`stdlib/runtime_core.c` §9a: `strlen`, `nurl_alloc`, `memcpy`).

libc's `strlen` is its specification (`strlenM`): the cells from the pointer
up to the first 0, counted, each read inside the block. A read that would
leave the block is `none`, the model's out-of-bounds access. `memcpy` is
`copyAt` (`B/Vec.lean`). The concatenations and the copy are one operation
(`catM`):
- the length of each source;
- for an empty result, the runtime's shared empty string `nurl__empty_str`,
  a static block that holds the NUL (`nurl_strdup_n a 0`; `nurl_strdup` of
  `""`), with nothing allocated;
- otherwise one fresh block of the lengths' sum plus one, each source's bytes
  copied at its offset, and the last source's NUL copied with its bytes
  (`memcpy … + lb 1`).

`catM_ok`: for sources that are texts in live blocks (`TextAt`), the
operation does not go wrong. Its result holds the sources' bytes one after
the other, then the NUL, and the sources are as they were.
-/

namespace B

/-- Block `b` holds the text `src` from cell `o`: the block is live, `src`'s
    bytes are nonzero, and the NUL after them is inside the block. (The same
    as `StrSrc.On`, `B/Summaries.lean`.) -/
def TextAt (h : Heap Nat) (b o : Nat) (src : List Nat) : Prop :=
  h.live b = true ∧ o + src.length < h.size b ∧
  (∀ i (hi : i < src.length), h.cell b (o + i) = some src[i]) ∧
  (∀ x ∈ src, x ≠ 0) ∧ h.cell b (o + src.length) = some 0

namespace TextAt

variable {h h' : Heap Nat} {b o : Nat} {src : List Nat}

/-- A cell of the text, its NUL included. -/
theorem cell0 (ht : TextAt h b o src) {i : Nat} (hi : i ≤ src.length) :
    h.cell b (o + i) = (src ++ [0])[i]? := by
  obtain ⟨_, _, hc, _, hn⟩ := ht
  rcases Nat.lt_or_ge i src.length with hlt | hge
  · rw [hc i hlt, List.getElem?_append_left hlt, List.getElem?_eq_getElem hlt]
  · have : i = src.length := by omega
    subst this
    rw [hn, List.getElem?_append_right (Nat.le_refl _)]
    simp

/-- A heap in which block `b` is as it was: live, of its size, its cells. -/
theorem at_ (ht : TextAt h b o src) (hl : h'.live b = h.live b) (hs : h'.size b = h.size b)
    (hc : h'.cell b = h.cell b) : TextAt h' b o src := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := ht
  exact ⟨by rw [hl]; exact h1, by rw [hs]; exact h2, fun i hi => by rw [hc]; exact h3 i hi, h4,
    by rw [hc]; exact h5⟩

/-- A heap with the same liveness and sizes, and the same cells in `b`. -/
theorem keep (ht : TextAt h b o src) (hl : h'.live = h.live) (hs : h'.size = h.size)
    (hc : h'.cell b = h.cell b) : TextAt h' b o src :=
  ht.at_ (by rw [hl]) (by rw [hs]) hc

end TextAt

/-- `strlen` from cell `o` of block `b`: the cells up to the first 0,
    counted; `none` where a read would leave the block first (`k`: the reads
    left). -/
def scanLen (h : Heap Nat) (b : Nat) : Nat → Nat → Option Nat
  | _, 0 => none
  | o, k + 1 =>
    match h.load b o with
    | none => none
    | some 0 => some 0
    | some (_ + 1) => (scanLen h b (o + 1) k).map (· + 1)

/-- libc's `strlen` on the model's heap: at most the cells left in the
    block are read. -/
def strlenM (h : Heap Nat) (b o : Nat) : Option Nat := scanLen h b o (h.size b - o)

theorem scanLen_ok {h : Heap Nat} {b : Nat} : ∀ (n k o : Nat), n < k →
    (∀ i, i < n → ∃ y, h.load b (o + i) = some (y + 1)) → h.load b (o + n) = some 0 →
    scanLen h b o k = some n := by
  intro n
  induction n with
  | zero =>
    intro k o hk _ h0
    obtain ⟨k, rfl⟩ : ∃ k', k = k' + 1 := ⟨k - 1, by omega⟩
    rw [Nat.add_zero] at h0
    simp [scanLen, h0]
  | succ n ih =>
    intro k o hk hall h0
    obtain ⟨k, rfl⟩ : ∃ k', k = k' + 1 := ⟨k - 1, by omega⟩
    obtain ⟨y, hy⟩ := hall 0 (by omega)
    rw [Nat.add_zero] at hy
    have hr : scanLen h b (o + 1) k = some n :=
      ih k (o + 1) (by omega)
        (fun i hi => by
          obtain ⟨z, hz⟩ := hall (i + 1) (by omega)
          exact ⟨z, by rw [show o + 1 + i = o + (i + 1) by omega]; exact hz⟩)
        (by rw [show o + 1 + n = o + (n + 1) by omega]; exact h0)
    simp [scanLen, hy, hr]

/-- `strlen` of a text answers its length, reading inside its block. -/
theorem strlenM_ok {h : Heap Nat} {b o : Nat} {src : List Nat} (ht : TextAt h b o src) :
    strlenM h b o = some src.length := by
  obtain ⟨hl, hlt, hc, hnz, hn⟩ := ht
  have hld : ∀ i, i ≤ src.length → h.load b (o + i) = h.cell b (o + i) := fun i hi => by
    simp only [Heap.load, hl, true_and]
    rw [ite_eq_left (by omega)]
  refine scanLen_ok _ _ _ (by omega) (fun i hi => ?_) (by rw [hld _ (Nat.le_refl _), hn])
  have hne := hnz _ (List.getElem_mem hi)
  exact ⟨src[i] - 1, by rw [hld i (by omega), hc i hi]; congr 1; omega⟩

/-- The lengths `strlen` answers for each source, or `none`. -/
def lensM (h : Heap Nat) : List (Nat × Nat) → Option (List Nat)
  | [] => some []
  | (b, o) :: qs => (strlenM h b o).bind fun n => (lensM h qs).map (n :: ·)

/-- The copies into block `d` from offset `p`: each source's `n` bytes at
    its offset, the last one's NUL with them (`memcpy`). -/
def copyAll (h : Heap Nat) (d : Nat) : Nat → List ((Nat × Nat) × Nat) → Option (Heap Nat)
  | _, [] => some h
  | p, [((b, o), n)] => copyAt h b o d p (n + 1)
  | p, ((b, o), n) :: t :: rest => (copyAt h b o d p n).bind fun h1 => copyAll h1 d (p + n) (t :: rest)

/-- `nurl_str_cat` / `nurl_str_cat3` / `nurl_str_cat4` over their sources,
    and `nurl_strdup` over its one: the lengths first; an empty result is
    the shared empty string `e` (no allocation); otherwise a fresh block of
    the sum plus one cells, and the copies. The result's block. -/
def catM (h : Heap Nat) (e : Nat) (qs : List (Nat × Nat)) : Option (Heap Nat × Nat) :=
  (lensM h qs).bind fun ns =>
    if ns.sum = 0 then some (h, e)
    else (copyAll (h.alloc (ns.sum + 1)).1 h.nid 0 (qs.zip ns)).map fun h2 => (h2, h.nid)

/-- A text source: its block, its offset, its bytes. -/
abbrev Src := (Nat × Nat) × List Nat

/-- The bytes of the sources, one after the other. -/
def srcBytes (qs : List Src) : List Nat := (qs.map (·.2)).flatten

theorem lensM_ok {h : Heap Nat} : ∀ (qs : List Src), (∀ q ∈ qs, TextAt h q.1.1 q.1.2 q.2) →
    lensM h (qs.map (·.1)) = some (qs.map (·.2.length))
  | [], _ => rfl
  | ((b, o), src) :: qs, hon => by
    have h1 : strlenM h b o = some src.length := strlenM_ok (hon ((b, o), src) (by simp))
    have h2 := lensM_ok qs (fun q hq => hon q (by simp [hq]))
    simp only [List.map_cons, lensM, h1, Option.bind_some, h2, Option.map_some]

theorem zip_map_fst_snd (qs : List Src) :
    (qs.map (·.1)).zip (qs.map (·.2.length)) = qs.map fun q => (q.1, q.2.length) := by
  induction qs with
  | nil => rfl
  | cons q qs ih => simp [ih]

theorem copyAll_ok {d : Nat} : ∀ (qs : List Src) (h : Heap Nat) (p : Nat), qs ≠ [] →
    (∀ q ∈ qs, TextAt h q.1.1 q.1.2 q.2) → (∀ q ∈ qs, q.1.1 ≠ d) → h.live d = true →
    p + (srcBytes qs ++ [0]).length ≤ h.size d →
    ∃ h', copyAll h d p (qs.map fun q => (q.1, q.2.length)) = some h' ∧
      h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ c, c ≠ d → h'.cell c = h.cell c) ∧
      ∀ j, h'.cell d j = if p ≤ j ∧ j < p + (srcBytes qs ++ [0]).length
        then (srcBytes qs ++ [0])[j - p]? else h.cell d j := by
  intro qs
  induction qs with
  | nil => intro _ _ hne; exact absurd rfl hne
  | cons q t ih =>
    intro h p _ hon hne hld hsz
    obtain ⟨⟨b, o⟩, src⟩ := q
    have hq : TextAt h b o src := hon ((b, o), src) (by simp)
    have hbd : b ≠ d := hne ((b, o), src) (by simp)
    have hsrc : srcBytes (((b, o), src) :: t) = src ++ srcBytes t := by simp [srcBytes]
    rw [hsrc] at hsz ⊢
    simp only [List.length_append, List.length_cons, List.length_nil] at hsz
    cases t with
    | nil =>
      have hst : srcBytes [] = [] := rfl
      simp only [hst, List.append_nil, List.length_nil, Nat.add_zero, Nat.zero_add] at hsz ⊢
      obtain ⟨h', hcp, hlv, hsz', hn, hoth, hcell⟩ := copyAt_ok (h := h) (o := o) (p := p) hbd hq.1
        hld (src.length + 1) (by have := hq.2.1; omega) (by omega)
        (fun k hk => by rw [hq.cell0 (by omega), List.getElem?_eq_getElem (by simp; omega)]; rfl)
      refine ⟨h', by simpa [copyAll] using hcp, hlv, hsz', hn, hoth, fun j => ?_⟩
      rw [hcell j]
      simp only [List.length_append, List.length_cons, List.length_nil]
      by_cases hj : p ≤ j ∧ j < p + (src.length + 1)
      · rw [ite_eq_left hj, ite_eq_left (by omega), hq.cell0 (by omega)]
      · rw [ite_eq_right hj, ite_eq_right (by omega)]
    | cons t1 rest =>
      obtain ⟨h1, hcp, hlv1, hsz1, hn1, hoth1, hcell1⟩ := copyAt_ok (h := h) (o := o) (p := p) hbd hq.1
        hld src.length (by have := hq.2.1; omega) (by omega)
        (fun k hk => by rw [hq.2.2.1 k hk]; rfl)
      have hon1 : ∀ q ∈ t1 :: rest, TextAt h1 q.1.1 q.1.2 q.2 := fun q hq' =>
        (hon q (by simp [hq'])).keep hlv1 hsz1 (hoth1 _ (hne q (by simp [hq'])))
      obtain ⟨h', hca, hlv, hsz', hn, hoth, hcell⟩ := ih h1 (p + src.length) (by simp) hon1
        (fun q hq' => hne q (by simp [hq'])) (by rw [hlv1]; exact hld)
        (by rw [hsz1]; simp only [List.length_append, List.length_cons, List.length_nil]; omega)
      refine ⟨h', ?_, by rw [hlv, hlv1], by rw [hsz', hsz1], by rw [hn, hn1],
        fun c hc => by rw [hoth c hc, hoth1 c hc], fun j => ?_⟩
      · simp only [List.map_cons, copyAll, hcp, Option.bind_some]
        simpa using hca
      · rw [hcell j, hcell1 j]
        simp only [List.length_append, List.length_cons, List.length_nil]
        by_cases hj1 : j < p
        · rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega)]
        by_cases hj2 : j < p + src.length
        · rw [ite_eq_right (by omega), ite_eq_left (by omega), ite_eq_left (by omega), hq.2.2.1 _ (by omega),
            List.append_assoc, List.getElem?_append_left (by omega), List.getElem?_eq_getElem (by omega)]
        by_cases hj3 : j < p + src.length + (srcBytes (t1 :: rest) ++ [0]).length
        · simp only [List.length_append, List.length_cons, List.length_nil] at hj3
          rw [ite_eq_left (by omega), ite_eq_left (by omega), List.append_assoc,
            show (src ++ (srcBytes (t1 :: rest) ++ [0]))[j - p]? =
              (srcBytes (t1 :: rest) ++ [0])[j - p - src.length]? from List.getElem?_append_right (by omega)]
          congr 1; omega
        · simp only [List.length_append, List.length_cons, List.length_nil] at hj3
          rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega)]

/-- **`catM` does not go wrong on texts** (AGORA-1164). For sources that are
    texts in live blocks (and a fresh block that is none of them), the
    operation answers. Either the result is empty and is the shared empty
    string `e`, the heap unchanged, or it is a fresh block (`h.nid`) of the
    total plus one cells that holds the sources' bytes one after the other,
    then the NUL; nothing else changes but that block's coming to life. -/
theorem catM_ok {h : Heap Nat} {e : Nat} (hw : h.WF) {qs : List Src} (hq0 : qs ≠ [])
    (hon : ∀ q ∈ qs, TextAt h q.1.1 q.1.2 q.2) :
    ∃ r, catM h e (qs.map (·.1)) = some r ∧
      ((srcBytes qs = [] ∧ r = (h, e)) ∨
       (srcBytes qs ≠ [] ∧ r.2 = h.nid ∧ r.1.live = A1.upd h.live h.nid true ∧ r.1.nid = h.nid + 1 ∧
        r.1.size h.nid = (srcBytes qs).length + 1 ∧
        (∀ c, c ≠ h.nid → r.1.cell c = h.cell c ∧ r.1.size c = h.size c) ∧
        TextAt r.1 h.nid 0 (srcBytes qs))) := by
  have hl := lensM_ok qs hon
  have hsum : (qs.map (·.2.length)).sum = (srcBytes qs).length := by
    simp [srcBytes, List.length_flatten, Function.comp_def]
  unfold catM
  rw [hl, Option.bind_some, hsum]
  by_cases he : (srcBytes qs).length = 0
  · rw [ite_eq_left he]
    exact ⟨_, rfl, Or.inl ⟨List.eq_nil_of_length_eq_zero he, rfl⟩⟩
  rw [ite_eq_right he]
  -- the fresh block, then the copies into it
  let h1 := (h.alloc ((srcBytes qs).length + 1)).1
  have hne : ∀ q ∈ qs, q.1.1 ≠ h.nid := fun q hq e' => by
    have := (hon q hq).1; rw [e', hw h.nid (Nat.le_refl _)] at this; cases this
  have hon1 : ∀ q ∈ qs, TextAt h1 q.1.1 q.1.2 q.2 := fun q hq => by
    obtain ⟨a1, a2, a3, a4, a5⟩ := hon q hq
    have hn := hne q hq
    refine ⟨by simp [h1, Heap.alloc, A1.upd, hn, a1], by simp [h1, Heap.alloc, A1.upd, hn]; exact a2,
      fun i hi => by simp [h1, Heap.alloc, A1.upd, hn]; exact a3 i hi, a4,
      by simp [h1, Heap.alloc, A1.upd, hn]; exact a5⟩
  obtain ⟨h2, hca, hlv, hsz, hn2, hoth, hcell⟩ := copyAll_ok qs h1 0 hq0 hon1 hne
    (by simp [h1, Heap.alloc, A1.upd]) (by simp [h1, Heap.alloc, A1.upd])
  rw [zip_map_fst_snd, show (h.alloc ((srcBytes qs).length + 1)).1 = h1 from rfl, hca]
  refine ⟨_, rfl, Or.inr ⟨fun e' => he (by rw [e']; rfl), rfl, by rw [hlv]; rfl,
    by rw [hn2]; rfl, by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun c hc => ⟨by rw [hoth c hc]; simp [h1, Heap.alloc, A1.upd, hc],
      by rw [hsz]; simp [h1, Heap.alloc, A1.upd, hc]⟩, ?_⟩⟩
  have hc0 : ∀ i, i ≤ (srcBytes qs).length → h2.cell h.nid i = (srcBytes qs ++ [0])[i]? := fun i hi => by
    rw [hcell i, ite_eq_left (by simp; omega), Nat.sub_zero]
  have hnz : ∀ x ∈ srcBytes qs, x ≠ 0 := fun x hx => by
    simp only [srcBytes, List.mem_flatten, List.mem_map] at hx
    obtain ⟨_, ⟨q, hq, rfl⟩, hxq⟩ := hx
    exact (hon q hq).2.2.2.1 x hxq
  refine ⟨by rw [hlv]; simp [h1, Heap.alloc, A1.upd], by rw [hsz]; simp [h1, Heap.alloc, A1.upd],
    fun i hi => ?_, hnz, ?_⟩
  · rw [Nat.zero_add, hc0 i (by omega), List.getElem?_append_left hi, List.getElem?_eq_getElem hi]
  · rw [Nat.zero_add, hc0 _ (Nat.le_refl _), List.getElem?_append_right (Nat.le_refl _)]; simp

end B
