module

public import B.StrRt

@[expose] public section

/-!
# The runtime's text comparisons (AGORA-1164)

`nurl_str_eq` and `nurl_str_cmp` (libc's `strcmp`), `nurl_str_starts`
(`strncmp` over the prefix's `strlen`), `nurl_str_ends` (two `strlen`s and a
`memcmp`) and `nurl_str_find` (`strstr`), all in `stdlib/core/string.nu`.
libc's functions are their specifications:
- `strcmpM`: the cells of both texts read in step up to the first difference
  or the first NUL; the answer is the sign of that difference.
- `strncmpM`: the same, at most `n` cells.
- `memcmpM`: exactly `n` cells of each.
- `strstrM`: the first offset of the haystack at which the needle starts.

Each read is inside its block. A read that would leave the block is `none`,
the model's out-of-bounds access.

What each answers, for texts in live blocks (`TextAt`):
- `strcmpM_ok`: the lexicographic order of the two texts (`lexCmp`).
- `strncmpM_prefix`: 0 exactly when the second text starts the first.
- `strEndsM_ok`: 1 exactly when the second text ends the first.
- `strstrM_ok`: the first offset at which the needle starts, or none.
-/

namespace B

/-- The texts' order: byte by byte, a text before every text it starts. -/
def lexCmp : List Nat → List Nat → Int
  | [], [] => 0
  | [], _ :: _ => -1
  | _ :: _, [] => 1
  | x :: xs, y :: ys => if x < y then -1 else if y < x then 1 else lexCmp xs ys

/-- The cells of block `b` from `o` read as the text `s` and its NUL, each
    read inside the block. -/
def Reads (h : Heap Nat) (b o : Nat) (s : List Nat) : Prop :=
  (∀ i, i ≤ s.length → h.load b (o + i) = (s ++ [0])[i]?) ∧ ∀ x ∈ s, x ≠ 0

theorem TextAt.reads {h : Heap Nat} {b o : Nat} {s : List Nat} (ht : TextAt h b o s) : Reads h b o s := by
  refine ⟨fun i hi => ?_, ht.2.2.2.1⟩
  simp only [Heap.load, ht.1, true_and]
  rw [ite_eq_left (by have := ht.2.1; omega)]
  exact ht.cell0 hi

namespace Reads

variable {h : Heap Nat} {b o : Nat}

theorem nil (hr : Reads h b o []) : h.load b o = some 0 := by
  have := hr.1 0 (Nat.le_refl _); simpa using this

theorem head {x : Nat} {s : List Nat} (hr : Reads h b o (x :: s)) : h.load b o = some x ∧ x ≠ 0 := by
  have := hr.1 0 (by simp); exact ⟨by simpa using this, hr.2 x (by simp)⟩

theorem tail {x : Nat} {s : List Nat} (hr : Reads h b o (x :: s)) : Reads h b (o + 1) s :=
  ⟨fun i hi => by
    have := hr.1 (i + 1) (by simp; omega)
    rw [show o + 1 + i = o + (i + 1) by omega, this]; simp,
   fun y hy => hr.2 y (by simp [hy])⟩

end Reads

/-- The text from cell `o + k`: what follows the first `k` bytes. -/
theorem Reads.drop {h : Heap Nat} {b : Nat} : ∀ (k o : Nat) {s : List Nat}, k ≤ s.length →
    Reads h b o s → Reads h b (o + k) (s.drop k)
  | 0, _, _, _, hr => by simpa using hr
  | k + 1, _, [], hk, _ => by simp at hk
  | k + 1, o, x :: s, hk, hr => by
    have := Reads.drop k (o + 1) (s := s) (by simp at hk; omega) hr.tail
    rw [show o + (k + 1) = o + 1 + k by omega]; simpa using this


/-! ## `strcmp` -/

/-- `strcmp` from cells `o1` of `b1` and `o2` of `b2`, at most `k` steps. -/
def cmpScan (h : Heap Nat) (b1 b2 : Nat) : Nat → Nat → Nat → Option Int
  | _, _, 0 => none
  | o1, o2, k + 1 =>
    match h.load b1 o1, h.load b2 o2 with
    | some x, some y =>
      if x < y then some (-1) else if y < x then some 1
      else if x = 0 then some 0 else cmpScan h b1 b2 (o1 + 1) (o2 + 1) k
    | _, _ => none

/-- libc's `strcmp`: the first text's cells bound the reads (it stops at
    its NUL at the latest). -/
def strcmpM (h : Heap Nat) (b1 o1 b2 o2 : Nat) : Option Int := cmpScan h b1 b2 o1 o2 (h.size b1 - o1)

theorem cmpScan_ok {h : Heap Nat} {b1 b2 : Nat} : ∀ (s1 s2 : List Nat) (o1 o2 k : Nat),
    s1.length < k → Reads h b1 o1 s1 → Reads h b2 o2 s2 →
    cmpScan h b1 b2 o1 o2 k = some (lexCmp s1 s2) := by
  intro s1
  induction s1 with
  | nil =>
    intro s2 o1 o2 k hk r1 r2
    obtain ⟨k, rfl⟩ : ∃ k', k = k' + 1 := ⟨k - 1, by omega⟩
    cases s2 with
    | nil => simp [cmpScan, r1.nil, r2.nil, lexCmp]
    | cons y ys =>
      obtain ⟨hy, hy0⟩ := r2.head
      simp [cmpScan, r1.nil, hy, lexCmp, Nat.pos_of_ne_zero hy0]
  | cons x xs ih =>
    intro s2 o1 o2 k hk r1 r2
    obtain ⟨k, rfl⟩ : ∃ k', k = k' + 1 := ⟨k - 1, by simp at hk; omega⟩
    obtain ⟨hx, hx0⟩ := r1.head
    cases s2 with
    | nil =>
      have hn : ¬ x < 0 := by omega
      simp [cmpScan, hx, r2.nil, lexCmp, Nat.pos_of_ne_zero hx0]
    | cons y ys =>
      obtain ⟨hy, _⟩ := r2.head
      have hr := ih ys (o1 + 1) (o2 + 1) k (by simp at hk; omega) r1.tail r2.tail
      simp only [cmpScan, hx, hy, lexCmp]
      by_cases h1 : x < y
      · simp [h1]
      by_cases h2 : y < x
      · simp [h1, h2]
      · simp [h1, h2, hx0, hr]

/-- **`strcmp` of two texts** answers their order, every read inside the
    blocks. -/
theorem strcmpM_ok {h : Heap Nat} {b1 o1 b2 o2 : Nat} {s1 s2 : List Nat} (t1 : TextAt h b1 o1 s1)
    (t2 : TextAt h b2 o2 s2) : strcmpM h b1 o1 b2 o2 = some (lexCmp s1 s2) :=
  cmpScan_ok s1 s2 o1 o2 _ (by have := t1.2.1; omega) t1.reads t2.reads

theorem lexCmp_eq_zero : ∀ (s1 s2 : List Nat), lexCmp s1 s2 = 0 ↔ s1 = s2
  | [], [] => by simp [lexCmp]
  | [], _ :: _ => by simp [lexCmp]
  | _ :: _, [] => by simp [lexCmp]
  | x :: xs, y :: ys => by
    simp only [lexCmp, List.cons.injEq]
    by_cases h1 : x < y
    · simp [h1]; omega
    by_cases h2 : y < x
    · simp [h1, h2]; omega
    · have : x = y := by omega
      simp [this, lexCmp_eq_zero xs ys]

/-! ## `strncmp` -/

/-- libc's `strncmp`: at most `n` cells of each, stopping at the first
    difference or NUL. -/
def strncmpM (h : Heap Nat) (b1 b2 : Nat) : Nat → Nat → Nat → Option Int
  | _, _, 0 => some 0
  | o1, o2, n + 1 =>
    match h.load b1 o1, h.load b2 o2 with
    | some x, some y =>
      if x < y then some (-1) else if y < x then some 1
      else if x = 0 then some 0 else strncmpM h b1 b2 (o1 + 1) (o2 + 1) n
    | _, _ => none

/-- `strncmp` of a text against the whole of another (its `strlen` as the
    bound): the answer is 0 exactly when the second starts the first. -/
theorem strncmpM_prefix {h : Heap Nat} {b1 b2 : Nat} : ∀ (p s : List Nat) (o1 o2 : Nat),
    Reads h b1 o1 s → Reads h b2 o2 p →
    ∃ r, strncmpM h b1 b2 o1 o2 p.length = some r ∧ (r = 0 ↔ p <+: s) := by
  intro p
  induction p with
  | nil => intro s o1 o2 _ _; exact ⟨0, rfl, by simp⟩
  | cons y ys ih =>
    intro s o1 o2 r1 r2
    obtain ⟨hy, hy0⟩ := r2.head
    cases s with
    | nil =>
      refine ⟨-1, ?_, by simp⟩
      simp [strncmpM, r1.nil, hy, Nat.pos_of_ne_zero hy0]
    | cons x xs =>
      obtain ⟨hx, hx0⟩ := r1.head
      obtain ⟨r, hr, hiff⟩ := ih xs (o1 + 1) (o2 + 1) r1.tail r2.tail
      simp only [List.length_cons, strncmpM, hx, hy]
      by_cases h1 : x < y
      · refine ⟨-1, by simp [h1], ?_⟩
        simp only [List.cons_prefix_cons]
        exact ⟨fun h => by simp at h, fun ⟨e, _⟩ => by omega⟩
      by_cases h2 : y < x
      · refine ⟨1, by simp [h1, h2], ?_⟩
        simp only [List.cons_prefix_cons]
        exact ⟨fun h => by simp at h, fun ⟨e, _⟩ => by omega⟩
      · have hxy : x = y := by omega
        refine ⟨r, by simp [h1, h2, hx0, hr], ?_⟩
        rw [List.cons_prefix_cons, hiff]; simp [hxy]

/-! ## `memcmp` -/

/-- libc's `memcmp`: exactly `n` cells of each, the sign of the first
    difference. -/
def memcmpM (h : Heap Nat) (b1 b2 : Nat) : Nat → Nat → Nat → Option Int
  | _, _, 0 => some 0
  | o1, o2, n + 1 =>
    match h.load b1 o1, h.load b2 o2 with
    | some x, some y =>
      if x < y then some (-1) else if y < x then some 1 else memcmpM h b1 b2 (o1 + 1) (o2 + 1) n
    | _, _ => none

/-- `memcmp` of the bytes of two texts of one length: 0 exactly when they
    are equal. -/
theorem memcmpM_ok {h : Heap Nat} {b1 b2 : Nat} : ∀ (s1 s2 : List Nat) (o1 o2 : Nat),
    s1.length = s2.length → Reads h b1 o1 s1 → Reads h b2 o2 s2 →
    ∃ r, memcmpM h b1 b2 o1 o2 s2.length = some r ∧ (r = 0 ↔ s1 = s2) := by
  intro s1
  induction s1 with
  | nil => intro s2 o1 o2 hl _ _; cases s2 with
    | nil => exact ⟨0, rfl, by simp⟩
    | cons _ _ => simp at hl
  | cons x xs ih =>
    intro s2 o1 o2 hl r1 r2
    cases s2 with
    | nil => simp at hl
    | cons y ys =>
      obtain ⟨hx, _⟩ := r1.head
      obtain ⟨hy, _⟩ := r2.head
      obtain ⟨r, hr, hiff⟩ := ih ys (o1 + 1) (o2 + 1) (by simpa using hl) r1.tail r2.tail
      simp only [List.length_cons, memcmpM, hx, hy, List.cons.injEq]
      by_cases h1 : x < y
      · exact ⟨-1, by simp [h1], fun h => by simp at h, fun ⟨e, _⟩ => by omega⟩
      by_cases h2 : y < x
      · exact ⟨1, by simp [h1, h2], fun h => by simp at h, fun ⟨e, _⟩ => by omega⟩
      · exact ⟨r, by simp [h1, h2, hr], by rw [hiff]; exact ⟨fun h => ⟨by omega, h⟩, fun h => h.2⟩⟩

/-- `nurl_str_ends`: the two `strlen`s, then 0 if the suffix is the longer,
    otherwise `memcmp` of the text's last bytes against the suffix. -/
def strEndsM (h : Heap Nat) (b1 o1 b2 o2 : Nat) : Option Nat :=
  (strlenM h b1 o1).bind fun sl => (strlenM h b2 o2).bind fun pl =>
    if sl < pl then some 0
    else (memcmpM h b1 b2 (o1 + (sl - pl)) o2 pl).map fun c => if c = 0 then 1 else 0

/-- **`nurl_str_ends` of two texts** answers 1 exactly when the second ends
    the first, every read inside the blocks. -/
theorem strEndsM_ok {h : Heap Nat} {b1 o1 b2 o2 : Nat} {s p : List Nat} (t1 : TextAt h b1 o1 s)
    (t2 : TextAt h b2 o2 p) : ∃ r, strEndsM h b1 o1 b2 o2 = some r ∧ (r = 1 ↔ p <:+ s) := by
  unfold strEndsM
  rw [strlenM_ok t1, strlenM_ok t2, Option.bind_some, Option.bind_some]
  by_cases hl : s.length < p.length
  · refine ⟨0, by simp [hl], ?_⟩
    simp only [Nat.zero_ne_one, false_iff]
    intro hs; have := hs.length_le; omega
  · rw [ite_eq_right hl]
    have hd := Reads.drop (s.length - p.length) o1 (by omega) t1.reads
    obtain ⟨c, hc, hiff⟩ := memcmpM_ok (s.drop (s.length - p.length)) p _ _ (by simp; omega) hd t2.reads
    refine ⟨if c = 0 then 1 else 0, by rw [hc]; rfl, ?_⟩
    rw [List.suffix_iff_eq_drop]
    by_cases hc0 : c = 0
    · simp only [hc0, ↓reduceIte, true_iff]; exact (hiff.mp hc0).symm
    · simp only [hc0, ↓reduceIte, Nat.zero_ne_one, false_iff]
      exact fun e => hc0 (hiff.mpr e.symm)

/-! ## `strstr` -/

/-- The first offset `i ≥ j` of the haystack (at most its length) at which
    the needle starts, by `strncmp` against the needle at each offset; `k`
    offsets left. -/
def findScan (h : Heap Nat) (b1 b2 o2 n : Nat) : Nat → Nat → Nat → Option (Option Nat)
  | _, _, 0 => some none
  | o1, i, k + 1 =>
    match strncmpM h b1 b2 o1 o2 n with
    | none => none
    | some c => if c = 0 then some (some i) else findScan h b1 b2 o2 n (o1 + 1) (i + 1) k

/-- libc's `strstr`: the first offset of the haystack at which the needle
    starts, or none (the null pointer). -/
def strstrM (h : Heap Nat) (b1 o1 b2 o2 : Nat) : Option (Option Nat) :=
  (strlenM h b1 o1).bind fun hl => (strlenM h b2 o2).bind fun nl => findScan h b1 b2 o2 nl o1 0 (hl + 1)

/-- The first offset `i` (at most the text's length) at which `p` starts
    the rest of `s`, from offset `j`. -/
def firstAt (p : List Nat) : List Nat → Nat → Option Nat
  | [], j => if p = [] then some j else none
  | x :: xs, j => if p <+: x :: xs then some j else firstAt p xs (j + 1)

theorem findScan_ok {h : Heap Nat} {b1 b2 o2 : Nat} {p : List Nat} (rp : Reads h b2 o2 p) :
    ∀ (s : List Nat) (o1 j : Nat), Reads h b1 o1 s →
    findScan h b1 b2 o2 p.length o1 j (s.length + 1) = some (firstAt p s j) := by
  intro s
  induction s with
  | nil =>
    intro o1 j r1
    obtain ⟨c, hc, hiff⟩ := strncmpM_prefix p [] o1 o2 r1 rp
    simp only [List.length_nil, findScan, hc, firstAt]
    by_cases hp : p = []
    · simp [hp] at hiff ⊢; simp [hiff]
    · have : c ≠ 0 := fun e => hp (List.prefix_nil.mp (hiff.mp e))
      simp [this, hp]
  | cons x xs ih =>
    intro o1 j r1
    obtain ⟨c, hc, hiff⟩ := strncmpM_prefix p (x :: xs) o1 o2 r1 rp
    simp only [List.length_cons, findScan, hc, firstAt]
    by_cases hc0 : c = 0
    · simp [hc0, hiff.mp hc0]
    · have : ¬ p <+: x :: xs := fun e => hc0 (hiff.mpr e)
      simp only [hc0, ↓reduceIte, this]
      exact ih (o1 + 1) (j + 1) r1.tail

/-- **`strstr` of two texts** answers the first offset at which the needle
    starts, every read inside the blocks. -/
theorem strstrM_ok {h : Heap Nat} {b1 o1 b2 o2 : Nat} {s p : List Nat} (t1 : TextAt h b1 o1 s)
    (t2 : TextAt h b2 o2 p) : strstrM h b1 o1 b2 o2 = some (firstAt p s 0) := by
  unfold strstrM
  rw [strlenM_ok t1, strlenM_ok t2, Option.bind_some, Option.bind_some]
  exact findScan_ok t2.reads s o1 0 t1.reads

/-- `firstAt` answers an offset at which `p` starts the rest of `s`, and no
    earlier one. -/
theorem firstAt_spec (p : List Nat) : ∀ (s : List Nat) (j i : Nat), firstAt p s j = some i →
    j ≤ i ∧ p <+: s.drop (i - j) ∧ ∀ k, j ≤ k → k < i → ¬ p <+: s.drop (k - j)
  | [], j, i, h => by
    simp only [firstAt] at h
    split at h
    · cases h; refine ⟨Nat.le_refl _, by simp [*], fun k h1 h2 => by omega⟩
    · cases h
  | x :: xs, j, i, h => by
    simp only [firstAt] at h
    split at h
    · cases h; exact ⟨Nat.le_refl _, by simpa, fun k h1 h2 => by omega⟩
    · rename_i hn
      obtain ⟨h1, h2, h3⟩ := firstAt_spec p xs (j + 1) i h
      refine ⟨by omega, ?_, fun k hk1 hk2 => ?_⟩
      · rw [show i - j = (i - (j + 1)) + 1 by omega]; simpa using h2
      · by_cases hk : k = j
        · subst hk; simpa using hn
        · have := h3 k (by omega) hk2
          rw [show k - j = (k - (j + 1)) + 1 by omega]; simpa using this

end B
