// slice_length_read_by_number_handed_to_a_c_pointer_parameter: `( nurl_println . ts length )` with ts a `[s` slice: a number, which was converted into the C function's pointer parameter, and the callee read memory at address 2.
// AGORA-1201: refused - a number is not an address; only an `unsafe` function turns a number into a pointer
// main c48b376f8: accepted, SEGV in nurl_println.
// map: §3 | B | rejected | - | AGORA-1201: a slice's length handed to an FFI pointer parameter from safe code
@ main → i {
    : [s ts [s | `a` `b`]
    ( nurl_println . ts length )
    ^ 0
}
