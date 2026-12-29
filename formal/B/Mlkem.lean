module

@[expose] public section

/-!
# B24: ML-KEM's raw indexing (`stdlib/std/mlkem.nu`)

ML-KEM's raw code indexes polynomials of 256 coefficients and byte
strings through `vec_data` pointers, with bounds fixed by FIPS 203's
shapes rather than checked per access:

* `__mlkem_ztab` builds the transform's table, 1152 `i16`s from
  `vec_zeroed`. It copies the 128 zetas to `[0, 128)`. Then, for eight
  steps `st` of sixteen lanes `l` (`o = 16 st + l`), it writes the forward
  layers at `128 + o`, `256 + o`, `384 + o` from zetas `16 + b8`,
  `32 + b4`, `64 + b2`, and the inverse layers at `512 + o`, `640 + o`,
  `768 + o` from zetas `127 - b2`, `63 - b4`, `31 - b8`. The base
  multiplication's lanes `896 + 4 i` and `896 + 4 i + 2`, `i < 64`, come
  from zeta `64 + i`;
* `__rej_uniform` reads three bytes at `pos` while `pos + 3 ≤ blen` and
  stores coefficient `c` at `off + c` only while `c < 256`;
* `__cbd` reads `64 η` bytes and writes 256 coefficients: for `η = 2`,
  bytes `4 i … 4 i + 3` and coefficients `8 i + j` (`i < 32`, `j < 8`);
  for `η = 3`, bytes `3 i … 3 i + 2` and coefficients `4 i + j`
  (`i < 64`, `j < 4`);
* `__enc_poly` / `__dec_poly`: 32 groups `g` of eight coefficients
  `off + 8 g + c` and `d` bytes `base + d g + b`, for the `d` of
  `_mlkem_byte_encode`. `_mlkem_byte_encode` makes room for `32 d` bytes, takes
  them into the length, and writes them. For a `d` no parameter set has,
  it gives the bytes back before it panics.

Proven:

* `ztab_ok`, `ztabBm_ok`: every store of `__mlkem_ztab` is inside its
  1152 cells, each layer's inside its own 128, and every zeta read is
  below 128. No two lanes of a layer share a cell (`ztab_inj`);
* `rej_ok`: `__rej_uniform`'s reads are below `blen` and its stores below
  `off + 256`;
* `cbd2_ok`, `cbd3_ok`: `__cbd` reads below `64 η` and writes below
  `off + 256`, and its stores reach every coefficient (`cbd2_onto`,
  `cbd3_onto`);
* `encPoly_ok`, `encPoly_cover`: the group stores lie in
  `[base, base + 32 d)` and reach every byte of it, so `_mlkem_byte_encode`'s
  new length exposes only written bytes. Its coefficient reads lie below
  `off + 256`. `decPoly_ok`: the decoder reads only `[srcoff, srcoff + 32 d)`;
* `byteEncode_ok`: after `_mlkem_byte_encode`, `out` has `base + 32 d` bytes, every
  one past `base` written, or, where it panics, its `base` bytes as before.

The arithmetic (the NTT, the samplers' distributions, compression) is
not modelled.
-/

namespace B.MLK

/-- `__mlkem_ztab`'s blocks for lane `l` of step `st`. -/
def b8 (st l : Nat) : Nat := 2 * st + l / 8
def b4 (st l : Nat) : Nat :=
  4 * st + (if l / 4 = 0 then 0 else if l / 4 = 1 then 2 else if l / 4 = 2 then 1 else 3)
def b2 (st l : Nat) : Nat := 8 * st + (l / 2) / 2 + 4 * ((l / 2) % 2)

/-- **`__mlkem_ztab`'s layers.** For `st < 8`, `l < 16`: each of the six
    stores is inside its layer's 128 cells (all below 1152), and each zeta
    read, including the inverse layers' subtractions, is in `[0, 128)`. -/
theorem ztab_ok {st l : Nat} (hs : st < 8) (hl : l < 16) :
    let o := 16 * st + l
    o < 128 ∧ 128 + o < 256 ∧ 256 + o < 384 ∧ 384 + o < 512 ∧ 512 + o < 640 ∧
      640 + o < 768 ∧ 768 + o < 896 ∧
      16 + b8 st l < 32 ∧ 32 + b4 st l < 64 ∧ 64 + b2 st l < 128 ∧
      b2 st l ≤ 127 ∧ 64 ≤ 127 - b2 st l ∧ b4 st l ≤ 63 ∧ 32 ≤ 63 - b4 st l ∧
      b8 st l ≤ 31 ∧ 16 ≤ 31 - b8 st l := by
  intro o
  unfold b8 b4 b2
  have : l / 4 < 4 := by omega
  split <;> (try split) <;> (try split) <;> omega

/-- **No two lanes of a layer share a cell.** -/
theorem ztab_inj {s1 l1 s2 l2 : Nat} (hl1 : l1 < 16) (hl2 : l2 < 16)
    (h : 16 * s1 + l1 = 16 * s2 + l2) : s1 = s2 ∧ l1 = l2 := by omega

/-- **The base multiplication's lanes.** For `i < 64`: both stores are
    inside `[896, 1152)`, distinct across `i`, and the zeta `64 + i` is
    below 128. -/
theorem ztabBm_ok {i : Nat} (h : i < 64) :
    896 ≤ 896 + 4 * i ∧ 896 + 4 * i + 2 < 1152 ∧ 64 + i < 128 ∧
      ∀ j, j < 64 → 896 + 4 * i + 2 ≠ 896 + 4 * j := by
  refine ⟨by omega, by omega, by omega, fun j _ => by omega⟩

/-- **`__rej_uniform`.** A round runs only while `pos + 3 ≤ blen` and reads
    `pos`, `pos + 1`, `pos + 2`. A store happens only while `c < 256`, at
    `off + c`. -/
theorem rej_ok {pos blen c off : Nat} (hp : pos + 3 ≤ blen) (hc : c < 256) :
    pos + 2 < blen ∧ off + c < off + 256 := by omega

/-- **`__cbd`, `η = 2`.** Bytes `4 i + k < 128`, coefficients `8 i + j < 256`. -/
theorem cbd2_ok {i j k : Nat} (hi : i < 32) (hj : j < 8) (hk : k < 4) :
    4 * i + k < 64 * 2 ∧ 8 * i + j < 256 := by omega

/-- Every coefficient of the 256 is written for `η = 2`. -/
theorem cbd2_onto {n : Nat} (h : n < 256) : ∃ i j, i < 32 ∧ j < 8 ∧ 8 * i + j = n :=
  ⟨n / 8, n % 8, by omega, by omega, by omega⟩

/-- **`__cbd`, `η = 3`.** Bytes `3 i + k < 192`, coefficients `4 i + j < 256`. -/
theorem cbd3_ok {i j k : Nat} (hi : i < 64) (hj : j < 4) (hk : k < 3) :
    3 * i + k < 64 * 3 ∧ 4 * i + j < 256 := by omega

/-- Every coefficient of the 256 is written for `η = 3`. -/
theorem cbd3_onto {n : Nat} (h : n < 256) : ∃ i j, i < 64 ∧ j < 4 ∧ 4 * i + j = n :=
  ⟨n / 4, n % 4, by omega, by omega, by omega⟩

/-- FIPS 203's `d`s, the ones `_mlkem_byte_encode` dispatches on. -/
def okD (d : Nat) : Prop := d = 1 ∨ d = 4 ∨ d = 5 ∨ d = 10 ∨ d = 11 ∨ d = 12

instance (d : Nat) : Decidable (okD d) := by unfold okD; infer_instance

/-- **`__enc_poly`'s stores and reads.** Group `g < 32`, byte `b < d`, lane
    `c < 8`: the store is inside `[base, base + 32 d)` and the read below
    `off + 256`. -/
theorem encPoly_ok {d g b c base off : Nat} (hg : g < 32) (hb : b < d) (hc : c < 8) :
    base ≤ base + d * g + b ∧ base + d * g + b < base + 32 * d ∧ off + 8 * g + c < off + 256 := by
  refine ⟨by omega, ?_, by omega⟩
  have : d * g + b < d * (g + 1) := by rw [Nat.mul_succ]; omega
  have : d * (g + 1) ≤ d * 32 := Nat.mul_le_mul_left d (by omega)
  rw [Nat.mul_comm 32 d]; omega

/-- **`__enc_poly` writes every byte it commits.** Every `k < 32 d` is
    `d g + b` for a group `g < 32` and a byte `b < d`. -/
theorem encPoly_cover {d k : Nat} (hd : 0 < d) (hk : k < 32 * d) :
    ∃ g b, g < 32 ∧ b < d ∧ d * g + b = k := by
  refine ⟨k / d, k % d, ?_, Nat.mod_lt _ hd, Nat.div_add_mod k d⟩
  exact (Nat.div_lt_iff_lt_mul hd).2 (by omega)

/-- **`__dec_poly`'s reads.** Inside `[srcoff, srcoff + 32 d)`. -/
theorem decPoly_ok {d g b srcoff : Nat} (hg : g < 32) (hb : b < d) :
    srcoff + d * g + b < srcoff + 32 * d := by
  have := (encPoly_ok (base := srcoff) (off := 0) (c := 0) hg hb (by omega)).2.1
  exact this

/-- `_mlkem_byte_encode` on a `Vec` of `base` bytes, every one written: its new
    length, and which cells below it hold a byte. `none` where it panics,
    with the length `base` it hands back first. -/
def byteEncode (d base : Nat) (written : Nat → Prop) : Nat × (Nat → Prop) :=
  if okD d then (base + 32 * d, fun k => written k ∨ (base ≤ k ∧ k < base + 32 * d))
  else (base, written)

/-- **`_mlkem_byte_encode`.** From a `Vec` whose `base` elements are written, the
    result's length covers only written cells, with a good `d` (appending
    `32 d`) or a panicking one (unchanged). -/
theorem byteEncode_ok {d base : Nat} {written : Nat → Prop} (hw : ∀ k, k < base → written k) :
    let r := byteEncode d base written
    (∀ k, k < r.1 → r.2 k) ∧ (okD d → r.1 = base + 32 * d) ∧ (¬ okD d → r.1 = base) := by
  intro r
  by_cases h : okD d
  · have e : r = (base + 32 * d, fun k => written k ∨ (base ≤ k ∧ k < base + 32 * d)) := by
      unfold r byteEncode; rw [ite_eq_left h]
    rw [e]
    refine ⟨fun k hk => ?_, fun _ => rfl, fun hn => absurd h hn⟩
    by_cases hb : k < base
    · exact Or.inl (hw k hb)
    · exact Or.inr ⟨by omega, hk⟩
  · have e : r = (base, written) := by unfold r byteEncode; rw [ite_eq_right h]
    rw [e]
    exact ⟨hw, fun hp => absurd hp h, fun _ => rfl⟩

end B.MLK
