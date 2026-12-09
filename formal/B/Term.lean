module

public import B.PFile

@[expose] public section

/-!
# B20: the terminal's foreign hand-offs (`stdlib/std/term.nu`)

`term.nu`'s raw code is four hand-offs to C through a data pointer. Each
gives the C side a buffer and a byte count:

* `term_raw_enable fd`: `saved` is a `vec_zeroed` of `sz` bytes,
  `sz = nurl_native_sizeof "struct termios" > 0`. `tcgetattr` stores a
  `struct termios` (`sz` bytes) through `vec_data saved`. `raw` is
  `vec_clone saved`, and `cfmakeraw` rewrites it in place (`sz` bytes).
  `tcsetattr` reads `sz` bytes of `raw`. The state keeps `saved`.
* `term_raw_disable st`: `tcsetattr` reads `sz` bytes of `st.saved`, but
  only when `vec_len st.saved ≥ sz`. A callee can empty a sealed struct's
  `Vec` field (agora #159), so the length is checked, not assumed.
* `__term_winsz fd idx`: `ioctl TIOCGWINSZ` stores a `struct winsize`,
  four `u16`s (8 bytes), into the caller's `i` word (8 bytes), and one
  `u16` of it is the answer.
* `__term_read_byte b`: `read 0 &b 1` stores at most one byte into the
  caller's `u` (1 byte).

What C does is outside the program, so the model takes any bytes for its
stores. It assumes only the counts the C interface promises: `tcgetattr`
and `cfmakeraw` write a `struct termios` and `nurl_native_sizeof` gives its
size, `TIOCGWINSZ` writes a `struct winsize` of 8 bytes, and `read`
answers at most the count asked. A store or a read of `k` bytes whose end
passes the buffer's `cap` cells is undefined behaviour (`none`), as in
B19, and so is a read of a cell never written. Proven, for any bytes:

* `enable_ok`: `term_raw_enable` stores and reads only inside its two
  buffers. The state it hands back keeps `sz` cells of `saved`, every one
  a byte;
* `disable_ok`: `term_raw_disable` reads only written cells inside its
  buffer, for a `saved` of any length and capacity (emptied, truncated,
  or as enable left it). On the state `enable` made, it does restore
  (`enable_then_disable`);
* `winsz_ok`: the `ioctl` store fits the word, and the answer is `-1` or a
  `u16` above 0;
* `readByte_ok`: `read`'s store fits the byte, and `__term_getb` answers
  `-1` exactly when nothing was read.
-/

namespace B.TM

open B.PF

/-- A buffer of `n` cells, each holding 0 (`vec_zeroed`, a word bound to 0). -/
def zeroed (n : Nat) : Buf := fun i => if i < n then some 0 else none

open Classical in
/-- The C side's read of `k` bytes at `off` of a buffer of `cap` cells:
    `none` (undefined behaviour) when they pass `cap` or one was never
    written. -/
noncomputable def get (cap : Nat) (b : Buf) (off k : Nat) : Option Unit :=
  if off + k ≤ cap ∧ ∀ i, i < k → (b (off + i)).isSome = true then some () else none

theorem put_fits {cap off k : Nat} (b : Buf) (f : Nat → Nat) (h : off + k ≤ cap) :
    put cap b off k f = some (fun i => if off ≤ i ∧ i < off + k then some (f (i - off)) else b i) := by
  simp only [put]; rw [ite_eq_left h]

theorem get_ok {cap off k : Nat} {b : Buf} (h : off + k ≤ cap)
    (hw : ∀ i, i < k → (b (off + i)).isSome = true) : get cap b off k = some () := by
  unfold get; rw [ite_eq_left ⟨h, hw⟩]

/-- `term_raw_enable` past its tty and size tests, `sz > 0`. `f`: what
    `tcgetattr` stores; `g`: what `cfmakeraw` stores; `okGet`, `okSet`: their
    answers. `some (some saved)` is the state's `saved`, `some none` an
    answer of `None`, `none` undefined behaviour. -/
noncomputable def enable (sz : Nat) (okGet okSet : Bool) (f g : Nat → Nat) : Option (Option Buf) :=
  match put sz (zeroed sz) 0 sz f with
  | none => none
  | some saved =>
    if okGet then
      -- `vec_clone [u] saved`: the same cells in a block of its own
      match put sz saved 0 sz g with
      | none => none
      | some raw =>
        match get sz raw 0 sz with
        | none => none
        | some _ => if okSet then some (some saved) else some none
    else some none

/-- **`term_raw_enable`.** For any bytes and answers C gives: no store or
    read outside the buffers, and the state's `saved` holds a byte in every
    one of its `sz` cells (the length `vec_zeroed` gave it). -/
theorem enable_ok (sz : Nat) (okGet okSet : Bool) (f g : Nat → Nat) :
    ∃ r, enable sz okGet okSet f g = some r ∧
      ∀ saved, r = some saved → ∀ i, i < sz → (saved i).isSome = true := by
  unfold enable
  rw [put_fits (cap := sz) (off := 0) (k := sz) _ _ (by omega)]
  dsimp only
  cases okGet
  · exact ⟨none, by simp, fun _ e => by cases e⟩
  · simp only [ite_true]
    rw [put_fits (cap := sz) (off := 0) (k := sz) _ _ (by omega)]
    dsimp only
    rw [get_ok (by omega) (fun i hi => by rw [ite_eq_left ⟨by omega, by omega⟩]; rfl)]
    dsimp only
    cases okSet
    · exact ⟨none, by simp, fun _ e => by cases e⟩
    · refine ⟨_, rfl, fun saved e i hi => ?_⟩
      simp only [Option.some.injEq] at e
      subst e
      dsimp only
      rw [ite_eq_left ⟨by omega, by omega⟩]; rfl

/-- `term_raw_disable` over a `saved` of `len` elements in `cap` cells:
    `some false` where the length test skips the call, `some true` where
    `tcsetattr` ran, `none` undefined behaviour. -/
noncomputable def disable (sz len cap : Nat) (b : Buf) : Option Bool :=
  if len < sz then some false else (get cap b 0 sz).map fun _ => true

/-- **`term_raw_disable`.** Whatever a callee left in `saved`, as long as it
    is a `Vec` (its `len` elements are bytes, within its capacity), the
    restore reads only written cells inside the buffer. -/
theorem disable_ok (sz len cap : Nat) (b : Buf) (hlc : len ≤ cap)
    (hel : ∀ i, i < len → (b i).isSome = true) : ∃ r, disable sz len cap b = some r := by
  unfold disable
  by_cases h : len < sz
  · exact ⟨false, by rw [ite_eq_left h]⟩
  · rw [ite_eq_right h, get_ok (by omega) (fun i hi => by rw [Nat.zero_add]; exact hel i (by omega))]
    exact ⟨true, rfl⟩

/-- On the state `term_raw_enable` made (`sz` elements, capacity `sz`), the
    restore runs: the length test passes. -/
theorem enable_then_disable {sz : Nat} {okGet okSet : Bool} {f g : Nat → Nat} {saved : Buf}
    (he : enable sz okGet okSet f g = some (some saved)) : disable sz sz sz saved = some true := by
  obtain ⟨r, hr, hall⟩ := enable_ok sz okGet okSet f g
  rw [he] at hr
  simp only [Option.some.injEq] at hr
  subst hr
  unfold disable
  rw [ite_eq_right (Nat.lt_irrefl _), get_ok (by omega) (fun i hi => by rw [Nat.zero_add]; exact hall _ rfl i hi)]
  rfl

/-- `__term_winsz`'s `ioctl` into the 8-byte word `ws` (0 before), then
    the answer: `u16` number `idx` of the word if positive, else `-1`. `ok`:
    the call's answer is 0. `w`: the word's value after the store. -/
def winsz (ok : Bool) (dat : Nat → Nat) (w idx : Nat) : Option Int :=
  match put 8 (zeroed 8) 0 8 dat with
  | none => none
  | some _ =>
    let out : Int := if ok then ((w >>> (idx * 16)) &&& 0xffff : Nat) else -1
    some (if out > 0 then out else -1)

/-- **`__term_winsz`.** The store fits the word, and the answer is `-1` or a
    `u16` above 0. -/
theorem winsz_ok (ok : Bool) (dat : Nat → Nat) (w idx : Nat) :
    ∃ r, winsz ok dat w idx = some r ∧ (r = -1 ∨ (0 < r ∧ r ≤ 0xffff)) := by
  unfold winsz
  rw [put_fits (cap := 8) (off := 0) (k := 8) _ _ (by omega)]
  dsimp only
  refine ⟨_, rfl, ?_⟩
  have hle : (w >>> (idx * 16)) &&& 0xffff ≤ 0xffff := Nat.and_le_right
  cases ok
  · left; simp
  · simp only [ite_true]
    split
    · right; constructor <;> omega
    · left; rfl

/-- `__term_getb`: `read 0 &b 1` into the byte `b` (0 before), answering `r`;
    then `b` where `r > 0`, else `-1`. -/
def readByte (r : Int) (dat : Nat → Nat) : Option Int :=
  if r < 0 then some (-1)
  else match put 1 (zeroed 1) 0 r.toNat dat with
    | none => none
    | some b => some (if r > 0 then ((b 0).getD 0 : Int) else -1)

/-- **`__term_getb`.** For an answer at most the one byte asked for, the
    store fits the byte, and the answer is `-1` exactly when nothing came. -/
theorem readByte_ok {r : Int} (dat : Nat → Nat) (hr : r ≤ 1) :
    ∃ x, readByte r dat = some x ∧ (x = -1 ↔ r ≤ 0) := by
  unfold readByte
  by_cases hn : r < 0
  · rw [ite_eq_left hn]; exact ⟨-1, rfl, by simp; omega⟩
  · rw [ite_eq_right hn, put_fits (cap := 1) (off := 0) (k := r.toNat) _ _ (by omega)]
    dsimp only
    by_cases hp : r > 0
    · have h1 : r.toNat = 1 := by omega
      refine ⟨_, rfl, ?_⟩
      rw [ite_eq_left hp, h1, ite_eq_left ⟨Nat.le_refl _, by omega⟩]
      simp only [Option.getD_some]
      constructor
      · intro e; omega
      · intro e; omega
    · refine ⟨_, rfl, ?_⟩
      rw [ite_eq_right hp]; simp; omega

end B.TM
