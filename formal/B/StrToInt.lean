module

public import B.StrCmp

@[expose] public section

/-!
# `nurl_str_to_int` (AGORA-1170)

`stdlib/core/string.nu`'s `nurl_str_to_int`, in NURL since AGORA-1170 (it was
libc's `atoll`, whose answer ISO C leaves undefined out of range). The model
is its code, read for read:
- `wsScan`: the loop over white space (space, `\t` … `\r`), from cell 0;
- one read of the byte after it, a sign when it is `-` or `+`, stepped over;
- `digScan`: the loop over the digits, the value accumulated negated (i64's
  least value has no positive counterpart), stopping at the first byte that
  is no digit, or at once when the next digit would take the value past
  i64's range (`i64Lim`: that least value divided by ten);
- the answer: the saturated end, or the value with its sign.

Each read is `Heap.load`, `none` outside the block. `strToIntM_ok`: for a text
in a live block (`TextAt`) it does not go wrong, because every scan stops at
or before the text's NUL (the NUL is no white space, sign or digit).
-/

namespace B

/-- White space for `nurl_str_to_int`: space, and `\t` `\n` `\v` `\f` `\r`. -/
def isWsB (c : Nat) : Bool := c == 32 || (9 ≤ c && c ≤ 13)

/-- A decimal digit's byte. -/
def isDigB (c : Nat) : Bool := 48 ≤ c && c ≤ 57

/-- The white-space loop: the index of the first byte that is not white
    space (`f`: the reads it may make). -/
def wsScan (h : Heap Nat) (b o : Nat) : Nat → Nat → Option Nat
  | 0, _ => none
  | f + 1, k => (h.load b (o + k)).bind fun c => if isWsB c then wsScan h b o f (k + 1) else some k

/-- i64's least value divided by ten (`lim`). -/
def i64Lim : Int := -922337203685477580

/-- i64's greatest value (`imax`). -/
def i64Max : Int := 9223372036854775807

/-- The digit loop: the value so far, negated, and whether it saturated. -/
def digScan (h : Heap Nat) (b o : Nat) : Nat → Nat → Int → Option (Int × Bool)
  | 0, _, _ => none
  | f + 1, k, acc => (h.load b (o + k)).bind fun c =>
      if isDigB c then
        if acc < i64Lim ∨ (acc = i64Lim ∧ 8 < c - 48) then some (acc, true)
        else digScan h b o f (k + 1) (acc * 10 - ((c - 48 : Nat) : Int))
      else some (acc, false)

/-- `nurl_str_to_int` over the text at cell `o` of block `b`. -/
def strToIntM (h : Heap Nat) (b o : Nat) : Option Int :=
  (wsScan h b o (h.size b + 1) 0).bind fun k =>
  (h.load b (o + k)).bind fun c =>
  (digScan h b o (h.size b + 1) (if c = 45 ∨ c = 43 then k + 1 else k) 0).map fun r =>
    if r.2 then (if c = 45 then -i64Max - 1 else i64Max)
    else if c = 45 then r.1
    else if r.1 < -i64Max then i64Max else -r.1

/-- A cell of the text, its NUL included, reads; the NUL's is 0. -/
theorem Reads.byte {h : Heap Nat} {b o : Nat} {s : List Nat} (hr : Reads h b o s) {k : Nat}
    (hk : k ≤ s.length) : ∃ c, h.load b (o + k) = some c ∧ (c ≠ 0 → k < s.length) := by
  rcases Nat.lt_or_ge k s.length with hlt | hge
  · rw [hr.1 k hk, List.getElem?_append_left hlt, List.getElem?_eq_getElem hlt]
    exact ⟨_, rfl, fun _ => hlt⟩
  · have : k = s.length := by omega
    subst this
    rw [hr.1 _ hk, List.getElem?_append_right (Nat.le_refl _)]
    exact ⟨0, by simp, fun h0 => absurd rfl h0⟩

theorem wsScan_ok {h : Heap Nat} {b o : Nat} {s : List Nat} (hr : Reads h b o s) :
    ∀ f k, k ≤ s.length → s.length + 1 ≤ k + f → ∃ k', wsScan h b o f k = some k' ∧ k' ≤ s.length
  | 0, k, hk, hf => by omega
  | f + 1, k, hk, hf => by
    obtain ⟨c, hc, hnz⟩ := hr.byte hk
    simp only [wsScan, hc, Option.bind_some]
    by_cases hw : isWsB c = true
    · rw [ite_eq_left hw]
      have : c ≠ 0 := fun e => by subst e; simp [isWsB] at hw
      exact wsScan_ok hr f (k + 1) (by have := hnz this; omega) (by omega)
    · rw [ite_eq_right hw]; exact ⟨k, rfl, hk⟩

theorem digScan_ok {h : Heap Nat} {b o : Nat} {s : List Nat} (hr : Reads h b o s) :
    ∀ f k acc, k ≤ s.length → s.length + 1 ≤ k + f → ∃ r, digScan h b o f k acc = some r
  | 0, k, _, hk, hf => by omega
  | f + 1, k, acc, hk, hf => by
    obtain ⟨c, hc, hnz⟩ := hr.byte hk
    simp only [digScan, hc, Option.bind_some]
    by_cases hd : isDigB c = true
    · rw [ite_eq_left hd]
      split
      · exact ⟨_, rfl⟩
      · have : c ≠ 0 := fun e => by subst e; simp [isDigB] at hd
        exact digScan_ok hr f (k + 1) _ (by have := hnz this; omega) (by omega)
    · rw [ite_eq_right hd]; exact ⟨_, rfl⟩

/-- `nurl_str_to_int` of a text does not go wrong: every read is inside the
    text's block, at or before its NUL. -/
theorem strToIntM_ok {h : Heap Nat} {b o : Nat} {s : List Nat} (ht : TextAt h b o s) :
    ∃ r, strToIntM h b o = some r := by
  have hr := ht.reads
  have hsz : s.length + 1 ≤ h.size b := by have := ht.2.1; omega
  obtain ⟨k, hk, hkl⟩ := wsScan_ok hr (h.size b + 1) 0 (Nat.zero_le _) (by omega)
  obtain ⟨c, hc, hnz⟩ := hr.byte hkl
  have hk1 : (if c = 45 ∨ c = 43 then k + 1 else k) ≤ s.length := by
    split
    · rename_i hs
      have : c ≠ 0 := by rcases hs with e | e <;> omega
      have := hnz this; omega
    · exact hkl
  obtain ⟨r, hr'⟩ := digScan_ok hr (h.size b + 1) _ 0 hk1 (by omega)
  exact ⟨_, by simp only [strToIntM, hk, hc, Option.bind_some, hr', Option.map_some]; rfl⟩

end B
