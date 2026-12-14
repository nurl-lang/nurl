module

@[expose] public section

/-!
# The guard of a loop versioned by its range checks (AGORA-1182)

nurlc gives an innermost `~ <` loop whose Vec accesses index the counter
plus an offset fixed for the loop a second copy, entered when a guard ahead
of the loop holds, in which each such access is preceded by
`llvm.assume(icmp ult idx, len)`, `len` the Vec's length read by the guard
(compiler/nurlc.nu, `__rv_loop`). An assumption that is false is undefined
behaviour, so this file proves it true, in the arithmetic LLVM runs: 64-bit
words, adds that wrap, `slt`/`sle`/`sge` reading a word as signed and `ult`
as unsigned.

The guard checks the counter's first value `lo`, the bound `B` and the
offset `c` within `[-2^62, 2^62)`, `lo + c >= 0` and `B + c <= len`. In the
copy the counter `iv` starts at `lo`, is checked `iv < B` at the head, and
changes only by its `+1` step (its slot is stored nowhere else in the loop
and never escapes; `B` and `c` are fixed). `step_keeps_start` shows the
step keeps `lo ≤ iv`; `index_below_length` that every index `iv + c` the
copy forms is then below `len`.

An access whose index is the counter times a stride, `m * (iv + c0) + c1`
(AGORA-1198), has a guard of its own: `lo`, `B`, `c0` and `m` within
`[-2^30, 2^30)`, `m ≥ 0`, and the first and last index of the column in
range. `stride_index_below_length` proves every index of the copy is then
below `len`.
-/

namespace D.RangeVersion

/-- `2^62`: the guard keeps `lo`, `B` and `c` in `[-2^62, 2^62)`, so no sum
of two of them wraps. (At `2^62` itself `B + c` could be `2^63`, which reads
as the least signed word, and `B + c ≤ len` would hold for any `len`.) -/
def lim : Int := 4611686018427387904

/-- The `+1` step keeps the counter at or above its first value: it is below
`B < 2^62`, so the add does not wrap. -/
theorem step_keeps_start (lo B iv : BitVec 64)
    (hB : B.toInt < lim)
    (h1 : lo.toInt ≤ iv.toInt) (h2 : iv.toInt < B.toInt) :
    lo.toInt ≤ (iv + 1#64).toInt := by
  have one : (iv + 1#64).toNat = (iv.toNat + 1) % 2 ^ 64 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
  simp only [lim, BitVec.toInt_eq_toNat_cond, one] at *
  have := lo.isLt; have := B.isLt; have := iv.isLt
  by_cases a : 2 * lo.toNat < 2 ^ 64 <;> by_cases b : 2 * B.toNat < 2 ^ 64 <;>
    by_cases d : 2 * iv.toNat < 2 ^ 64 <;>
    by_cases e : 2 * ((iv.toNat + 1) % 2 ^ 64) < 2 ^ 64 <;>
    simp only [a, b, d, e, ite_true, ite_false] at hB h1 h2 ⊢ <;> omega

/-- Every index the copy forms is below the length the guard read: the
`llvm.assume` ahead of each access states what holds. -/
theorem index_below_length (lo B c iv len : BitVec 64)
    (hlo : -lim ≤ lo.toInt ∧ lo.toInt < lim)
    (hB : -lim ≤ B.toInt ∧ B.toInt < lim)
    (hc : -lim ≤ c.toInt ∧ c.toInt < lim)
    (g1 : 0 ≤ (lo + c).toInt)
    (g2 : (B + c).toInt ≤ len.toInt)
    (h1 : lo.toInt ≤ iv.toInt) (h2 : iv.toInt < B.toInt) :
    (iv + c).toNat < len.toNat := by
  simp only [lim, BitVec.toInt_eq_toNat_cond, BitVec.toNat_add] at *
  have := lo.isLt; have := B.isLt; have := c.isLt; have := iv.isLt; have := len.isLt
  by_cases a : 2 * lo.toNat < 2 ^ 64 <;> by_cases b : 2 * B.toNat < 2 ^ 64 <;>
    by_cases d : 2 * c.toNat < 2 ^ 64 <;> by_cases e : 2 * iv.toNat < 2 ^ 64 <;>
    by_cases f : 2 * len.toNat < 2 ^ 64 <;>
    by_cases g : 2 * ((lo.toNat + c.toNat) % 2 ^ 64) < 2 ^ 64 <;>
    by_cases h : 2 * ((B.toNat + c.toNat) % 2 ^ 64) < 2 ^ 64 <;>
    simp only [a, b, d, e, f, g, h, ite_true, ite_false] at hlo hB hc g1 g2 h1 h2 ⊢ <;> omega

/-- `2^30`: a strided index's counter, bound, inner offset and stride are
kept in `[-2^30, 2^30)` (the stride also `≥ 0`), so `m * (iv + c0)` stays
within `2^61` and adding an outer offset in `[-2^62, 2^62)` does not wrap. -/
def lim30 : Int := 1073741824

/-- A sum that cannot wrap is the sum of the integers. -/
theorem toInt_add_exact (x y : BitVec 64)
    (a : -(2^63) ≤ x.toInt + y.toInt) (b : x.toInt + y.toInt < 2^63) :
    (x + y).toInt = x.toInt + y.toInt := by
  rw [BitVec.toInt_add]; exact Int.bmod_eq_of_le (by omega) (by omega)

/-- A difference that cannot wrap is the difference of the integers. -/
theorem toInt_sub_exact (x y : BitVec 64)
    (a : -(2^63) ≤ x.toInt - y.toInt) (b : x.toInt - y.toInt < 2^63) :
    (x - y).toInt = x.toInt - y.toInt := by
  rw [BitVec.toInt_sub]; exact Int.bmod_eq_of_le (by omega) (by omega)

/-- A product that cannot wrap is the product of the integers. -/
theorem toInt_mul_exact (x y : BitVec 64)
    (a : -(2^63) ≤ x.toInt * y.toInt) (b : x.toInt * y.toInt < 2^63) :
    (x * y).toInt = x.toInt * y.toInt := by
  rw [BitVec.toInt_mul]; exact Int.bmod_eq_of_le (by omega) (by omega)

/-- `m · s` with `0 ≤ m < 2^30` and `|s| ≤ 2^31` lies within `2^61`. -/
theorem prod_bounds (m s : Int) (hm0 : 0 ≤ m) (hm : m < lim30)
    (hs1 : -(2 * lim30) ≤ s) (hs2 : s ≤ 2 * lim30) :
    -(2^61) ≤ m * s ∧ m * s ≤ 2^61 := by
  have u : m * s ≤ m * (2 * lim30) := Int.mul_le_mul_of_nonneg_left hs2 hm0
  have l : m * (-(2 * lim30)) ≤ m * s := Int.mul_le_mul_of_nonneg_left hs1 hm0
  rw [Int.mul_neg] at l
  simp only [lim30] at *
  omega

/-- A strided index `m * (iv + c0) + c1` (AGORA-1198: a row-major column,
`y * w + x` with `y` the counter) is below the length the guard read. The
guard tests the counter's first value `lo`, the bound `B`, `c0` and the
stride `m` within `[-2^30, 2^30)`, `m ≥ 0`, `c1` within `[-2^62, 2^62)`,
the first index `m * (lo + c0) + c1 ≥ 0` and the last one
`m * (B - 1 + c0) + c1 < len`; with `m ≥ 0` the index grows with the
counter, so every one the copy forms lies between them. The loop computes
the index with its own wrapping adds and multiplies in its own order;
`BitVec 64` is a commutative ring, so that value is this one. -/
theorem stride_index_below_length (lo B c0 m c1 iv len : BitVec 64)
    (hlo : -lim30 ≤ lo.toInt ∧ lo.toInt < lim30)
    (hB : -lim30 ≤ B.toInt ∧ B.toInt < lim30)
    (hc0 : -lim30 ≤ c0.toInt ∧ c0.toInt < lim30)
    (hm : 0 ≤ m.toInt ∧ m.toInt < lim30)
    (hc1 : -lim ≤ c1.toInt ∧ c1.toInt < lim)
    (g1 : 0 ≤ (m * (lo + c0) + c1).toInt)
    (g2 : (m * (B - 1#64 + c0) + c1).toInt < len.toInt)
    (h1 : lo.toInt ≤ iv.toInt) (h2 : iv.toInt < B.toInt) :
    (m * (iv + c0) + c1).toNat < len.toNat := by
  have one : (1#64 : BitVec 64).toInt = 1 := by decide
  -- the sums, as integers
  have elo : (lo + c0).toInt = lo.toInt + c0.toInt :=
    toInt_add_exact _ _ (by simp only [lim30] at *; omega) (by simp only [lim30] at *; omega)
  have eiv : (iv + c0).toInt = iv.toInt + c0.toInt :=
    toInt_add_exact _ _ (by simp only [lim30] at *; omega) (by simp only [lim30] at *; omega)
  have eb1 : (B - 1#64).toInt = B.toInt - 1 :=
    by rw [toInt_sub_exact _ _ (by simp only [lim30] at *; omega) (by simp only [lim30] at *; omega), one]
  have ebc : (B - 1#64 + c0).toInt = B.toInt - 1 + c0.toInt := by
    rw [toInt_add_exact _ _ (by rw [eb1]; simp only [lim30] at *; omega) (by rw [eb1]; simp only [lim30] at *; omega), eb1]
  -- the products
  have plo := prod_bounds m.toInt (lo.toInt + c0.toInt) hm.1 hm.2 (by omega) (by omega)
  have piv := prod_bounds m.toInt (iv.toInt + c0.toInt) hm.1 hm.2 (by omega) (by omega)
  have pb := prod_bounds m.toInt (B.toInt - 1 + c0.toInt) hm.1 hm.2 (by omega) (by omega)
  have mlo : (m * (lo + c0)).toInt = m.toInt * (lo.toInt + c0.toInt) := by
    rw [toInt_mul_exact _ _ (by rw [elo]; omega) (by rw [elo]; omega), elo]
  have miv : (m * (iv + c0)).toInt = m.toInt * (iv.toInt + c0.toInt) := by
    rw [toInt_mul_exact _ _ (by rw [eiv]; omega) (by rw [eiv]; omega), eiv]
  have mb : (m * (B - 1#64 + c0)).toInt = m.toInt * (B.toInt - 1 + c0.toInt) := by
    rw [toInt_mul_exact _ _ (by rw [ebc]; omega) (by rw [ebc]; omega), ebc]
  have flo : (m * (lo + c0) + c1).toInt = m.toInt * (lo.toInt + c0.toInt) + c1.toInt := by
    rw [toInt_add_exact _ _ (by rw [mlo]; simp only [lim] at *; omega) (by rw [mlo]; simp only [lim] at *; omega), mlo]
  have fiv : (m * (iv + c0) + c1).toInt = m.toInt * (iv.toInt + c0.toInt) + c1.toInt := by
    rw [toInt_add_exact _ _ (by rw [miv]; simp only [lim] at *; omega) (by rw [miv]; simp only [lim] at *; omega), miv]
  have fb : (m * (B - 1#64 + c0) + c1).toInt = m.toInt * (B.toInt - 1 + c0.toInt) + c1.toInt := by
    rw [toInt_add_exact _ _ (by rw [mb]; simp only [lim] at *; omega) (by rw [mb]; simp only [lim] at *; omega), mb]
  -- monotone in the counter
  have up : m.toInt * (iv.toInt + c0.toInt) ≤ m.toInt * (B.toInt - 1 + c0.toInt) :=
    Int.mul_le_mul_of_nonneg_left (by omega) hm.1
  have dn : m.toInt * (lo.toInt + c0.toInt) ≤ m.toInt * (iv.toInt + c0.toInt) :=
    Int.mul_le_mul_of_nonneg_left (by omega) hm.1
  rw [flo] at g1; rw [fb] at g2
  have i0 : 0 ≤ (m * (iv + c0) + c1).toInt := by rw [fiv]; omega
  have il : (m * (iv + c0) + c1).toInt < len.toInt := by rw [fiv]; omega
  have := (m * (iv + c0) + c1).isLt; have := len.isLt
  simp only [BitVec.toInt_eq_toNat_cond] at i0 il
  by_cases a : 2 * (m * (iv + c0) + c1).toNat < 2 ^ 64 <;>
    by_cases b : 2 * len.toNat < 2 ^ 64 <;>
    simp only [a, b, ite_true, ite_false] at i0 il <;> omega

end D.RangeVersion
