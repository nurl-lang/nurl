### Fixed

- **A struct that owns nothing, given a new value by a callee through `inout`, keeps viewing what it viewed** (AGORA-1340).
  - **Before.** A protobuf reader (a slice of the bytes and numbers) bound from a matched result and handed `inout` to a function doing `: ~ ProtoReader next r … = r next` was refused when read again: "'r' uses a view of 'b', which ended". The ownership engine applied the callee's replace to the bytes the reader points into, as if the reader were a second name of them. It also took the replace for a release ("gives what it is handed 'inout' a new value").
  - **Now.** A callee's whole replace of an `inout` argument of a type that owns nothing (a struct with no destructor, of numbers and views) reaches only the aliases that can hold a value of that type: a cursor's place, not the bytes a reader points into (`eng_effect`, `eng_alias_is_value`). The borrowed-argument check (`EG_INOUTBORROW`) lets such a replace through, since it releases nothing (`sm_replaces_only_owning_nothing`). A `= cur …` in the function itself, and a takeover of a `: ~` copy, are as before.
  - It also keeps protobuf's reader API usable once its functions are checked as safe code (AGORA-1332).
  - **Test.** `compiler/tests/reader_given_a_new_value_through_inout.nu`, which main's compiler refused.
