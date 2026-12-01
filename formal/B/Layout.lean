module

@[expose] public section

/-!
# B12: where a payload sits, and the alignment its accesses claim (AGORA-1066)

B1–B9 model a block's contents as abstract cells: a `Vec`'s elements, an
`rcbox`'s count and value, an `Arc`'s two counts and value. Those models
have no addresses, so they say nothing about two facts the machine depends
on, and the library got both wrong for a value aligned above 8:

* **where the value is.** `rcbox_ptr`, `arc_ptr` and `rc_ptr` added a
  fixed 8, 16 or 24 to the block. LLVM puts the `value` field of
  `{ i64 × h ; T }` at the header's size rounded up to `T`'s alignment.
  That is the fixed offset only while the alignment is at most 8, 16 or 8
  respectively (`payloadOff_small`), and something else above that
  (`payloadOff_fixed_wrong`). The library now adds the field's own
  offset (`( mem_offset_of [( RcBox T )] value )`, LLVM's layout of the
  block), which is `payloadOff` by definition.
* **what an access may assume.** Every NURL storage place is aligned to
  16: an allocator block, a `Vec`'s buffer, the runtime's scratch. An
  access to a type aligned to 32 or 64 (one holding a v256 or a v512) that
  claims that alignment licenses an aligned vector move, which faults on a
  block ≡ 16 mod 32. nurlc now writes `align 16` on every such access
  (`__wide_align_at`, `__al16`). An access to a type aligned to at most
  16 keeps its natural alignment. `claim` is that rule.

Alignments are powers of two, written `2 ^ k`. The theorems show that
every address the library reaches meets what its access claims, on any
16-aligned block:

* the value behind an `h`-word header (`payload_aligned`);
* the elements of a buffer whose stride is the type's size, a multiple of
  its alignment as LLVM lays sizes out (`elem_aligned`);
* a field of such a value at its own aligned offset, so a whole value's
  claim covers its fields' (`field_aligned`).

The packed `Vec` layout keeps its elements 24 bytes into a block. That meets
the claim exactly when the alignment is at most 8 (`packed_aligned`,
`packed_misaligned`), which is the condition `mem_align_at_most [A] 8`
checks at compile time.
-/

namespace B.Layout

/-- `n` rounded up to a multiple of `a`: where LLVM puts a field of
    alignment `a` that follows `n` bytes. -/
def roundUp (n a : Nat) : Nat := (n + a - 1) / a * a

/-- The offset of the `value` field of `{ i64 × h ; T }`, `T` aligned to
    `2 ^ k`: `RcBox` (`h = 1`), `ArcImpl` (`h = 2`), `RcImpl` (`h = 3`). -/
def payloadOff (h k : Nat) : Nat := roundUp (8 * h) (2 ^ k)

/-- The alignment an access of a type aligned to `2 ^ k` claims: its own
    up to 16, and 16 above that. -/
def claim (k : Nat) : Nat := 2 ^ (min k 4)

theorem roundUp_dvd (n a : Nat) : a ∣ roundUp n a := Nat.dvd_mul_left a _

/-- A multiple of `a` is not moved. -/
theorem roundUp_of_dvd (n a : Nat) (ha : 0 < a) (hd : a ∣ n) : roundUp n a = n := by
  obtain ⟨q, rfl⟩ := hd
  unfold roundUp
  have : (a * q + a - 1) / a = q := by
    rw [Nat.div_eq_iff ha]
    constructor
    · have := Nat.mul_comm a q; omega
    · have := Nat.mul_comm a q; omega
  rw [this, Nat.mul_comm]

/-- Past a nonzero `n` no larger than `a`, the next multiple of `a` is `a`. -/
theorem roundUp_of_le (n a : Nat) (hn : 0 < n) (hle : n ≤ a) : roundUp n a = a := by
  unfold roundUp
  have : (n + a - 1) / a = 1 := by
    rw [Nat.div_eq_iff (by omega)]
    omega
  rw [this, Nat.one_mul]

theorem claim_dvd_pow (k : Nat) : claim k ∣ 2 ^ k :=
  Nat.pow_dvd_pow 2 (Nat.min_le_left k 4)

theorem claim_dvd_16 (k : Nat) : claim k ∣ 16 := by
  have : (16 : Nat) = 2 ^ 4 := rfl
  rw [this]; exact Nat.pow_dvd_pow 2 (Nat.min_le_right k 4)

/-- A field's claim divides its struct's when the field is aligned no
    more strictly than the struct (`kf ≤ ks`, as a struct's alignment is
    its strictest field's). -/
theorem claim_mono {kf ks : Nat} (h : kf ≤ ks) : claim kf ∣ claim ks :=
  Nat.pow_dvd_pow 2 (by omega : min kf 4 ≤ min ks 4)

/-- For a value aligned to at most 8, the payload sits right after the
    header: the fixed `8 * h` the library used to add is its offset. -/
theorem payloadOff_small (h k : Nat) (hk : k ≤ 3) : payloadOff h k = 8 * h := by
  unfold payloadOff
  apply roundUp_of_dvd _ _ (Nat.two_pow_pos k)
  have : 2 ^ k ∣ 2 ^ 3 := Nat.pow_dvd_pow 2 hk
  exact Nat.dvd_trans this (Nat.dvd_mul_right 8 h)

/-- For a value aligned above its header's size, the payload starts at its
    alignment, not after the header: the fixed `8 * h` read the padding. -/
theorem payloadOff_fixed_wrong (h k : Nat) (hh : 0 < h) (hk : 8 * h < 2 ^ k) :
    payloadOff h k = 2 ^ k ∧ payloadOff h k ≠ 8 * h := by
  have : payloadOff h k = 2 ^ k := roundUp_of_le (8 * h) (2 ^ k) (by omega) (by omega)
  exact ⟨this, by omega⟩

/-- `rcbox_ptr`'s old `+ 8` against a value holding a v128, a v256 or a
    v512 (aligned to 16, 32, 64): the value is at 16, 32, 64. -/
theorem rcbox_fixed_offsets :
    payloadOff 1 4 = 16 ∧ payloadOff 1 5 = 32 ∧ payloadOff 1 6 = 64 := by
  refine ⟨?_, ?_, ?_⟩ <;> decide

/-- The value behind an `h`-word header in a 16-aligned block is at an
    address its access's claim divides. -/
theorem payload_aligned (base h k : Nat) (hb : 16 ∣ base) :
    claim k ∣ base + payloadOff h k :=
  Nat.dvd_add (Nat.dvd_trans (claim_dvd_16 k) hb)
    (Nat.dvd_trans (claim_dvd_pow k) (roundUp_dvd _ _))

/-- Element `i` of a 16-aligned buffer of a type aligned to `2 ^ k` whose
    size `sz` is a multiple of that alignment. -/
theorem elem_aligned (base i sz k : Nat) (hb : 16 ∣ base) (hs : 2 ^ k ∣ sz) :
    claim k ∣ base + i * sz :=
  Nat.dvd_add (Nat.dvd_trans (claim_dvd_16 k) hb)
    (Nat.dvd_trans (claim_dvd_pow k) (Nat.dvd_mul_left_of_dvd hs i))

/-- A field aligned to `2 ^ kf`, at an offset that is a multiple of that,
    inside a value aligned to `2 ^ ks ≥ 2 ^ kf` whose address meets the
    value's claim: the field's address meets the field's own claim. So the
    `align 16` written on a whole value's access covers every field
    access into it at its natural alignment. -/
theorem field_aligned (addr off kf ks : Nat) (hle : kf ≤ ks)
    (ha : claim ks ∣ addr) (ho : 2 ^ kf ∣ off) : claim kf ∣ addr + off :=
  Nat.dvd_add (Nat.dvd_trans (claim_mono hle) ha) (Nat.dvd_trans (claim_dvd_pow kf) ho)

/-- The packed layout: element `i` at `24 + i * sz` into a 16-aligned
    block meets its claim when the type is aligned to at most 8. -/
theorem packed_aligned (base i sz k : Nat) (hb : 16 ∣ base) (hs : 2 ^ k ∣ sz) (hk : k ≤ 3) :
    claim k ∣ base + 24 + i * sz := by
  have h8 : claim k ∣ 8 := by
    have : claim k = 2 ^ k := by unfold claim; rw [Nat.min_eq_left (by omega)]
    rw [this]; exact Nat.pow_dvd_pow 2 hk
  have h24 : claim k ∣ 24 := Nat.dvd_trans h8 ⟨3, rfl⟩
  exact Nat.dvd_add (Nat.dvd_add (Nat.dvd_trans (claim_dvd_16 k) hb) h24)
    (Nat.dvd_trans (claim_dvd_pow k) (Nat.dvd_mul_left_of_dvd hs i))

/-- …and does not for a type aligned to 16 or more: the first element of a
    packed buffer at a 16-aligned block is 8 bytes off its claim. So the
    packed routines take only such types (`mem_align_at_most [A] 8`). -/
theorem packed_misaligned (base k : Nat) (hb : 16 ∣ base) (hk : 4 ≤ k) :
    ¬ claim k ∣ base + 24 := by
  have hc : claim k = 16 := by unfold claim; rw [Nat.min_eq_right hk]
  rw [hc]
  intro h
  have : 16 ∣ 24 := (Nat.dvd_add_iff_right hb).mpr h
  exact absurd this (by decide)

end B.Layout
