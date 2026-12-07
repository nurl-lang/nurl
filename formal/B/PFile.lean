module

public import B.Vec

@[expose] public section

/-!
# B19: the positional I/O loops of `PFile` (`stdlib/std/pfile.nu`)

`pfile_read_at f dst off` reads into a slice through its raw data pointer,
`nurl_pread ( fd ) p + got  n - got  off + got`, until `n` bytes are in or
the file ends (an answer of 0), and fails on an answer below 0. A short
read before the end is retried. `pfile_read_vec_into f out off n` does
the same into `out`'s spare capacity. It first asks `vec_reserve` for room
for `n` more (`cap - len ≥ n` after it, B1), reads at `p + len + got`, and
then commits what came with `vec_set_len out ( len + got )`.
`pfile_read_vec_at` reads into a fresh `vec_zeroed` of `n` bytes and
truncates it to what came. `pfile_write_at f src off` writes a slice out
the same way, through `nurl_pwrite`, and fails on an answer of 0 or less.

These loops are the raw code here. What the kernel does is outside the
program, so the model takes any kernel that keeps the one promise POSIX
makes of `pread` and `pwrite`: an answer is at most the count asked for.
The kernel's answers (`ans`, a function of how far the loop has got and
what it asks for) and the bytes it delivers (`dat`) are arbitrary. A
buffer is a run of `cap` cells, `none` where nothing was ever written (the
spare capacity `vec_reserve`'s growth leaves). A store of `k` bytes at an
offset whose end passes `cap` is undefined behaviour (`none`), as a store
outside a live block is in B1. Proven, for every such kernel:

* `rdLoop_ok`: the read loop stores only inside `[base, base + n)`, which
  fits the buffer, so it never writes past it. It answers a count
  `got ≤ n`; every byte of `[base, base + got)` has been written and every
  other cell is unchanged;
* `readAt_ok`, `readVecAt_ok`: so `pfile_read_at`'s count is at most the
  slice's length, and `pfile_read_vec_at`'s truncation always succeeds;
* `readVecInto_ok`: after `vec_reserve`'s room, `pfile_read_vec_into`
  never writes past the capacity, and its `vec_set_len` commits a length
  within the capacity at which every cell below it holds a byte: the
  bytes that were there, then the bytes the kernel wrote. No cell that
  was never written becomes an element;
* `wrLoop_ok`: the write loop hands the kernel only ranges inside the
  slice, and stops. `__fd_write_all` (`stdlib/std/fs.nu`, behind
  `fd_write_all`) is the same loop over a whole `Vec`: it hands `write`
  `[off, n)` of the `n = vec_len` bytes at `vec_data` and fails on an
  answer of 0 or less (`fdWriteAll_ok`, the loop at base 0);
* `once_ok`: the same for the reads that call the kernel once, into a
  `Vec`'s room, then commit `base + r` with `vec_set_len`:
  `file_read_chunk` (`stdlib/std/fs.nu`, `nurl_stream_read` into a
  `vec_with_cap` of `n`), `tcp_read_chunk` and `tcp_read_into`
  (`stdlib/std/net.nu`, `nurl_tcp_read` into a `vec_with_cap` of `max`, or
  after `vec_reserve`'s room at `len`), and `udp_recv`, `udp_recv_from` and
  `__udp_recv_into_raw` (`stdlib/std/udp.nu`, into a `vec_with_cap` of
  `max`, or the whole capacity). The kernel stores only inside the room,
  and the committed length is within the capacity with every cell below
  it a byte.

The descriptor's lifetime is B3's: a `PFile` is a `Shared PFileImpl`, and
the last owner's drop closes the descriptor once (`B.rcRelease_ok`).
-/

namespace B.PF

/-- A byte buffer: cell `i`'s byte, `none` where nothing was written. -/
abbrev Buf := Nat → Option Nat

/-- The kernel's store of `k` bytes `f` at offset `off` of a buffer of `cap`
    cells: `none` (undefined behaviour) when they do not fit. -/
def put (cap : Nat) (b : Buf) (off k : Nat) (f : Nat → Nat) : Option Buf :=
  if off + k ≤ cap then some (fun i => if off ≤ i ∧ i < off + k then some (f (i - off)) else b i) else none

/-- The read loop from `got` on: `nurl_pread` asks for `n - got` bytes at
    `base + got`, and the answer `r` is the error (`r < 0`: `some none`), the
    end (`r = 0`: the count so far), or `r` bytes stored and the loop
    again. `none` is a store out of the buffer. -/
def rdLoop (cap base n : Nat) (ans : Nat → Nat → Int) (dat : Nat → Nat → Nat) (got : Nat) (b : Buf) :
    Option (Option (Nat × Buf)) :=
  if _h : got < n then
    if _hr : ans got (n - got) < 0 then some none
    else if _hz : ans got (n - got) = 0 then some (some (got, b))
    else
      match put cap b (base + got) (ans got (n - got)).toNat (dat got) with
      | none => none
      | some b' => rdLoop cap base n ans dat (got + (ans got (n - got)).toNat) b'
  else some (some (got, b))
termination_by n - got
decreasing_by omega

/-- **The read loop.** For a kernel whose every answer is at most the count
    asked for, and a buffer with room for `[base, base + n)`, the loop never
    stores out of the buffer. Its count `g` lies between where it started
    and `n`; the cells `[base + got, base + g)` all hold bytes, and every
    other cell is as it was. -/
theorem rdLoop_ok {cap base n : Nat} {ans : Nat → Nat → Int} (dat : Nat → Nat → Nat)
    (hans : ∀ g a, ans g a ≤ (a : Int)) (hcap : base + n ≤ cap) (got : Nat) (b : Buf) (hg : got ≤ n) :
    ∃ r, rdLoop cap base n ans dat got b = some r ∧ ∀ g b', r = some (g, b') →
      got ≤ g ∧ g ≤ n ∧ (∀ i, ¬(base + got ≤ i ∧ i < base + g) → b' i = b i) ∧
      (∀ i, base + got ≤ i → i < base + g → ∃ x, b' i = some x) := by
  rw [rdLoop]
  by_cases h : got < n
  · rw [dite_eq_left h]
    by_cases hr : ans got (n - got) < 0
    · rw [dite_eq_left hr]; exact ⟨none, rfl, fun g b' e => by cases e⟩
    · rw [dite_eq_right hr]
      by_cases hz : ans got (n - got) = 0
      · rw [dite_eq_left hz]
        refine ⟨some (got, b), rfl, fun g b' e => ?_⟩
        cases e
        exact ⟨Nat.le_refl _, hg, fun _ _ => rfl, fun i h1 h2 => absurd h2 (by omega)⟩
      · rw [dite_eq_right hz]
        have ha := hans got (n - got)
        generalize hk : (ans got (n - got)).toNat = k
        have hk1 : 0 < k := by omega
        have hk2 : got + k ≤ n := by omega
        have hput : put cap b (base + got) k (dat got) =
            some (fun i => if base + got ≤ i ∧ i < base + got + k then some (dat got (i - (base + got))) else b i) := by
          simp only [put]; rw [ite_eq_left (by omega)]
        rw [hput]
        dsimp only
        obtain ⟨r, e, hr2⟩ := rdLoop_ok dat hans hcap (got + k)
          (fun i => if base + got ≤ i ∧ i < base + got + k then some (dat got (i - (base + got))) else b i) hk2
        refine ⟨r, e, fun g b' e2 => ?_⟩
        obtain ⟨g1, g2, g3, g4⟩ := hr2 g b' e2
        refine ⟨by omega, g2, fun i hi => ?_, fun i h1 h2 => ?_⟩
        · rw [g3 i (by omega)]; rw [ite_eq_right (by omega)]
        · by_cases hi : i < base + got + k
          · rw [g3 i (by omega), ite_eq_left ⟨h1, hi⟩]; exact ⟨_, rfl⟩
          · exact g4 i (by omega) h2
  · rw [dite_eq_right h]
    refine ⟨some (got, b), rfl, fun g b' e => ?_⟩
    cases e
    exact ⟨Nat.le_refl _, hg, fun _ _ => rfl, fun i h1 h2 => absurd h2 (by omega)⟩
termination_by n - got

/-- `pfile_read_at f dst off` over a slice of `n` bytes: no store out of
    the slice, and the count it answers is at most `n`, every byte below it
    written. -/
theorem readAt_ok {n : Nat} {ans : Nat → Nat → Int} (dat : Nat → Nat → Nat) (hans : ∀ g a, ans g a ≤ (a : Int))
    (b : Buf) :
    ∃ r, rdLoop n 0 n ans dat 0 b = some r ∧ ∀ g b', r = some (g, b') →
      g ≤ n ∧ (∀ i, i < g → ∃ x, b' i = some x) ∧ (∀ i, g ≤ i → b' i = b i) := by
  obtain ⟨r, e, hr⟩ := rdLoop_ok (cap := n) (base := 0) (n := n) dat hans (by omega) 0 b (Nat.zero_le _)
  refine ⟨r, e, fun g b' e2 => ?_⟩
  obtain ⟨-, g2, g3, g4⟩ := hr g b' e2
  exact ⟨g2, fun i hi => g4 i (by omega) (by omega), fun i hi => g3 i (by omega)⟩

/-- `pfile_read_vec_at f off n`: the count read into the `vec_zeroed` of
    `n` bytes is at most `n`, so `vec_truncate` to it succeeds (it refuses
    only a length past the end). -/
theorem readVecAt_ok {n : Nat} {ans : Nat → Nat → Int} (dat : Nat → Nat → Nat) (hans : ∀ g a, ans g a ≤ (a : Int)) :
    ∃ r, rdLoop n 0 n ans dat 0 (fun i => if i < n then some 0 else none) = some r ∧
      ∀ g b', r = some (g, b') → g ≤ n ∧ ∀ i, i < n → ∃ x, b' i = some x := by
  obtain ⟨r, e, hr⟩ := rdLoop_ok (cap := n) (base := 0) (n := n) dat hans (by omega) 0 (fun i => if i < n then some 0 else none) (Nat.zero_le _)
  refine ⟨r, e, fun g b' e2 => ?_⟩
  obtain ⟨-, g2, g3, g4⟩ := hr g b' e2
  refine ⟨g2, fun i hi => ?_⟩
  by_cases hig : i < g
  · exact g4 i (by omega) (by omega)
  · rw [g3 i (by omega)]; exact ⟨0, by simp [hi]⟩

/-- **`pfile_read_vec_into f out off n`.** A `Vec` of `len` bytes (every
    cell below `len` a byte) with the room `vec_reserve` leaves,
    `len + n ≤ cap`: the reads never store past `cap`, and the length
    `vec_set_len` commits, `len + got`, is within `cap` (so it succeeds), with
    every cell below it a byte: the `len` that were there, unchanged, and
    the `got` the kernel wrote after them. -/
theorem readVecInto_ok {len cap n : Nat} {ans : Nat → Nat → Int} (dat : Nat → Nat → Nat)
    (hans : ∀ g a, ans g a ≤ (a : Int)) (hroom : len + n ≤ cap) (b : Buf)
    (hel : ∀ i, i < len → ∃ x, b i = some x) :
    ∃ r, rdLoop cap len n ans dat 0 b = some r ∧ ∀ g b', r = some (g, b') →
      g ≤ n ∧ len + g ≤ cap ∧ (∀ i, i < len + g → ∃ x, b' i = some x) ∧ (∀ i, i < len → b' i = b i) := by
  obtain ⟨r, e, hr⟩ := rdLoop_ok dat hans hroom 0 b (Nat.zero_le _)
  refine ⟨r, e, fun g b' e2 => ?_⟩
  obtain ⟨-, g2, g3, g4⟩ := hr g b' e2
  refine ⟨g2, by omega, fun i hi => ?_, fun i hi => g3 i (by omega)⟩
  by_cases hil : i < len
  · rw [g3 i (by omega)]; exact hel i hil
  · exact g4 i (by omega) (by omega)

/-- The write loop from `put`: `nurl_pwrite` is handed `[base + put,
    base + n)` to read (`none`: a range out of the buffer), and the answer
    `w` is the error (`w ≤ 0`) or `w` more bytes written. -/
def wrLoop (cap base n : Nat) (ans : Nat → Nat → Int) (put : Nat) : Option Bool :=
  if _h : put < n then
    if base + n ≤ cap then
      if _hw : ans put (n - put) ≤ 0 then some false
      else wrLoop cap base n ans (put + (ans put (n - put)).toNat)
    else none
  else some true
termination_by n - put
decreasing_by omega

/-- **The write loop.** Over a slice of the buffer, `[base, base + n)`,
    every range it hands the kernel lies inside the slice: it never fails
    as `none`, and it stops, by an error or with all `n` bytes written. -/
theorem wrLoop_ok {cap base n : Nat} {ans : Nat → Nat → Int} (hcap : base + n ≤ cap) (put : Nat) :
    ∃ ok, wrLoop cap base n ans put = some ok := by
  rw [wrLoop]
  by_cases h : put < n
  · rw [dite_eq_left h, ite_eq_left hcap]
    by_cases hw : ans put (n - put) ≤ 0
    · rw [dite_eq_left hw]; exact ⟨false, rfl⟩
    · rw [dite_eq_right hw]; exact wrLoop_ok hcap _
  · rw [dite_eq_right h]; exact ⟨true, rfl⟩
termination_by n - put
decreasing_by omega

/-- **`__fd_write_all`** (`stdlib/std/fs.nu`). Over a `Vec` of `n` bytes in a
    block of `cap ≥ n` cells, the loop at base 0: every range handed to
    `write` is inside the elements, and the loop stops, by an error or with
    all `n` written. -/
theorem fdWriteAll_ok {cap n : Nat} {ans : Nat → Nat → Int} (hcap : n ≤ cap) :
    ∃ ok, wrLoop cap 0 n ans 0 = some ok :=
  wrLoop_ok (by omega) 0

/-- One kernel read of at most `n` bytes at `base`, then `vec_set_len` of
    `base + r`: an answer below 0 is the error and commits nothing. -/
def once (cap base : Nat) (r : Int) (dat : Nat → Nat) (b : Buf) : Option (Option (Nat × Buf)) :=
  if r < 0 then some none else (put cap b base r.toNat dat).map fun b' => some (base + r.toNat, b')

/-- **A one-shot read.** With room for `n` at `base` (`base + n ≤ cap`),
    every cell below `base` a byte, and a kernel answer `r ≤ n`: the store
    stays inside the buffer, and the length committed is within the
    capacity with every cell below it a byte, the ones below `base`
    unchanged. -/
theorem once_ok {cap base n : Nat} {r : Int} (dat : Nat → Nat) (b : Buf) (hr : r ≤ (n : Int))
    (hroom : base + n ≤ cap) (hel : ∀ i, i < base → ∃ x, b i = some x) :
    ∃ x, once cap base r dat b = some x ∧ ∀ g b', x = some (g, b') →
      g ≤ base + n ∧ g ≤ cap ∧ (∀ i, i < g → ∃ y, b' i = some y) ∧ (∀ i, i < base → b' i = b i) := by
  unfold once
  by_cases hn : r < 0
  · rw [ite_eq_left hn]; exact ⟨none, rfl, fun g b' e => by cases e⟩
  · rw [ite_eq_right hn]
    have hput : put cap b base r.toNat dat =
        some (fun i => if base ≤ i ∧ i < base + r.toNat then some (dat (i - base)) else b i) := by
      simp only [put]; rw [ite_eq_left (by omega)]
    rw [hput]
    refine ⟨some (base + r.toNat, _), rfl, fun g b' e => ?_⟩
    simp only [Option.some.injEq, Prod.mk.injEq] at e
    obtain ⟨rfl, rfl⟩ := e
    refine ⟨by omega, by omega, fun i hi => ?_, fun i hi => by dsimp only; rw [ite_eq_right (by omega)]⟩
    dsimp only
    by_cases hb : i < base
    · rw [ite_eq_right (by omega)]; exact hel i hb
    · rw [ite_eq_left ⟨by omega, hi⟩]; exact ⟨_, rfl⟩

end B.PF
