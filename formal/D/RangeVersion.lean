module

@[expose] public section

/-!
# The guard of a loop versioned by its range checks (AGORA-1182)

nurlc gives an innermost `~ <` loop whose Vec accesses index the counter
plus an offset fixed for the loop a second copy, entered when a guard ahead
of the loop holds, in which each such access reads or writes a scalar
element in place, with no check (`__rv_direct`, when the loop makes no
call but its accesses, so no length changes in it), and any other is
preceded by `llvm.assume(icmp ult idx, len)`, `len` the Vec's length read
by the guard (compiler/nurlc.nu, `__rv_loop`). Either one claims
`idx < len`: an element read past the end, or an assumption that is false,
is undefined behaviour, so this file proves the claim true, in the arithmetic LLVM runs: 64-bit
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

/-- Every index the copy forms is below the length the guard read: what the
copy's unchecked access, or the `llvm.assume` ahead of it, claims holds. -/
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

/-- `m · x` with both within `2^30` lies within `2^60`. -/
theorem prod_bounds_abs (m x : Int) (hm : -lim30 ≤ m ∧ m < lim30) (hx : -lim30 ≤ x ∧ x < lim30) :
    -(2^61) ≤ m * x ∧ m * x ≤ 2^61 := by
  have l30 : lim30 = 1073741824 := rfl
  have hx1 := hx.1; have hx2 := hx.2; have hm1 := hm.1; have hm2 := hm.2
  rw [l30] at hx1 hx2 hm1 hm2
  rcases Int.le_total 0 m with h | h
  · exact prod_bounds m x h hm.2 (by rw [l30]; omega) (by rw [l30]; omega)
  · have u : m * 1073741824 ≤ m * x := Int.mul_le_mul_of_nonpos_left h (by omega)
    have l : m * x ≤ m * (-1073741824) := Int.mul_le_mul_of_nonpos_left h (by omega)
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

/-! ## Ranges (AGORA-1267)

An index that is not the counter plus an offset may still have a range the
guard computes ahead of the loop: two words `lo ≤ x ≤ hi` (`InR`) that hold
at every read of `x` in the body. A number or an invariant is its own range;
a counter's is `[its least first value, its greatest bound - 1]`
(`iv_counter`); a sum's, difference's or product's is computed from its
operands' (`iv_add`, `iv_sub`, `iv_mul`), with each end a sum or difference
reads checked within `[-2^62, 2^62)` and each factor and end of a product
within `[-2^30, 2^30)`, so no end the guard computes wraps, nor does the
value the loop computes. An index whose range has `lo ≥ 0` and
`hi < len` (signed) is below `len` (`iv_index_below_length`): the copy's
unchecked access, or its `llvm.assume(icmp ult idx, len)`, is sound. -/

/-- `x` lies in `[lo, hi]`, words read as signed. -/
def InR (lo hi x : BitVec 64) : Prop := lo.toInt ≤ x.toInt ∧ x.toInt ≤ hi.toInt

/-- What `__rv_inrange` checks: `x` within `[-2^62, 2^62)`. -/
def InLim (x : BitVec 64) : Prop := -lim ≤ x.toInt ∧ x.toInt < lim

/-- What `__rv_inrange30` checks: `x` within `[-2^30, 2^30)`. -/
def InLim30 (x : BitVec 64) : Prop := -lim30 ≤ x.toInt ∧ x.toInt < lim30

/-- A number, or a value fixed for the loop, is its own range. -/
theorem iv_point (x : BitVec 64) : InR x x x := ⟨Int.le_refl _, Int.le_refl _⟩

/-- **A sum's range** is the sums of the ends, which do not wrap. -/
theorem iv_add (alo ahi blo bhi a b : BitVec 64)
    (h1 : InLim alo) (h2 : InLim ahi) (h3 : InLim blo) (h4 : InLim bhi)
    (ha : InR alo ahi a) (hb : InR blo bhi b) :
    InR (alo + blo) (ahi + bhi) (a + b) := by
  simp only [InLim, InR, lim] at *
  rw [toInt_add_exact _ _ (by omega) (by omega), toInt_add_exact _ _ (by omega) (by omega),
    toInt_add_exact _ _ (by omega) (by omega)]
  omega

/-- **A difference's range**: the least minus the greatest, the greatest
minus the least. -/
theorem iv_sub (alo ahi blo bhi a b : BitVec 64)
    (h1 : InLim alo) (h2 : InLim ahi) (h3 : InLim blo) (h4 : InLim bhi)
    (ha : InR alo ahi a) (hb : InR blo bhi b) :
    InR (alo - bhi) (ahi - blo) (a - b) := by
  simp only [InLim, InR, lim] at *
  rw [toInt_sub_exact _ _ (by omega) (by omega), toInt_sub_exact _ _ (by omega) (by omega),
    toInt_sub_exact _ _ (by omega) (by omega)]
  omega

/-- A product of a factor and a value, each within `2^30`, as integers. -/
theorem mul30 (m x : BitVec 64) (hm : InLim30 m) (hx : InLim30 x) :
    (m * x).toInt = m.toInt * x.toInt := by
  simp only [InLim30] at hm hx
  have := prod_bounds_abs m.toInt x.toInt hm hx
  exact toInt_mul_exact _ _ (by omega) (by omega)

/-- **A product's range**, by a factor `m ≥ 0` fixed for the loop: the ends
times `m`. -/
theorem iv_mul (m lo hi x : BitVec 64) (hm : InLim30 m) (hm0 : 0 ≤ m.toInt)
    (hlo : InLim30 lo) (hhi : InLim30 hi) (hx : InR lo hi x) :
    InR (m * lo) (m * hi) (m * x) := by
  have hx30 : InLim30 x := by simp only [InLim30, InR] at *; omega
  rw [InR, mul30 _ _ hm hlo, mul30 _ _ hm hhi, mul30 _ _ hm hx30]
  exact ⟨Int.mul_le_mul_of_nonneg_left hx.1 hm0, Int.mul_le_mul_of_nonneg_left hx.2 hm0⟩

/-- **A counter's range.** In the body of a `~ <` loop the counter `i` is at
least its first value (`step_keeps_start`) and below the bound `B` it is
checked against; with every first value at least `slo` and every bound at
most `bhi`, which the guard checks within `[-2^62, 2^62)`, `i` lies in
`[slo, bhi - 1]`. -/
theorem iv_counter (slo bhi B i : BitVec 64) (hb : InLim bhi)
    (h1 : slo.toInt ≤ i.toInt) (h2 : i.toInt < B.toInt) (h3 : B.toInt ≤ bhi.toInt) :
    InR slo (bhi - 1#64) i := by
  have one : (1#64 : BitVec 64).toInt = 1 := by decide
  simp only [InLim, InR, lim] at *
  rw [toInt_sub_exact _ _ (by rw [one]; omega) (by rw [one]; omega), one]
  omega

/-- ... and of a `~ <=` loop's, checked `i ≤ B`: `[slo, bhi]`. -/
theorem iv_counter_le (slo bhi B i : BitVec 64)
    (h1 : slo.toInt ≤ i.toInt) (h2 : i.toInt ≤ B.toInt) (h3 : B.toInt ≤ bhi.toInt) :
    InR slo bhi i := ⟨h1, by omega⟩

/-- **An index whose range the guard checks is below the length**: `lo ≥ 0`
and `hi < len` (both signed). -/
theorem iv_index_below_length (lo hi x len : BitVec 64) (hx : InR lo hi x)
    (g1 : 0 ≤ lo.toInt) (g2 : hi.toInt < len.toInt) : x.toNat < len.toNat := by
  have i0 : 0 ≤ x.toInt := Int.le_trans g1 hx.1
  have il : x.toInt < len.toInt := Int.lt_of_le_of_lt hx.2 g2
  have := x.isLt; have := len.isLt
  simp only [BitVec.toInt_eq_toNat_cond] at i0 il
  by_cases a : 2 * x.toNat < 2 ^ 64 <;> by_cases b : 2 * len.toNat < 2 ^ 64 <;>
    simp only [a, b, ite_true, ite_false] at i0 il <;> omega

/-! ## Facts (AGORA-1267)

What the branches on the way to an access say narrows an index's range:
`? & >= dx 0 < dx W { … }` reaches its body only with `dx` in `[0, W - 1]`.
A branch on a signed compare with a fixed value is a fact (`fact_slt`,
`fact_sgt`); a fact on a sum or difference with a fixed value is one on its
other operand (`fact_add`, `fact_sub`, `fact_rsub`, which hold in the words'
ring whatever wraps); a range meets its facts (`iv_meet`, the guard's
`select`s). A remainder by a number `k > 0` lies in `[-(k - 1), k - 1]`
whatever is divided (`iv_srem`). -/

/-- The greater of two words read as signed: the guard's `select (icmp sgt a b) a b`. -/
def smax (a b : BitVec 64) : BitVec 64 := if b.toInt < a.toInt then a else b
/-- The lesser: `select (icmp slt a b) a b`. -/
def smin (a b : BitVec 64) : BitVec 64 := if a.toInt < b.toInt then a else b

/-- **A fact narrows a range**: `x ∈ [lo, hi]` and `fl ≤ x ≤ fh` (what the
branches on the way say) give `x ∈ [max lo fl, min hi fh]`. -/
theorem iv_meet (lo hi fl fh x : BitVec 64) (hx : InR lo hi x)
    (h1 : fl.toInt ≤ x.toInt) (h2 : x.toInt ≤ fh.toInt) :
    InR (smax lo fl) (smin hi fh) x := by
  simp only [InR, smax, smin] at *
  constructor
  · split <;> omega
  · split <;> omega

/-- `a < b` (signed), `b` within `2^62`: `a ≤ b - 1`. -/
theorem fact_slt (a b : BitVec 64) (hb : InLim b) (h : a.toInt < b.toInt) :
    a.toInt ≤ (b - 1#64).toInt := by
  have one : (1#64 : BitVec 64).toInt = 1 := by decide
  simp only [InLim, lim] at hb
  rw [toInt_sub_exact _ _ (by rw [one]; omega) (by rw [one]; omega), one]; omega

/-- `a > b` (signed), `b` within `2^62`: `b + 1 ≤ a`. -/
theorem fact_sgt (a b : BitVec 64) (hb : InLim b) (h : b.toInt < a.toInt) :
    (b + 1#64).toInt ≤ a.toInt := by
  have one : (1#64 : BitVec 64).toInt = 1 := by decide
  simp only [InLim, lim] at hb
  rw [toInt_add_exact _ _ (by rw [one]; omega) (by rw [one]; omega), one]; omega

/-- **A fact on a sum is one on its operand**: `a + c ∈ [L, H]` gives
`a ∈ [L - c, H - c]` (`a` is `(a + c) - c` in the words' ring). -/
theorem fact_add (a c L H : BitVec 64) (hL : InLim L) (hH : InLim H) (hc : InLim c)
    (h : InR L H (a + c)) : InR (L - c) (H - c) a := by
  have e : a = (a + c) - c := by bv_omega
  rw [e]
  exact iv_sub L H c c (a + c) c hL hH hc hc h (iv_point c)

/-- ... `a - c ∈ [L, H]` gives `a ∈ [L + c, H + c]`. -/
theorem fact_sub (a c L H : BitVec 64) (hL : InLim L) (hH : InLim H) (hc : InLim c)
    (h : InR L H (a - c)) : InR (L + c) (H + c) a := by
  have e : a = (a - c) + c := by bv_omega
  rw [e]
  exact iv_add L H c c (a - c) c hL hH hc hc h (iv_point c)

/-- ... `c - a ∈ [L, H]` gives `a ∈ [c - H, c - L]`. -/
theorem fact_rsub (a c L H : BitVec 64) (hL : InLim L) (hH : InLim H) (hc : InLim c)
    (h : InR L H (c - a)) : InR (c - H) (c - L) a := by
  have e : a = c - (c - a) := by bv_omega
  rw [e]
  exact iv_sub c c L H c (c - a) hc hc hL hH (iv_point c) h

/-- **A remainder's range**: `x % k` (LLVM's `srem`, the sign of `x`) with
`0 < k` lies in `[-(k - 1), k - 1]`. -/
theorem iv_srem (x k : BitVec 64) (hk : 0 < k.toInt) :
    -(k.toInt - 1) ≤ (x.srem k).toInt ∧ (x.srem k).toInt ≤ k.toInt - 1 := by
  rw [BitVec.toInt_srem]
  have a := Int.tmod_lt_of_pos x.toInt hk
  have b := Int.lt_tmod_of_pos x.toInt hk
  omega

/-! ## Ranges a loop keeps (AGORA-1267)

A slot the loop stores more than once may still stay in a range: an index
that steps and wraps, `i + 40` and then `i - L` when `i ≥ L`, is in
`[0, L - 1]` at the top of every round if it is there at the first. nurlc
reads one round of the body with the slot in that range where the body
starts (`__rv_ind`): a store gives the stored value's range (`iv_add`,
`iv_sub`), a branch on a compare narrows it on each way out (`iv_meet`),
ways that meet take the hull (`iv_hull`); every way back to the head
within the range makes the range one each round keeps (`iv_inductive`). -/

/-- **Where two ways meet**: a value in either range lies in their hull. -/
theorem iv_hull (lo1 hi1 lo2 hi2 x : BitVec 64) (h : InR lo1 hi1 x ∨ InR lo2 hi2 x) :
    InR (smin lo1 lo2) (smax hi1 hi2) x := by
  simp only [InR, smin, smax] at *
  rcases h with h | h <;> constructor <;> split <;> omega

/-- **A range each round keeps** holds at every round: the slot's value at
the top of round `n`, `f n`, is in `[lo, hi]` at the first round and every
round that starts there ends there. -/
theorem iv_inductive (lo hi : BitVec 64) (f : Nat → BitVec 64) (h0 : InR lo hi (f 0))
    (hs : ∀ n, InR lo hi (f n) → InR lo hi (f (n + 1))) : ∀ n, InR lo hi (f n) := by
  intro n
  induction n with
  | zero => exact h0
  | succ n ih => exact hs n ih

/-! ## A value that comes in by one of several ways (AGORA-1276)

A `phi` is the value of the way control came in by. nurlc gives each way
the range of its incoming value under the facts on the way into its block
(`iv_meet`), and takes the hull of the ways' ranges (`iv_hull`, folded one
way at a time, as the guard's `select`s fold them). A way whose range holds
no value — `lo > hi`, as `? < x 0 …` gives the way `x < 0` when `x ≥ 0` —
cannot be the one taken: the guard puts the empty `[2^63 - 1, -2^63]` in
its place (`wayLo`, `wayHi`), which every hull leaves as it is, and
`iv_way` shows a way that was taken keeps its range. A wrapped index,
`? < x 0 + x W ? >= x W - x W x`, so lies in `[0, W - 1]` for any `x` in
`[-W, 2W - 1]`. -/

/-- The guard's low end for one way: its range's, or `2^63 - 1` when the
range is empty. -/
def wayLo (lo hi : BitVec 64) : BitVec 64 :=
  if lo.toInt ≤ hi.toInt then lo else BitVec.ofInt 64 (2 ^ 63 - 1)

/-- The guard's high end for one way: its range's, or `-2^63` when the
range is empty. -/
def wayHi (lo hi : BitVec 64) : BitVec 64 :=
  if lo.toInt ≤ hi.toInt then hi else BitVec.ofInt 64 (-2 ^ 63)

/-- **A way taken keeps its range**: a value in `[lo, hi]` makes the range
non-empty, so the guard's ends for that way are `lo` and `hi`. -/
theorem iv_way (lo hi x : BitVec 64) (h : InR lo hi x) :
    InR (wayLo lo hi) (wayHi lo hi) x := by
  have hle : lo.toInt ≤ hi.toInt := Int.le_trans h.1 h.2
  simp only [wayLo, wayHi, hle, ite_true]
  exact h

end D.RangeVersion
