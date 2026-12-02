### Changed

- **A2 strings carry their bytes** (AGORA-1117, for AGORA-1022). A string literal handed out as a view, `Rhs.slit`, now takes its bytes (`slit (bs : List Nat)`), not a count of zeros. Its static node holds `bs.map .int` and the view's length is `bs.length`. A fresh `Vec` of numbers (`EvalR.new`, `A2.NewEls`) may now hold any list of numbers, as A2's `.any` may be any number. `vec_new` gives the empty one. A string that a library call makes (`nurl_str_cat`, `string_from`, `nurl_str_int`, …) gives its bytes, which A2 does not compute; the value layer F says which bytes. Every proof over `EvalR.new` and `Rhs.slit` is migrated (A2, A3, B, D: `rhs_new`, `tie_letv_new` and the rest take the contents). There is no new axiom and no theorem statement is weakened. The translator writes a literal view's bytes when the core IR carries them (`--emit-core=values`), else `[]`. The plain IR's translation and certify are unchanged: the 77 certify programs translate byte for byte as before.

### Added

- **F's text right-hand side** (AGORA-1117, AGORA-1022). `F.VRhs.text` makes a fresh string from `F.TPart`s in order: a literal's bytes, the bytes of a string a binding holds, or the decimal digits of a number (`F.decBytes`, a signed 64-bit word, as the runtime prints it). It erases to `.new .int`, and `eval_sound` shows each of its runs is an A2 run.
