### Security

- **A slice element read or written at a runtime index is bounds-checked**
  (AGORA-1189). `. s k` and `= . s k v` on a slice `[T` compiled to an
  unchecked `getelementptr` off the slice's data pointer, so safe code
  could read and write past the end of the slice's buffer, or before its
  start with a negative index. Each such access now compares the index
  with the slice's length first, and an index past it, or below 0, panics
  with the same message as `slice_at`: `index out of bounds at
  file:line:col: the index is 9 but the slice length is 3`. The panic is
  recoverable where `recover` is: on WASI, which has no `recover`, it
  ends the program, as every panic there does. A narrower index type is
  widened to i64 by its own signedness before the comparison. A loop
  from 0 up to the slice's own length (`: ~ i k 0`, then `~ < k . s
  length { … . s k … = k + k 1 }`) keeps no check at -O2: LLVM proves
  the index in range and the loop vectorises as before
  (`compiler/tests/slice_index_guard_ir.sh`). A loop whose index may
  start below 0 keeps its check. The code author writes
  nothing new. A program that indexed past a slice's end now stops at the
  access instead of reading or corrupting the memory beyond it.
- **A check written inline that may panic is an unwind point for `inout`
  views** (AGORA-1189). The borrow checker refused an `inout` parameter
  that holds a view of a value of its own frame across a call that may
  panic: the unwind frees the value, and a `recover`ing caller would read
  the parameter on. A check the compiler writes inline (a slice index past
  the slice's length, a division or a remainder by zero, a shift out of
  range, a float-to-integer conversion out of range, a capture read after
  it was given away) panics too, but recorded no such point, so the same
  freed view was accepted across it. Each of these checks now records the
  point a call that may panic records, in the borrow walk and in the
  ownership engine that decides by default (a call of `nurl_inline_check`
  in the engine's IR at the check, never printed by `--emit-core`), and
  the program is refused with the same message as at such a call, which
  now names checks as well as calls. Code that holds no view of a local
  across such a check is unaffected (probes
  `tools/fuzz/holes/inout_holder_viewing_a_callee_local_then_a_slice_index_past_the_end.nu`,
  `…_slice_store_past_the_end.nu`, `…_division_by_zero.nu`).
- **A slice store checks its index before it makes the value** (AGORA-1189,
  review of github#2697). `= . s k v` used to make the value, a fresh
  `String` or a closure's environment copy, and write it with no index
  check at all, past the end of the slice. The new check comes first: the
  slice and its length are read, then `k` is checked, and only then is the
  value made. So a panic there under `recover` owns no value yet (probe
  `tools/fuzz/holes/slice_store_past_the_end_of_a_fresh_string_or_a_closure_under_recover_runs_clean.nu`).
- **A slice a call made is released after a store into it** (AGORA-1189,
  review of github#2697). `= . ( mk ) k v` left the slice `mk` made to no
  one, so it leaked on every run, with an index in range too. The store
  now reads whether the slice is the caller's before the index, as a read
  of one does, journals the slice it owns before the index is checked,
  and releases it after writing. When the check fails, the panic's unwind
  releases it from that journal entry; the failing branch journals
  nothing more (probe
  `tools/fuzz/holes/slice_made_by_a_call_stored_into_in_range_and_past_the_end_under_recover_runs_clean.nu`).
- **A literal's fields made before a checked slice read are released when
  it panics** (AGORA-1189, review of github#2697). A struct literal
  journals the fields it has made before a field whose expression may
  panic. It counted every field read of a name (`. h f`) as one that
  cannot panic, so `@ P { ( string_from … ) . xs k }` journaled nothing
  before `. xs k`. Now that this read is checked, a panic there under
  `recover` leaked the String. A slice's element at an index binding, and
  an index written as an expression (`. p ( g )`), now count as reads that
  may panic. A slice's `ptr` and `length`, a numbered field and a named
  field are still read without journaling (probe
  `tools/fuzz/holes/struct_literal_field_after_a_fresh_string_reads_a_slice_past_the_end_under_recover_runs_clean.nu`).
  A field read the literal holds a copy of, or took over, is the
  literal's own too: `@ P { . ( mks ) good . xs k }`, with `good` bound
  to 0, copies a String out of the slice `mks` made (`. ( mks ) 0` would
  read the slice's data pointer, its field 0), and that String now waits
  in the literal's journal
  as a call's value does, so the panic of `. xs k` releases it (probe
  `tools/fuzz/holes/struct_literal_field_read_out_of_a_call_s_slice_before_a_checked_read_under_recover_runs_clean.nu`).
- **An unsigned index past the end is reported as its type reads it**
  (AGORA-1189, review of github#2697). The check rejected a `u64` index of
  2^64 - 1 correctly, but the message said "the index is -1". An index of
  an unsigned type now panics through `nurl_panic_index_u`, a new runtime
  entry that prints the number unsigned; a signed index keeps its sign.
  The capability table (`stdlib/caps.tsv`) classes it `panic`, as it does
  the signed entry.
- **A slice a call made is released when reading it past the end
  panics** (AGORA-1189, review of github#2697). `. ( mk ) k` releases the
  slice `mk` made once the element is read. When `k` was past the end,
  the check panicked before that, and under `recover` the buffer leaked.
  The check's failing branch now journals the temporary, under the same
  ownership bit the read uses, and the panic's unwind releases it (probe
  `tools/fuzz/holes/slice_made_by_a_call_read_past_the_end_under_recover_runs_clean.nu`).
- **A slice literal's elements made before an element that panics are
  released** (AGORA-1189, review of github#2697). A slice literal makes
  all its elements first and only then moves them into its new buffer.
  An element whose expression panicked under `recover`, a checked read
  `. ss k` past the end for one, left the elements made before it to no
  one: `[String | ( string_from … ) . ss k ]` leaked the String. The
  literal now journals its elements made so far before an element that
  may panic, as a struct literal journals its fields, and ends those
  registrations once the buffer holds them. A literal whose later
  elements are names and constants journals nothing, unless dropping
  the value a name (or a field read of a name) gives may run code of the
  program's own: a borrowed one is copied in, and copying a handle runs
  its own `_clone`, the program's or a package's code, which may panic.
  This holds for a struct literal's fields too. A struct literal's field
  named by a binding is journaled too on the runs the literal copied the
  binding's value (`@ P { s . xs k }`, `s` a borrowed String, leaked the
  copy, and so did a borrowed result's copy, whose sides' copies hid the
  condition it was made on); a value moved in stays its binding's until
  the `}` (probes
  `tools/fuzz/holes/struct_literal_field_copied_from_a_borrowed_result_before_a_checked_read_under_recover_runs_clean.nu`,
  `tools/fuzz/holes/struct_literal_field_copied_from_a_borrowed_name_before_a_checked_read_under_recover_runs_clean.nu`,
  `tools/fuzz/holes/literal_element_copied_through_a_handle_clone_that_panics_under_recover_runs_clean.nu`,
  `tools/fuzz/holes/slice_literal_element_made_before_a_checked_read_under_recover_runs_clean.nu`).
- **A slice literal's element read out of a call's slice is copied
  once** (AGORA-1189). `[String | . ( mks ) z ]` copied the String out of
  the slice `mks` made, then took that copy for a borrowed value and
  copied it again into the buffer, so the first copy leaked on every
  run. The literal now reads the read's ownership bit, as a struct
  literal does for a field, and takes the copy over (probe
  `tools/fuzz/holes/slice_literal_element_read_out_of_a_call_s_slice_runs_clean.nu`).
- **The certificate lists a checked slice access as a panic point**
  (AGORA-1189, review of github#2697). nurl-cert lists the places a
  program can stop with an error. A check the compiler writes inline was
  listed at its function only when no statement there showed another
  check, so a function with a division and a checked slice store listed
  the division alone. A checked slice index now sets its own core IR
  function flag (bit 4, `docs/dev/CORE_IR.md`), and the list always
  names it at its function.
- **A store into a slice a call made has no value when its element owns
  memory** (AGORA-1189, review of github#2697). `= . ( mk ) k v` releases
  the slice `mk` made once it has written into it, and an element that
  owns memory goes with it. A block ending in such a store, `: String r
  { = . ( mks ) z ( string_from … ) }`, handed back the String the
  release had just freed, so reading `r` was a use after free in safe
  code. The store now has no value there. A reader of one is refused,
  and the message says why and to keep the slice in a binding first.
  A number, or a view of memory the slice does not own, is still the
  store's value. A store as a statement is unchanged, and so is a store
  through a slice the call always lends (probe
  `tools/fuzz/holes/store_into_a_call_s_slice_read_as_a_block_s_value.nu`).
  **Break:** a block whose value is such a store no longer compiles,
  also where the call lends its slice on some runs and makes it on
  others, since the store's value is then no one's on the runs it made
  it. No code in the repository wrote one. To migrate, bind the slice first
  (`: [String s ( mks )`, then `= . s z v`) and read the element from
  the binding.
- **A slice a call made is journaled while a store into it evaluates**
  (AGORA-1189, review of github#2697). `= . ( mk9 ) 0 . xs k` passes its
  own index check, and then its value's checked read panics. Under
  `recover` the slice `mk9` made leaked: it is released only after the
  store. It is now journaled by its buffer while the store's index and
  value are evaluated, on the runs it is the caller's, and its release
  ends that registration (probe
  `tools/fuzz/holes/slice_made_by_a_call_stored_into_with_a_value_that_panics_under_recover_runs_clean.nu`).
- **A struct literal's slice-literal field is released when a later field
  panics** (AGORA-1189, review of github#2697). `@ P { [i | 9] . xs k }`
  left the buffer of `[i | 9]` to no one when `. xs k` panicked under
  `recover`. A literal now journals the slices it has made, by their
  buffers, beside its other fields, and forgets them once it is complete
  (probe
  `tools/fuzz/holes/struct_literal_slice_literal_field_before_a_checked_read_under_recover_runs_clean.nu`).
- **A slice element's destructor that panics no longer drops the elements
  before it twice** (AGORA-1189, review of github#2697). An owned slice of
  a type whose drop runs code of the program's own (a `% Drop` inside it, a
  library handle, a closure) was released by a plain loop over its
  elements, while the buffer's journal registration still named every
  element. Under `recover`, a panic in the second element's destructor
  drained that registration and dropped the slice again from its first
  element: a double free. This applied to a slice binding at its scope's
  end and to the temporary a store into a call's slice writes into. The
  release now passes each element before its destructor runs, and a panic
  goes on with the elements after it, once each, as a `Vec`'s release
  does. The release owns the block from its start: the buffer's
  registration ends, and the block is freed after the last element even
  where a panic resumed the release, so a slice field of a struct held in
  another slice is freed too. A slice of a struct whose only part with a
  destructor is such a slice field now takes this release as well (it
  took the plain loop, and dropped the first struct twice). A store over
  one element drops the element it replaces once, by value, after the new
  one is in the slot. It used to drop it in the slot first, where the
  slice's registration still named it: a panic in its destructor ran that
  destructor again and leaked the new element (already so on main). And
  it released it as a slice of one, which under `recover` ended the whole
  slice's registration at slot 0, so a later panic leaked the other
  elements. A store into a slice of closures now releases the
  environment of the closure it replaces; it was overwritten and leaked
  (already so on main). A store whose value is read out of an element of
  a slice (`= . s 0 . s k`) copies it, for a String, a `Vec` or a
  closure alike. It was taken for a move within the buffer, as a raw
  buffer shifting its own elements is, so the value went in uncopied:
  the release of the element the store replaces freed what it had just
  stored (k = 0), and two slots owned one value, freed twice at the
  slice's end (k = 1; probe
  `tools/fuzz/holes/slice_element_stored_from_an_element_of_the_same_slice_runs_clean.nu`).
  A move within a buffer stays a move only through a raw pointer. A slice of a zero-size type with a `% Drop`
  runs that drop once per element, as the plain loop did. An index past
  the end of a call's slice is the first panic: the failing check leaves
  the slice to the panic's unwind instead of releasing it first, where an
  element's destructor that panicked was the panic `recover` reported
  (probe
  `tools/fuzz/holes/index_panic_past_a_call_s_slice_whose_element_destructor_panics_is_the_first_panic_runs_clean.nu`).
  A read out of a
  call's slice, a store into one, and a failed index check on one now
  show the destructors the slice's release runs to the borrow check, as
  a struct temporary's release does. A slice of elements that run no
  destructor of the program's own is released by the same loop as before
  (probes
  `tools/fuzz/holes/slice_element_destructor_panics_under_recover_runs_clean.nu`,
  `tools/fuzz/holes/nested_slice_element_destructor_panics_under_recover_runs_clean.nu`,
  `tools/fuzz/holes/slice_of_closures_element_store_releases_the_replaced_env_runs_clean.nu`,
  `tools/fuzz/holes/slice_of_zero_size_elements_with_a_drop_drops_each_runs_clean.nu`).
