module

@[expose] public section

/-!
# B21: the byte regions of SHA-256's workspace (`stdlib/std/hash_sha256.nu`)

A `Sha256Impl` keeps everything in one `Vec u32` of 144 words (576
bytes), and the raw code reaches its parts by pointer arithmetic on
`vec_data`:

| bytes        | words        | what                                   |
|--------------|--------------|----------------------------------------|
| `[  0,  32)` | `[  0,   8)` | the chaining state (`sp`)              |
| `[ 32,  64)` | `[  8,  16)` | a snapshot's copy of the state (`snap`)|
| `[ 64, 320)` | `[ 16,  80)` | the message schedule (`mp`)            |
| `[320, 448)` | `[ 80, 112)` | the partial block, 128 bytes (`blk`)   |
| `[448, 576)` | `[112, 144)` | a snapshot's partial block (`sblk`)    |

A prepared HMAC key (`hmac_sha256_key`) asks for 244 words (976 bytes)
and puts its midstates (`[576, 640)`), the inner digest (`_hmac_end_to`'s
`ib`, `[640, 672)`), HKDF's `T(i)` (`[672, 704)`) and an HkdfLabel's head
(`[704, 976)`) after the stream's. `hmac_sha256_pure` uses a block of its
own of 120 words: state `[0, 32)`, schedule `[32, 288)`, block
`[288, 416)` and the outer pad block `[416, 480)`.

The partial block holds `blen < 64` bytes between calls. Proven:

* `stream_layout`, `hmacKey_layout`, `hmacPure_layout`: each region
  fits its block, and no two overlap;
* `absorb_ok`: `__sha256_absorb` copies into the partial block only
  inside `[0, 64)` of it, a top-up first, then the tail after the full
  blocks it hashes straight from the caller's bytes. It leaves
  `blen' = (blen + n) % 64 < 64`. `absorbByte_ok`: `__sha256_absorb_byte`
  stores at an index below 64 and keeps the invariant;
* `finish_ok`: `__sha256_finish_to`'s padding (the `0x80` byte, the zeros
  and the 8-byte length) is stored below its `end ≤ 128`, inside the
  128-byte room of the block. The length never covers the `0x80` byte,
  and the second compression reads `[64, 128)` only where `end = 128`.
  The same holds over `sblk` (`snapshot_ok`): `sha256_snapshot` copies
  `blen < 64` bytes to `sblk`, and the finish there stays inside
  `[448, 576)`;
* `macIn_range`: `hmac_sha256_mac_in`'s test refuses every `at` for
  which `[at, at + 32)` is not inside `out`, and so the MAC is stored only
  in range.

What the compression function computes (FIPS 180-4) is not modelled. It
reads and writes only the state, the schedule and the 64 bytes of block
it is given, which `__sha256_transform`'s signature fixes.
-/

namespace B.SHA

/-- A byte region of a block: `[off, off + len)`. -/
structure Rg where
  off : Nat
  len : Nat
deriving DecidableEq

/-- It fits a block of `cap` bytes. -/
def Rg.fits (r : Rg) (cap : Nat) : Prop := r.off + r.len ≤ cap

/-- Two regions share no byte. -/
def Rg.disj (a b : Rg) : Prop := a.off + a.len ≤ b.off ∨ b.off + b.len ≤ a.off

instance (r : Rg) (cap : Nat) : Decidable (r.fits cap) := by unfold Rg.fits; infer_instance
instance (a b : Rg) : Decidable (a.disj b) := by unfold Rg.disj; infer_instance

/-- A layout of a block of `cap` bytes: every region fits, no two overlap. -/
def Layout (cap : Nat) (rs : List Rg) : Prop := (∀ r ∈ rs, r.fits cap) ∧ rs.Pairwise Rg.disj

instance (cap : Nat) (rs : List Rg) : Decidable (Layout cap rs) := by unfold Layout; infer_instance

def state : Rg := ⟨0, 32⟩
def snapS : Rg := ⟨32, 32⟩
def sched : Rg := ⟨64, 256⟩
def blk : Rg := ⟨320, 128⟩
def sblk : Rg := ⟨448, 128⟩

/-- **The stream's 144 words.** -/
theorem stream_layout : Layout 576 [state, snapS, sched, blk, sblk] := by decide

/-- **A prepared HMAC key's 244 words**: the stream's regions, then the two
    midstates, the inner digest, `T(i)` and the label head. -/
theorem hmacKey_layout :
    Layout 976 [state, snapS, sched, blk, sblk, ⟨576, 64⟩, ⟨640, 32⟩, ⟨672, 32⟩, ⟨704, 272⟩] := by
  decide

/-- **`hmac_sha256_pure`'s 120 words.** -/
theorem hmacPure_layout : Layout 480 [⟨0, 32⟩, ⟨32, 256⟩, ⟨288, 128⟩, ⟨416, 64⟩] := by decide

/-- An HkdfLabel's head, up to 259 bytes, fits its region. -/
theorem label_fits : (⟨704, 259⟩ : Rg).fits 976 := by decide

/-- `__sha256_absorb` with `hv = blen` bytes waiting and `n` new ones:
    the copies into the partial block (relative to `blk`) and the new
    `blen`. A top-up of `take` bytes at `hv` (a full one is hashed), then
    `nfull` blocks hashed from the caller's bytes, then the tail stashed at
    0 where `off < n`. -/
def absorb (hv n : Nat) : List Rg × Nat :=
  if n = 0 then ([], hv) else
  let need := 64 - hv
  let take := if n < need then n else need
  let top : List Rg := if hv > 0 then [⟨hv, take⟩] else []
  let off := if hv > 0 then take else 0
  let blen1 := if hv > 0 then (if take = need then 0 else hv + take) else hv
  let nfull := (n - off) / 64
  let off2 := off + nfull * 64
  if off2 < n then (top ++ [⟨0, n - off2⟩], n - off2) else (top, blen1)

/-- **`__sha256_absorb`.** From `blen < 64`: every copy lands inside the
    first 64 bytes of the partial block, and the new `blen` is
    `(blen + n) % 64`, below 64. -/
theorem absorb_ok {hv n : Nat} (h : hv < 64) :
    (∀ r ∈ (absorb hv n).1, r.fits 64) ∧ (absorb hv n).2 = (hv + n) % 64 ∧
      (absorb hv n).2 < 64 := by
  unfold absorb
  by_cases hn : n = 0
  · subst hn; simp [Nat.mod_eq_of_lt h, h]
  · rw [ite_eq_right hn]
    dsimp only
    by_cases hh : hv > 0 <;> by_cases hlt : n < 64 - hv <;>
      simp only [hh, hlt, ite_true, ite_false] <;>
      (repeat' split) <;>
      refine ⟨?_, by omega, by omega⟩ <;>
      intro r hr <;>
      simp only [List.mem_append, List.mem_cons, List.not_mem_nil, or_false, List.nil_append]
        at hr <;>
      first
      | (rcases hr with rfl | rfl <;> simp only [Rg.fits] <;> omega)
      | (subst hr; simp only [Rg.fits]; omega)

/-- **`__sha256_absorb_byte`.** From `blen < 64`: the byte is stored at
    index `blen`, inside the first 64 bytes of the block, and the new
    `blen` (0 after the block is hashed at 64, else one more) is
    `(blen + 1) % 64`, below 64. -/
theorem absorbByte_ok {hv : Nat} (h : hv < 64) :
    (⟨hv, 1⟩ : Rg).fits 64 ∧ (if hv = 63 then 0 else hv + 1) < 64 ∧
      (if hv = 63 then 0 else hv + 1) = (hv + 1) % 64 := by
  simp only [Rg.fits]
  split <;> omega

/-- `__sha256_finish_to`'s end of the padded message in the block: one
    block when the `0x80` byte and the 8-byte length fit after `blen`
    bytes, two otherwise. -/
def padEnd (blen : Nat) : Nat := if blen + 1 ≤ 56 then 64 else 128

/-- **`__sha256_finish_to`.** From `blen < 64`: the `0x80` byte at `blen`,
    the zeros over `[blen + 1, end - 8)` and the length over
    `[end - 8, end)` are all below `end ≤ 128`, the room of the block. The
    length starts after the `0x80` byte. `end` is one or two whole blocks,
    and the second compression's `[64, 128)` is inside the room. -/
theorem finish_ok {blen : Nat} (h : blen < 64) :
    padEnd blen ≤ 128 ∧ blen < padEnd blen - 8 ∧ blen + 1 ≤ padEnd blen - 8 ∧
      (padEnd blen = 64 ∨ padEnd blen = 128) ∧ (⟨0, padEnd blen⟩ : Rg).fits 128 := by
  unfold padEnd
  simp only [Rg.fits]
  split <;> omega

/-- **`sha256_snapshot`.** The state's copy fits `snap`, the `blen < 64`
    bytes copied to `sblk` fit it, and the finish over `sblk` stores only
    inside `[448, 576)`, past every region the stream itself reads. -/
theorem snapshot_ok {blen : Nat} (h : blen < 64) :
    (⟨32, 32⟩ : Rg).fits 64 ∧ (⟨448, blen⟩ : Rg).off + blen ≤ sblk.off + sblk.len ∧
      sblk.off + padEnd blen ≤ 576 ∧
      ∀ r ∈ [state, sched, blk], Rg.disj ⟨448, padEnd blen⟩ r := by
  have hf := finish_ok h
  refine ⟨by decide, by simp [sblk]; omega, by simp [sblk]; omega, ?_⟩
  intro r hr
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hr
  rcases hr with rfl | rfl | rfl <;> simp only [Rg.disj, state, sched, blk] <;> omega

/-- **`hmac_sha256_mac_in`'s range test.** `at < 0 ∨ at > len - 32` is
    false exactly for an `at` with `[at, at + 32)` inside `out` (`len` its
    length), and the test cannot wrap: it subtracts from `len`, never adds
    to `at`. -/
theorem macIn_range (a len : Int) :
    ¬ (a < 0 ∨ a > len - 32) ↔ (0 ≤ a ∧ a + 32 ≤ len) := by
  omega

end B.SHA
