// drop_declared_for_a_pointer_with_an_inout_receiver: a `% Drop` for
// `*u` whose receiver is `inout u`: to LLVM both are an `i8*`, so the
// signature looked right while `self` read the byte at the pointer.
// map: §7.6 | A2 | rejected | - | a `% Drop` for a pointer: no struct or enum, so no release to define; its `inout` receiver passed for the pointer
% Drop * u { @ drop inout u self → v { ( nurl_println_int # i self ) } }

unsafe @ main → i {
    : *u p # *u 0
    ^ 0
}
