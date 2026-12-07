module

public import B.Sha256

@[expose] public section

/-!
# B22: ChaCha20-Poly1305's raw ranges (`stdlib/std/chacha20poly1305.nu`)

The AEAD's raw code runs over byte ranges of the caller's `Vec`s through
pointers from `vec_data`:

* `chacha20_xor_range` checks `[doff, doff + n)` against the input
  (`doff < 0 ∨ n < 0 ∨ n > len - doff` refuses), and its output has
  `scratchAt n + 128` bytes of capacity (`__xor_out`). The keystream
  scratch `ks` is the 128 bytes at `scratchAt n`, and
  `scratchAt n = (n + 31) & -16` is at least `n + 16`. The scalar path uses
  64 bytes at the same place.
* `__chacha20_xor_ptr` XORs `[0, n)` from `dp` to `op`: the wide passes,
  then two blocks a pass while `off + 128 ≤ n`, then one block a pass
  while `off < n`, a whole one only when 64 bytes are left and otherwise
  byte by byte below `n`.
* `chacha20poly1305_seal_in` and `chacha20poly1305_open_in` work on one
  buffer of `len` bytes. Its argument test fixes `0 ≤ aad_at ≤ data_at ≤ len`
  (for open, `data_at + 16 ≤ end ≤ len` too). `vec_reserve` makes room for
  `scratchAt len + 1728` bytes, and the 1728 bytes at `scratchAt len`
  hold, in order, the keystream scratch (128), the one-time key block (64),
  the nonce (12), the tag (16) and Poly1305's scratch `st` (1504). The
  tag is appended from `scr + 208` with `bytes_extend_raw_cc`.
* Poly1305's `st`: the accumulator's three words, four tables of 288
  bytes from `st + 32` (`__pv_put_set`, read by `__pv_mulset`), and the
  forty words of powers `r^1 … r^8` at `st + 1184` (`__poly_wide_key`).

Proven:

* `scratchAt_ok`: `scratchAt n` is 16-aligned and in `[n + 16, n + 31]`;
* `xorRange_guard`, `xorRange_ok`: the range test passes exactly the
  ranges inside the input, and the scratch fits the output's capacity
  without overlapping `[0, n)`;
* `pairLoop_ok`, `tailLoop_ok`: every access of the two-block and the
  one-block passes lies below `n`;
* `ws_layout`, `st_layout`, `putSet_ok`, `powIdx_ok`: the workspace's and
  `st`'s regions fit and do not overlap. Every store of `__pv_put_set`
  lies inside its 288-byte table, and every index into the powers is
  below 40;
* `sealIn_ok`, `openIn_ok`: in the buffer, the AAD, the data, the tag
  being checked and the workspace fit the room `vec_reserve` made, and the
  workspace overlaps none of them. The tag's append moves nothing: its
  `vec_reserve` of 16 finds the room, so the pointer it copies from stays
  valid, and the 16 bytes it writes at `len` are not the 16 it reads;
* `counter_ok`: under seal's length limit the block counter, from 1, stays
  below `2^32`. It never wraps to 0, the one-time key's block.

What ChaCha20 and Poly1305 compute (RFC 8439) is not modelled.
-/

namespace B.CC

open B.SHA

/-- `__xor_scratch_at`: `(n + 31) & -16`, `n + 31` with its low four bits
    cleared. -/
def scratchAt (n : Nat) : Nat := (n + 31) - (n + 31) % 16

/-- **`__xor_scratch_at`.** 16-aligned, at least 16 past `n`, at most 31. -/
theorem scratchAt_ok (n : Nat) :
    scratchAt n % 16 = 0 ∧ n + 16 ≤ scratchAt n ∧ scratchAt n ≤ n + 31 := by
  unfold scratchAt; omega

/-- **`chacha20_xor_range`'s test.** `doff < 0 ∨ n < 0 ∨ n > len - doff` is
    false exactly for a range inside the input. It subtracts, so it cannot
    wrap. -/
theorem xorRange_guard (doff n len : Int) :
    ¬ (doff < 0 ∨ n < 0 ∨ n > len - doff) ↔ (0 ≤ doff ∧ 0 ≤ n ∧ doff + n ≤ len) := by
  omega

/-- **`chacha20_xor_range`'s output.** `__xor_out n 128` has capacity
    `scratchAt n + 128` and length `n`. The 128 bytes of scratch at
    `scratchAt n` fit it and overlap `[0, n)` nowhere; so do the 64 the
    scalar path's `__xor_out n 64` gives it. -/
theorem xorRange_ok (n : Nat) :
    (⟨scratchAt n, 128⟩ : Rg).fits (scratchAt n + 128) ∧
      Rg.disj ⟨0, n⟩ ⟨scratchAt n, 128⟩ ∧
      (⟨scratchAt n, 64⟩ : Rg).fits (scratchAt n + 64) ∧ Rg.disj ⟨0, n⟩ ⟨scratchAt n, 64⟩ ∧
      n ≤ scratchAt n + 128 := by
  have := scratchAt_ok n
  simp only [Rg.fits, Rg.disj]; omega

/-- `__chacha20_xor_ptr`'s two-block passes from `off`: each reads and writes
    `[off, off + 128)` of `dp` and `op` while `off + 128 ≤ n`. -/
def pairLoop (off n : Nat) : List Rg :=
  if off + 128 ≤ n then ⟨off, 128⟩ :: pairLoop (off + 128) n else []
termination_by n - off
decreasing_by omega

/-- The one-block passes from `off`: a whole block where 64 bytes are left,
    else the `n - off` bytes of the byte loop. -/
def tailLoop (off n : Nat) : List Rg :=
  if off < n then ⟨off, if 64 ≤ n - off then 64 else n - off⟩ :: tailLoop (off + 64) n else []
termination_by n - off
decreasing_by omega

/-- **The two-block passes.** Every access is below `n`. -/
theorem pairLoop_ok (off n : Nat) : ∀ r ∈ pairLoop off n, r.fits n := by
  induction off using pairLoop.induct n with
  | case1 off h ih =>
    rw [pairLoop, ite_eq_left h]
    intro r hr
    simp only [List.mem_cons] at hr
    rcases hr with rfl | hr
    · simp only [Rg.fits]; omega
    · exact ih r hr
  | case2 off h =>
    rw [pairLoop, ite_eq_right h]
    intro r hr; cases hr

/-- **The one-block passes.** Every access is below `n`: a whole block only
    where 64 bytes are left. -/
theorem tailLoop_ok (off n : Nat) : ∀ r ∈ tailLoop off n, r.fits n := by
  induction off using tailLoop.induct n with
  | case1 off h ih =>
    rw [tailLoop, ite_eq_left h]
    intro r hr
    simp only [List.mem_cons] at hr
    rcases hr with rfl | hr
    · simp only [Rg.fits]; split <;> omega
    · exact ih r hr
  | case2 off h =>
    rw [tailLoop, ite_eq_right h]
    intro r hr; cases hr

/-- The workspace's regions, relative to `scr`: the keystream scratch, the
    one-time key block, the nonce, the tag and Poly1305's `st`. -/
def ks : Rg := ⟨0, 128⟩
def kpR : Rg := ⟨128, 64⟩
def npR : Rg := ⟨192, 12⟩
def tagR : Rg := ⟨208, 16⟩
def stR : Rg := ⟨224, 1504⟩

/-- **The workspace's 1728 bytes (`__ccp_scratch`).** -/
theorem ws_layout : Layout 1728 [ks, kpR, npR, tagR, stR] := by decide

/-- **`st`'s 1504 bytes.** The accumulator's three words, the four tables at
    `32 + 288 k`, and the powers at 1184. -/
theorem st_layout :
    Layout 1504 [⟨0, 24⟩, ⟨32, 288⟩, ⟨320, 288⟩, ⟨608, 288⟩, ⟨896, 288⟩, ⟨1184, 320⟩] := by
  decide

/-- **`__pv_put_set`.** Limb `li < 5`'s stores, `[32 li, 32 li + 32)` and
    (for `li > 0`) `[128 + 32 li, 160 + 32 li)`, lie inside the table's 288
    bytes, which `__pv_mulset` reads at `at + 32 j` for `j < 9`. A first
    half's store never overlaps a second half's. Each reads the power
    table at `5 (e - 1) + li` for an exponent `e ∈ [1, 8]`, below 40. -/
theorem putSet_ok {li : Nat} (h : li < 5) :
    (⟨32 * li, 32⟩ : Rg).fits 288 ∧ (0 < li → (⟨128 + 32 * li, 32⟩ : Rg).fits 288) ∧
      (∀ lj, 0 < lj → lj < 5 → Rg.disj ⟨32 * li, 32⟩ ⟨128 + 32 * lj, 32⟩) ∧
      (∀ j, j < 9 → (⟨32 * j, 32⟩ : Rg).fits 288) ∧
      ∀ e, 1 ≤ e → e ≤ 8 → 5 * (e - 1) + li < 40 := by
  simp only [Rg.fits, Rg.disj]
  refine ⟨by omega, fun _ => by omega, fun lj _ _ => by omega, fun j _ => by omega, fun e _ _ => by omega⟩

/-- **`__poly_wide_key`'s powers.** The five limbs of `r^(k+1)`, `k < 8`, go
    to words `5 k … 5 k + 4` of the forty at `st + 1184`. -/
theorem powIdx_ok {k i : Nat} (hk : k < 8) (hi : i < 5) : 5 * k + i < 40 := by omega

/-- The buffer after `vec_reserve [u] buf (scratchAt len - len + 1728)`:
    room for `cap ≥ scratchAt len + 1728` bytes. -/
def room (len cap : Nat) : Prop := len + (scratchAt len - len + 1728) ≤ cap

/-- **`chacha20poly1305_seal_in`.** Past its test (`0 ≤ aad_at ≤ data_at ≤ len`):
    the AAD `[aad_at, data_at)`, the data `[data_at, len)` and the workspace
    `[at, at + 1728)` fit the room, and the workspace overlaps neither.
    Every workspace region (`scr` = `at`) fits inside it. The tag's append
    is `vec_reserve` of 16, which the room holds, so the buffer does not
    move, and its destination `[len, len + 16)` does not overlap its
    source `[at + 208, at + 224)`. -/
theorem sealIn_ok {len cap aad dat : Nat} (hr : room len cap) (h1 : aad ≤ dat) (h2 : dat ≤ len) :
    (⟨aad, dat - aad⟩ : Rg).fits cap ∧ (⟨dat, len - dat⟩ : Rg).fits cap ∧
      (⟨scratchAt len, 1728⟩ : Rg).fits cap ∧
      Rg.disj ⟨aad, dat - aad⟩ ⟨scratchAt len, 1728⟩ ∧ Rg.disj ⟨dat, len - dat⟩ ⟨scratchAt len, 1728⟩ ∧
      (∀ r ∈ [ks, kpR, npR, tagR, stR], (⟨scratchAt len + r.off, r.len⟩ : Rg).fits cap) ∧
      len + 16 ≤ cap ∧ Rg.disj ⟨len, 16⟩ ⟨scratchAt len + tagR.off, tagR.len⟩ := by
  have hs := scratchAt_ok len
  unfold room at hr
  generalize scratchAt len = w at hs hr ⊢
  rw [← Nat.add_assoc, Nat.add_sub_cancel' (by omega)] at hr
  have hws : ∀ r ∈ [ks, kpR, npR, tagR, stR], (⟨w + r.off, r.len⟩ : Rg).fits cap := by
    intro r hr'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hr'
    rcases hr' with rfl | rfl | rfl | rfl | rfl <;>
      simp only [Rg.fits, ks, kpR, npR, tagR, stR] <;> omega
  refine ⟨?_, ?_, ?_, ?_, ?_, hws, ?_, ?_⟩ <;> (try simp only [Rg.fits, Rg.disj, tagR]) <;> omega

/-- **`chacha20poly1305_open_in`'s test.** False exactly for
    `0 ≤ aad_at ≤ data_at`, `data_at + 16 ≤ end ≤ len`; it subtracts, so it
    cannot wrap. -/
theorem openIn_guard (aad dat e len : Int) :
    ¬ (aad < 0 ∨ aad > dat ∨ e < 16 ∨ e > len ∨ dat > e - 16) ↔
      (0 ≤ aad ∧ aad ≤ dat ∧ dat + 16 ≤ e ∧ e ≤ len) := by
  omega

/-- **`chacha20poly1305_open_in`.** Past its test, with `n = end - data_at - 16`:
    the ciphertext `[data_at, data_at + n)` (decrypted, or zeroed on a wrong
    tag) and the tag `[data_at + n, end)` compared byte by byte fit the
    buffer's length and overlap neither each other nor the workspace, which
    fits the room. The workspace's tag, read in the comparison, is inside
    it. -/
theorem openIn_ok {len cap aad dat e : Nat} (hr : room len cap) (h1 : aad ≤ dat)
    (h2 : dat + 16 ≤ e) (h3 : e ≤ len) :
    (⟨dat, e - dat - 16⟩ : Rg).fits len ∧ (⟨dat + (e - dat - 16), 16⟩ : Rg).fits len ∧ dat + (e - dat - 16) + 16 = e ∧
      Rg.disj ⟨dat, e - dat - 16⟩ ⟨dat + (e - dat - 16), 16⟩ ∧ (⟨scratchAt len, 1728⟩ : Rg).fits cap ∧
      Rg.disj ⟨aad, e - aad⟩ ⟨scratchAt len, 1728⟩ ∧ (⟨scratchAt len + tagR.off, tagR.len⟩ : Rg).fits cap := by
  have hs := scratchAt_ok len
  unfold room at hr
  generalize scratchAt len = w at hs hr ⊢
  rw [← Nat.add_assoc, Nat.add_sub_cancel' (by omega)] at hr
  simp only [Rg.fits, Rg.disj, tagR]
  omega

/-- **`chacha20poly1305_seal_in`'s length limit.** For `n ≤ 274877906880`
    (`2^38 - 64`) the blocks run on counters `1 … ⌈n / 64⌉`, all below
    `2^32`: the 32-bit counter word never wraps to 0, the block that made
    the one-time key. One byte more and it would. -/
theorem counter_ok {n : Nat} (h : n ≤ 274877906880) : (n + 63) / 64 < 2 ^ 32 := by
  omega

theorem counter_tight : (274877906881 + 63) / 64 = 2 ^ 32 := by decide

end B.CC
