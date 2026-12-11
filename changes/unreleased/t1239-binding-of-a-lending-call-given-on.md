### Fixed

- **An owner given, by `=`, a binding that holds the caller's value
  answers per call where it is handed on** (AGORA-1239). Take
  `: ~ R r ( mk )  : R s ( pick a )  ? d { = r s } {}  ^ @ ?R { T r }`,
  where `pick` hands back its parameter on every call. `s` holds the
  caller's `a`, so after `= r s` r holds it too on the runs the arm ran.
  The wrap then went wrong in two ways:
  - It took `a` for r's own value. The caller freed what it still kept:
    a use after free.
  - With the engine's half alone, the summary was right but the wrap
    still answered "lent" outright, and r's own value leaked on the
    other runs.

  Now a binding of a call that only ever lends parameters the function
  does not own, each whole, is marked so (`__plp`,
  `__call_lends_params_only`), and an owner given it is handled as for
  `= r a`. Its flag says, per run, whether its value is its own, and it
  is a cursor over the parameter itself rather than the binding, which in
  a loop body is gone at the loop's exit. A lend of a part (`vec_get`) or
  a call that answers per call (`either`) stays as it was. String and
  struct, in an arm and in a loop: every outcome runs clean under the
  sanitizer (test
  `compiler/tests/wrap_of_a_binding_given_a_lending_call_by_assignment_answers_per_call.nu`).
  The code author writes nothing new.

### Performance

- **The borrow checker's sweep of a row reads the state it started from
  by a length measured once** (AGORA-1239). `bck_borrow_sweep0` asked
  `bck_st_raw` for each source binding, and each ask measured the state
  up to that binding: quadratic in the bindings, per row. It now reads
  the state through a slice measured once before the walk. nurl-cert
  compiles in 0.24–0.33% fewer instructions and the compiler itself in
  0.07% fewer. The output is byte for byte the same.
