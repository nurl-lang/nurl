### Changed

- **The kernel builds the term of more programs: a `Vec` of non-numbers, and a struct's number field handed to a call** (AGORA-1187). C.Elab, the Lean mirror of the `.nu` translator, refused both (stricter). Such a program's certificate rested on the translator's term (its ledger row), not on Cert.elab.
  - `tyR` reads a `Vec`'s element by the type its name names (`%Vec__String`, a `Vec` of structs), as `__lean_ty` reads it.
  - `vec_new` and `vec_push` of such an element (`__vec_elem`) are taken. Where the translator may move an owner through a cursor (`__mv_operand`), the push is still refused (stricter).
  - A field holding a number, or an enum of numbers with no destructor, handed to a call is its projection (`argsS`), bound around the call inside the copies, as the translator's `__field_temp` (#2912).
  - Examples whose term is now Cert.elab: csv_demo, nat, distributed_map.
