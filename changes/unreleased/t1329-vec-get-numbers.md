### Changed

- **nurl-cert reads `vec_get` of numbers as an A2 construct with a proved row** (AGORA-1329, part of AGORA-1187).
  - **Before.** `vec_get`'s body is raw memory, so every `vec_get__T` was a library function assumed by a stub. Every program calling it stayed conditional, and with all-or-nothing library bodies (AGORA-1305) none of its other library bodies were read either.
  - **Now.** `vec_get [T] v i`, `T` a number, is lowered as A2's own steps: the index bound, `None` made, and, where the index is in bounds, the element read (`at`, which cannot be out of bounds there) into `Some`. Its row in `B.summaryTable` is proved: `B.vec_get_refines` refines the library code's model (the length read and the in-bounds element read, `get`, as `vec_at`'s) to that form, with no new axiom. The translator's `vec_get__` rule and C.Elab's (`intrVecP`, `vecGetB`, `vgOtherB`) are in parity.
  - **Still a stub.** `vec_get` of any other element (a `String`, a struct holding owners) is unchanged: its element is lent into the option, which the construct does not model.
  - **Test.** `packages/nurl-cert/tests/vec_get_of_numbers.nu`: no function assumed, every function proved, term `Cert.elab`.
