module

public import B.PFile

@[expose] public section

/-!
# B26: TLS's socket hand-offs (`stdlib/std/tls.nu`)

`tls.nu`'s raw code hands the kernel ranges of its record buffers through
`vec_data` pointers:

* `_tls_sock_write` and `_tls_ktls_send` loop `nurl_tcp_write` /
  `nurl_ktls_send` over `[off, n)` of one buffer until all `n` bytes are
  written or the kernel answers an error. This is B19's write loop
  (`B.PF.wrLoop`) over a slice at 0;
* `_tls_sock_write2` sends `head` then `body` without joining them. While
  `off < hn` it hands `nurl_tcp_write2` the rest of `head`, `[off, hn)`,
  and all of `body`, `[0, bn)`. After that it hands `nurl_tcp_write` the
  rest of `body`, `[off - hn, bn)`;
* `__tcp_write_pair_sync` (`stdlib/std/net.nu`) is the same pair loop,
  over `p1`'s `n1` bytes then `p2`'s `n2`: while `sent < n1` it hands
  `nurl_tcp_write2` `[sent, n1)` of `p1` and all of `p2`, then `[sent -
  n1, n2)` of `p2` alone, and fails on an answer of 0 or less. Its
  callers pass a buffer and its length: `tcp_write_all` (`vec_data`,
  `vec_len`, with an empty second), `tcp_write_all2` (`head` and `body`)
  and `tcp_write_str` (the text and `nurl_str_len`).
  `__tcp_write_pair_async`, behind `tcp_write_all_async` and the fiber
  path of the two above, hands the same ranges; on an answer that says
  the socket would block it waits on the reactor and hands the same
  ranges again, and its stopping is the reactor's timeout, not modelled;
* `_tls_ktls_read_into` makes room for `max` bytes past `dst`'s `len` and
  lets `nurl_ktls_recv` store at most `max` there. For application data
  it commits `len + got` with `vec_set_len`. For a control record it
  copies the `got` bytes it stored into a fresh `Vec`
  (`bytes_extend_raw`) and commits nothing.

The kernel's answers are any numbers, assumed only to be at most the
count asked (B19's assumption). Proven:

* `sockWrite_ok`: both one-buffer loops hand the kernel only ranges of
  their buffer, and stop;
* `wr2Step_ok`, `wr2_ok`: every range `_tls_sock_write2` hands the kernel
  lies inside `head` or inside `body`, and the loop stops. The same holds
  of `__tcp_write_pair_sync` with `hn = n1`, `bn = n2`; of
  `__tcp_write_pair_async`, `wr2Step_ok` gives every range of every
  send, the waits' repeats included;
* `ktlsRead_ok`: the receive stays inside the room `vec_reserve` made. The
  committed length covers only written cells, the cells below `len` are
  unchanged, and the control-record copy reads only the `got` cells the
  receive wrote.
-/

namespace B.TLS

open B.PF

/-- **`_tls_sock_write`, `_tls_ktls_send`.** Over a buffer of `n` bytes,
    every range handed to the kernel is inside it, and the loop stops. -/
theorem sockWrite_ok {cap n : Nat} {ans : Nat → Nat → Int} (hcap : n ≤ cap) :
    ∃ ok, wrLoop cap 0 n ans 0 = some ok :=
  wrLoop_ok (by omega) 0

/-- One send of `_tls_sock_write2` at `off < hn + bn`: the head range and
    the body range it hands the kernel, as `(start, length)` within each
    buffer. -/
def wr2Step (hn bn off : Nat) : List (Bool × Nat × Nat) :=
  if off < hn then [(true, off, hn - off), (false, 0, bn)] else [(false, off - hn, hn + bn - off)]

/-- **A send of `_tls_sock_write2`.** For `off < hn + bn`, every range lies
    inside `head` (`true`, length `hn`) or `body` (`false`, length `bn`). -/
theorem wr2Step_ok {hn bn off : Nat} (h : off < hn + bn) :
    ∀ r ∈ wr2Step hn bn off, r.2.1 + r.2.2 ≤ (if r.1 then hn else bn) := by
  unfold wr2Step
  intro r hr
  split at hr
  · simp only [List.mem_cons, List.not_mem_nil, or_false] at hr
    rcases hr with rfl | rfl <;> simp <;> omega
  · simp only [List.mem_cons, List.not_mem_nil, or_false] at hr
    rcases hr with rfl
    simp only [Bool.false_eq_true, ite_false]; omega

/-- `_tls_sock_write2`'s loop from `off`: the ranges handed to the kernel
    (`none` if one leaves its buffer), then `true` once all `hn + bn` bytes
    are written, `false` at an error answer. -/
def wr2 (hn bn : Nat) (ans : Nat → Int) (off : Nat) : Option Bool :=
  if _h : off < hn + bn then
    if ∀ r ∈ wr2Step hn bn off, r.2.1 + r.2.2 ≤ (if r.1 then hn else bn) then
      if _hw : ans off ≤ 0 then some false else wr2 hn bn ans (off + (ans off).toNat)
    else none
  else some true
termination_by hn + bn - off
decreasing_by omega

/-- **`_tls_sock_write2`.** For any answers, no range leaves its buffer, and
    the loop stops. -/
theorem wr2_ok (hn bn : Nat) (ans : Nat → Int) (off : Nat) : ∃ ok, wr2 hn bn ans off = some ok := by
  rw [wr2]
  by_cases h : off < hn + bn
  · rw [dite_eq_left h, ite_eq_left (wr2Step_ok h)]
    by_cases hw : ans off ≤ 0
    · rw [dite_eq_left hw]; exact ⟨false, rfl⟩
    · rw [dite_eq_right hw]; exact wr2_ok hn bn ans _
  · rw [dite_eq_right h]; exact ⟨true, rfl⟩
termination_by hn + bn - off
decreasing_by omega

/-- **`_tls_ktls_read_into`.** After `vec_reserve [u] dst max`
    (`len + max ≤ cap`), with every element below `len` a byte and the
    kernel storing `got ≤ max`: the store stays in the room. Where the record
    is application data, the length committed covers only written cells,
    with those below `len` unchanged. Where it is a control record, the
    copy's `got` cells at `len` are all written. -/
theorem ktlsRead_ok {cap len max : Nat} {got : Int} (dat : Nat → Nat) (b : Buf)
    (hr : got ≤ (max : Int)) (hroom : len + max ≤ cap) (hel : ∀ i, i < len → ∃ x, b i = some x) :
    ∃ x, once cap len got dat b = some x ∧ ∀ g b', x = some (g, b') →
      g ≤ len + max ∧ g ≤ cap ∧ (∀ i, i < g → ∃ y, b' i = some y) ∧
        (∀ i, i < len → b' i = b i) ∧ (∀ i, len ≤ i → i < len + got.toNat → ∃ y, b' i = some y) := by
  obtain ⟨x, hx, hall⟩ := once_ok dat b hr hroom hel
  refine ⟨x, hx, fun g b' e => ?_⟩
  obtain ⟨h1, h2, h3, h4⟩ := hall g b' e
  refine ⟨h1, h2, h3, h4, fun i _ hi => h3 i ?_⟩
  unfold once at hx
  by_cases hn : got < 0
  · rw [ite_eq_left hn] at hx
    simp only [Option.some.injEq] at hx
    subst hx; cases e
  · rw [ite_eq_right hn] at hx
    cases hp : put cap b len got.toNat dat with
    | none => rw [hp] at hx; cases hx
    | some b2 =>
      rw [hp] at hx
      simp only [Option.map_some, Option.some.injEq] at hx
      subst hx
      simp only [Option.some.injEq, Prod.mk.injEq] at e
      omega

end B.TLS
