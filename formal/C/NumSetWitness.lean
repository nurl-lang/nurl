module

public import C.A2Prog

@[expose] public section

/-! AGORA-2105 — a number written into a `Vec` of numbers under a view.

`Edit.numSet`: the write moves no buffer and releases nothing, so it ends no
view and no borrow (`MInv.sim`, `A2/NumEq.lean`: a store that differs from a
valid one in numbers alone is valid). What it must not carry over to is
beside it, each refused: an element that owns (the old one is released), an
element that is a view, a push (the buffer may move) and a truncation. -/

namespace C.NumSetWitness
open A2 C

/-- A program of one function, its body `b`. -/
def prog (b : Stmt) : Prog :=
  [{ params := [], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
     body := .block (.seq b (.exit 0)), nvars := 12 }]

/-- `: v ( vec_new [t] )`, `4` made of it by `r`, the change `op` through a
    borrow of `v`, what it stores made by `n`, and then `4` read by `e`. -/
def under (t : Ty) (r n : Rhs) (op : Edit) (e : Expr) : Prog :=
  prog (.letv 3 (.new t) (.letv 4 r (.letv 6 n (.seq (.letv 5 (.borrow 3) (.edit false 5 op))
    (.letv 7 (.expr e) (.assign 0 (.expr .any)))))))

/-- A slice over the `Vec`, a number written, the slice read. -/
theorem num_under_view : progOK2B (under .int (.view 3) (.expr (.lit 1)) (.set (.lit 0) 6) (.slen 4)) = true := by
  decide +kernel

/-- An element that owns is released: a borrow of it ends... -/
theorem owner_under_element : progOK2B (under (.vec .int) (.at 3 (.lit 0)) (.new .int) (.set (.lit 0) 6) (.len 4)) = false := by
  decide +kernel

/-- ... and so does a slice over the `Vec`, whose elements it lends. -/
theorem owner_under_view : progOK2B (under (.vec .int) (.view 3) (.new .int) (.set (.lit 0) 6) (.slen 4)) = false := by
  decide +kernel

/-- (Refused for the read alone: not read, the slice may end.) -/
theorem owner_not_read : progOK2B (under (.vec .int) (.view 3) (.new .int) (.set (.lit 0) 6) (.lit 0)) = true := by
  decide +kernel

/-- An element that is a view stores one: the slice over the `Vec` ends. -/
theorem view_under_view : progOK2B (under (.slice .int) (.view 3) (.slit []) (.set (.lit 0) 6) (.slen 4)) = false := by
  decide +kernel

/-- (Refused for the read alone.) -/
theorem view_not_read : progOK2B (under (.slice .int) (.view 3) (.slit []) (.set (.lit 0) 6) (.lit 0)) = true := by
  decide +kernel

/-- A pushed number may move the buffer. -/
theorem push_under_view : progOK2B (under .int (.view 3) (.expr (.lit 1)) (.push 6) (.slen 4)) = false := by
  decide +kernel

/-- A truncation leaves the slice longer than the `Vec`. -/
theorem trunc_under_view : progOK2B (under .int (.view 3) (.expr (.lit 1)) (.trunc (.lit 0)) (.slen 4)) = false := by
  decide +kernel

end C.NumSetWitness
