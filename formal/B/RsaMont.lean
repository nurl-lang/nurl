module

@[expose] public section

/-!
# B25: RSA's Montgomery rows (`stdlib/std/rsa_mont.nu`), and big integers' row

`_rm_mul_d` and `_rm_sqr_d` run their raw kernels over `RsaTmp.t`, a
scratch of `2 n + 1` limbs, through `vec_data`. The row forms zero only
part of it and fill the rest with each row's carry word, so what is read
before it is written depends on the schedule:

* `__rm_mul_rows`: zero `[0, n)`; row `k < n` adds `a · b[k]` into
  `[k, k + n)` (`nurl_mac_row` over `n` limbs at `tp + k`) and stores its
  carry word at `k + n`;
* `__rm_sqr_rows`: zero `[0, n]` and `2 n - 1`; row `k < n - 1` adds
  `a[k+1 … n) · a[k]` into `[2 k + 1, n + k)` and stores its carry at
  `n + k`; then the diagonal pass reads and writes `2 k` and `2 k + 1`,
  `k < n`;
* `__rm_redc`: row `k < n` adds `q · m` into `[k, k + n)` and adds its carry
  into `k + n`.

`__rm_mul_gen` (every width without a kernel of its own) writes the q digit
`qp[k]` in column `k < n`, and the result limb `qp[k - n]` in column
`n ≤ k < 2 n` over the digit it no longer needs. A column reads `a[i]`,
`b[k - i]`, `qp[i]`, `m[k - i]`.

`__big_addmul` (`stdlib/std/bigint.nu`) runs one `nurl_mac_row` over two views,
`row` and `a`: `slice_prefix` cuts `row` to the length of `a`, and panics when
it is shorter. It is the only raw code of that file.

Proven:

* `bigAddmul_ok`: every limb the row reads or writes lies in its view;
* `mulRows_ok`: before row `k`, `[0, n + k)` holds written limbs. The row's
  range `[k, k + n)` is inside it, and its carry slot `k + n` lies
  outside every earlier row's range, so the store loses no sum. After
  the `n` rows, `[0, 2 n)` is written (`mulRows_done`);
* `sqrRows_ok`, `sqrRows_done`: the same for the squaring rows from
  `[0, n] ∪ {2 n - 1}`. The carry slot never lands on `2 n - 1`, and after
  the rows `[0, 2 n)` is written, so the diagonal pass reads only written
  limbs;
* `redc_ok`: every limb a reduction row touches, `[k, k + n]`, is in
  `[0, 2 n)`, and so inside the `2 n + 1` limbs of `t`;
* `mulGen_low`, `mulGen_high`: every index of `__rm_mul_gen` is below `n`,
  every `qp[i]` a column reads was written before it (a digit of an
  earlier column), and the result limb a column writes is a digit no
  later column reads.

The arithmetic (that the result is `a b R⁻¹ mod m`) is not modelled.
-/

namespace B.RM

/-- The limbs written before row `k` of `__rm_mul_rows`. -/
def mulInit (n k i : Nat) : Prop := i < n + k

/-- **`__rm_mul_rows`.** Row `k < n`: its range is written, its carry slot is
    in the scratch and outside every earlier row's range, and after it the
    written limbs are those before plus the carry slot. -/
theorem mulRows_ok {n k : Nat} (hk : k < n) :
    (∀ i, k ≤ i → i < k + n → mulInit n k i) ∧ k + n < 2 * n + 1 ∧
      (∀ j, j < k → ¬ (j ≤ k + n ∧ k + n < j + n)) ∧
      (∀ i, mulInit n (k + 1) i ↔ mulInit n k i ∨ i = k + n) := by
  unfold mulInit
  refine ⟨fun i _ _ => by omega, by omega, fun j _ => by omega, fun i => by omega⟩

/-- **After `__rm_mul_rows`.** The zeroing gives `[0, n)`, so after the `n`
    rows `[0, 2 n)` is written. -/
theorem mulRows_done (n i : Nat) : (mulInit n 0 i ↔ i < n) ∧ (mulInit n n i ↔ i < 2 * n) := by
  unfold mulInit; omega

/-- The limbs written before squaring row `k`. -/
def sqrInit (n k i : Nat) : Prop := i ≤ n ∨ i < n + k ∨ i = 2 * n - 1

/-- **`__rm_sqr_rows`.** Row `k < n - 1`: its range `[2 k + 1, n + k)` is
    written, its carry slot `n + k` is neither `2 n - 1` nor in an earlier
    row's range, and it fits the scratch. -/
theorem sqrRows_ok {n k : Nat} (hk : k + 1 < n) :
    (∀ i, 2 * k + 1 ≤ i → i < n + k → sqrInit n k i) ∧ n + k < 2 * n + 1 ∧
      n + k ≠ 2 * n - 1 ∧ (∀ j, j < k → ¬ (2 * j + 1 ≤ n + k ∧ n + k < n + j)) ∧
      (∀ i, sqrInit n (k + 1) i ↔ sqrInit n k i ∨ i = n + k) := by
  unfold sqrInit
  refine ⟨fun i _ _ => by omega, by omega, by omega, fun j _ => by omega, fun i => by omega⟩

/-- **After `__rm_sqr_rows`' rows.** From the zeroing, after the `n - 1`
    rows `[0, 2 n)` is written, and so the diagonal pass's `2 k` and
    `2 k + 1`, `k < n`, are written limbs of the scratch. -/
theorem sqrRows_done {n : Nat} (hn : 0 < n) :
    (∀ i, i < 2 * n → sqrInit n (n - 1) i) ∧ ∀ k, k < n → 2 * k + 1 < 2 * n + 1 := by
  unfold sqrInit
  exact ⟨fun i _ => by omega, fun k _ => by omega⟩

/-- **`__rm_redc`.** Row `k < n` touches `[k, k + n]`, inside `[0, 2 n)`. -/
theorem redc_ok {n k i : Nat} (hk : k < n) (hi : k ≤ i ∧ i ≤ k + n) : i < 2 * n := by omega

/-- **`__rm_mul_gen`, columns `k < n`.** `i < k` reads `a[i]`, `b[k - i]`,
    `qp[i]` (a digit of column `i < k`, already written) and `m[k - i]`, all
    below `n`. The column writes digit `k`. -/
theorem mulGen_low {n k i : Nat} (hk : k < n) (hi : i < k) :
    i < n ∧ k - i < n ∧ i < k ∧ k < n := by omega

/-- **`__rm_mul_gen`, columns `n ≤ k < 2 n`.** `k - n + 1 ≤ i < n` reads
    indices below `n`. The limb written, `qp[k - n]`, is below every digit
    this column reads, and every later column reads only digits above its
    own `k' - n ≥ k - n + 1`, so no digit is read after it is
    overwritten. -/
theorem mulGen_high {n k i : Nat} (hk1 : n ≤ k) (hi1 : k - n + 1 ≤ i) (hi2 : i < n) :
    i < n ∧ k - i < n ∧ k - n < i ∧ k - n < n ∧
      ∀ k' i', k < k' → k' - n + 1 ≤ i' → k - n < i' := by
  refine ⟨by omega, by omega, by omega, by omega, fun k' i' _ _ => by omega⟩

/-- `slice_prefix` of a view of `row` limbs at `n`: the first `n` of them, or
    `none`, the panic, when it holds fewer. -/
def cutTo (row n : Nat) : Option Nat := if n < row + 1 then some n else none

/-- **`__big_addmul`.** The row runs over `n` limbs, the length of the cut
    view: it reads limb `i < n` of both views and writes that of `row`, and
    both hold it. -/
theorem bigAddmul_ok {row a n i : Nat} (h : cutTo row a = some n) (hi : i < n) :
    i < row ∧ i < a := by
  unfold cutTo at h
  split at h
  · cases h; exact ⟨by omega, hi⟩
  · cases h

end B.RM
