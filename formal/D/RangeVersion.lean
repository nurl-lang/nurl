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

end D.RangeVersion
