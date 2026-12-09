### Fixed

- **`--walk-decides`: a field passed both by value and `inout` to a callee that gives it a new value is refused** (AGORA-1178). `( f . s v . s v )`, where `f` does `= s ( vec_new [i] )` on its `inout` parameter, freed the Vec that the by-value argument still read. The exclusivity check compares bare names only, so a field path got past it. The summary rule then asked about a replaced argument only when the program had read an enum payload in place.
  - That gate is gone: `bck_call_alias_check` asks of every callee with a non-empty `g_fn_replaces`. The per-argument test (`__repl_any`) reads the summary in place instead of building the field list, so the extra check costs no compile time or memory (self-compile peak RSS is unchanged within noise, and slightly lower under `--walk-decides`).
  - The ownership engine (the default) already refused these programs. No rule of the default mode changes, and no program in the tree changes its verdict.
  - New test `borrow_field_path_aliased_mut` and hole probe `one_field_handed_by_value_and_inout_then_replaced`.
