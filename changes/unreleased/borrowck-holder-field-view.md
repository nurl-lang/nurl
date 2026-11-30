### Fixed

- **borrowck: a view a struct holds of its own field ends where that field is replaced.** A struct that held a view (say a `Slice` field `s`) and owned the storage it viewed in another field (an `Arc` or a `Vec` field `a`) let the view outlive that storage:
  ```
  = . y s ( slice_from_vec ( arc_get . y a ) )
  = . y a ( arc_new … )
  ```
  The checker accepted a later read of `. y s`, though the old payload was freed: a heap use-after-free in safe code, confirmed under AddressSanitizer. Because the struct holds a view, the checker treats it as a borrow of what it views. It then took a field path of it, such as `. y a`, for the struct's own borrow sources rather than for the field itself, unless the field had been given a named owner (agora #563's `sfo_`). So replacing the field ended nothing that viewed it. The same happened for a `Vec` field given a call's result, and for a view bound to a local first and stored afterwards.
  - The fix: a field that holds storage of its own is now its own source, both for a view taken of it (`bck_sx_name`) and for a binding that borrows from it (`bck_borrow_owners`). This is decided by `sfo_` or, for a binding whose value is a struct literal it built, by the struct's declared field type (`__bck_field_owns`). A value lent whole by a call (`arc_get`'s result) owns none of its fields, so a view of one lives as long as its lender, as before.
  - A use after the replacement is now refused with the message the `Vec` case already gave: "'y' holds a view of '. y a' … it was replaced".
  - The change only adds sources, so a valid program compiles as before. Reading the view before the field is replaced is fine (`holder_owned_field_view_read_before_replace.nu`).
  - Formal A2 already ended such a view: a `replace` write kills every dependency rooted at the binding. No proof changes.
  - Compile time of nurlc's own source is unchanged (about 6.1 s before and after).
  - Tests: `diag_holder_field_view_outlives_replaced_owner.nu` (four refused cases: an `Arc` field directly and bound first, a `Vec` field given a call's result, a `Vec` owner bound first), `holder_owned_field_view_read_before_replace.nu`.
