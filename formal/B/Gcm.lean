module

public import B.ChaCha

@[expose] public section

/-!
# B23: AES-GCM's raw ranges (`stdlib/std/aes_gcm.nu`)

`__gcm_core` runs one CTR pass and the tag over raw memory: `n` bytes
from `inp` to `op` (`op` may be `inp`), with a scratch `scr` of
`__gcm_scratch = 368` bytes. Its regions:

* the software path: the cipher's words `[0, 64)`, the counter blocks
  `[64, 128)`, the keystream `[128, 192)`, `E_K(J0)` `[192, 208)`, the tag
  `[208, 224)` and the GHASH state and length block `[224, 256)`. It
  zeroes `[0, 256)` first;
* the hardware path: the tag `[208, 224)` and the tail's keystream
  `[224, 352)`, of which the wide kernels use the 32-byte pad `[224, 256)`;
* the nonce the in-place callers build, `[352, 364)`.

The scratch sits at `__gcm_scr_at n = (n + 31) & -16`, B22's `scratchAt`:
in `aes_gcm_seal`'s and `aes_gcm_open`'s output past its `n` bytes, and in
`aes_gcm_seal_in`'s and `aes_gcm_open_in`'s buffer past its `len` after a
`vec_reserve` of `scratchAt len - len + 368`. The software CTR pass XORs
the first `min n 48` bytes with keystream bytes `16 + j` (the first batch's
slot 0 is `J0`, which masks the tag), then 64 bytes a batch, `min (n - off) 64`
of them, with keystream bytes `j`.

Proven:

* `sw_layout`, `hw_layout`: the software path's and the hardware path's
  regions each fit the 368 bytes without overlap. Neither reaches the
  nonce, so the software path's zeroing of `[0, 256)` and the hardware
  path's keystream leave the nonce the caller built in place;
* `first_ok`, `batches_ok`: every byte the software CTR pass reads or
  writes is below `n`, and every keystream index is inside the 64-byte
  keystream;
* `seal_ok`, `open_ok`: `aes_gcm_seal` appends the tag from the scratch
  within capacity, so the buffer does not move under the pointer it
  copies from, and it writes apart from where it reads. `aes_gcm_open`'s
  tag lies inside its output's capacity;
* `sealIn_ok`, `openIn_ok`: in place, the scratch fits the room and
  overlaps neither the AAD nor the data nor the tag under check, and the
  tag's append moves nothing;
* `counter_ok`, `counter_tight`: under GCM's cap of `2^36 - 32` bytes, the
  counters the data uses, `2 … ⌈n / 16⌉ + 1`, stay below `2^32` and never
  wrap to `J0`'s 1, whose block masks the tag. One byte more and they would.

What AES and GHASH compute is not modelled.
-/

namespace B.GCM

open B.SHA B.CC

/-- The scratch's regions. -/
def cipherW : Rg := ⟨0, 64⟩
def ctrB : Rg := ⟨64, 64⟩
def ksB : Rg := ⟨128, 64⟩
def ej0 : Rg := ⟨192, 16⟩
def tagG : Rg := ⟨208, 16⟩
def ghashS : Rg := ⟨224, 32⟩
def hwKs : Rg := ⟨224, 128⟩
def nonceR : Rg := ⟨352, 12⟩

/-- **The software path's scratch.** It fits `__gcm_scratch`, no two regions
    overlap, and the zeroed `[0, 256)` misses the nonce. -/
theorem sw_layout :
    Layout 368 [cipherW, ctrB, ksB, ej0, tagG, ghashS, nonceR] ∧ Rg.disj ⟨0, 256⟩ nonceR := by
  decide

/-- **The hardware path's scratch.** The tag, the tail keystream (the wide
    kernels' pad inside it) and the nonce. -/
theorem hw_layout : Layout 368 [tagG, hwKs, nonceR] ∧ (⟨224, 32⟩ : Rg).off + 32 ≤ hwKs.off + hwKs.len := by
  decide

/-- **The first batch.** `j < min n 48` reads `inp[j]`, writes `op[j]`, and
    reads keystream byte `16 + j`, inside the 64-byte keystream. -/
theorem first_ok {n j : Nat} (h : j < (if n < 48 then n else 48)) : j < n ∧ 16 + j < 64 := by
  split at h <;> omega

/-- The software CTR pass's later batches from `off`: each covers
    `min (n - off) 64` bytes at `off` while `off < n`. -/
def batches (off n : Nat) : List Rg :=
  if off < n then ⟨off, if n - off < 64 then n - off else 64⟩ :: batches (off + 64) n else []
termination_by n - off
decreasing_by omega

/-- **The later batches.** Every byte is below `n`, and every keystream
    index `j < min (n - off) 64` is inside the 64-byte keystream. -/
theorem batches_ok (off n : Nat) : ∀ r ∈ batches off n, r.fits n ∧ r.len ≤ 64 := by
  induction off using batches.induct n with
  | case1 off h ih =>
    rw [batches, ite_eq_left h]
    intro r hr
    simp only [List.mem_cons] at hr
    rcases hr with rfl | hr
    · simp only [Rg.fits]; split <;> omega
    · exact ih r hr
  | case2 off h =>
    rw [batches, ite_eq_right h]
    intro r hr; cases hr

/-- **`aes_gcm_seal`.** The output has capacity `scratchAt n + 368` and
    length `n`. Its scratch fits apart from `[0, n)`. The tag's append, a
    `vec_reserve` of 16, finds the room (no move), and writes `[n, n + 16)`
    apart from the tag it reads at `scratchAt n + 208`. -/
theorem seal_ok (n : Nat) :
    (⟨scratchAt n, 368⟩ : Rg).fits (scratchAt n + 368) ∧ Rg.disj ⟨0, n⟩ ⟨scratchAt n, 368⟩ ∧
      n + 16 ≤ scratchAt n + 368 ∧ Rg.disj ⟨n, 16⟩ ⟨scratchAt n + tagG.off, tagG.len⟩ := by
  have := scratchAt_ok n
  simp only [Rg.fits, Rg.disj, tagG]; omega

/-- **`aes_gcm_open`.** For `total ≥ 16`, the ciphertext's `ctlen = total - 16`
    bytes and the tag after them lie inside `ct_tag`, and the run's tag lies
    inside its output's capacity `scratchAt ctlen + 368`. -/
theorem open_ok {total : Nat} (h : 16 ≤ total) :
    (⟨0, total - 16⟩ : Rg).fits total ∧ (⟨total - 16, 16⟩ : Rg).fits total ∧
      (⟨scratchAt (total - 16) + tagG.off, tagG.len⟩ : Rg).fits (scratchAt (total - 16) + 368) := by
  simp only [Rg.fits, tagG]; omega

/-- The room `vec_reserve [u] buf (scratchAt len - len + 368)` makes. -/
def room (len cap : Nat) : Prop := len + (scratchAt len - len + 368) ≤ cap

/-- **`aes_gcm_seal_in`.** Past its test (`0 ≤ aad_at ≤ data_at ≤ len`): the
    AAD, the data and the scratch fit the room, and the scratch overlaps
    neither. The tag's append finds its room, so the buffer does not move,
    and it writes apart from where it reads. -/
theorem sealIn_ok {len cap aad dat : Nat} (hr : room len cap) (h1 : aad ≤ dat) (h2 : dat ≤ len) :
    (⟨aad, dat - aad⟩ : Rg).fits cap ∧ (⟨dat, len - dat⟩ : Rg).fits cap ∧
      (⟨scratchAt len, 368⟩ : Rg).fits cap ∧
      Rg.disj ⟨aad, dat - aad⟩ ⟨scratchAt len, 368⟩ ∧ Rg.disj ⟨dat, len - dat⟩ ⟨scratchAt len, 368⟩ ∧
      len + 16 ≤ cap ∧ Rg.disj ⟨len, 16⟩ ⟨scratchAt len + tagG.off, tagG.len⟩ := by
  have hs := scratchAt_ok len
  unfold room at hr
  generalize scratchAt len = w at hs hr ⊢
  rw [← Nat.add_assoc, Nat.add_sub_cancel' (by omega)] at hr
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> (try simp only [Rg.fits, Rg.disj, tagG]) <;> omega

/-- **`aes_gcm_open_in`.** Past its test (B22's `openIn_guard`: `0 ≤ aad_at ≤ data_at`,
    `data_at + 16 ≤ end ≤ len`), with `n = end - data_at - 16`: the ciphertext
    and the tag compared after it lie inside the buffer's length, apart from
    each other and from the scratch, which fits the room. -/
theorem openIn_ok {len cap aad dat e : Nat} (hr : room len cap) (h1 : aad ≤ dat)
    (h2 : dat + 16 ≤ e) (h3 : e ≤ len) :
    (⟨dat, e - dat - 16⟩ : Rg).fits len ∧ (⟨dat + (e - dat - 16), 16⟩ : Rg).fits len ∧
      Rg.disj ⟨dat, e - dat - 16⟩ ⟨dat + (e - dat - 16), 16⟩ ∧
      (⟨scratchAt len, 368⟩ : Rg).fits cap ∧ Rg.disj ⟨aad, e - aad⟩ ⟨scratchAt len, 368⟩ := by
  have hs := scratchAt_ok len
  unfold room at hr
  generalize scratchAt len = w at hs hr ⊢
  rw [← Nat.add_assoc, Nat.add_sub_cancel' (by omega)] at hr
  simp only [Rg.fits, Rg.disj]
  omega

/-- **GCM's cap.** For `n ≤ 2^36 - 32` the data's blocks run on counters
    `2 … ⌈n / 16⌉ + 1`, all below `2^32` (`__ctr_fill` keeps 32 bits): none
    wraps to 1, `J0`, the block that masks the tag. -/
theorem counter_ok {n : Nat} (h : n ≤ 68719476704) : (n + 15) / 16 + 1 < 2 ^ 32 := by
  omega

/-- One byte more and the last counter would be `2^32`, which wraps. -/
theorem counter_tight : (68719476705 + 15) / 16 + 1 = 2 ^ 32 := by decide

end B.GCM
