// number_held_in_a_binding_handed_to_a_c_pointer_parameter: `: i n 5 ( nurl_println n )` in safe code: the number in a register was converted (`inttoptr`) into the C function's pointer parameter, and the callee read memory at address 5.
// AGORA-1201: refused - a number is not an address; only an `unsafe` function turns a number into a pointer (a literal other than 0 was refused already)
// main c48b376f8: accepted, SEGV in nurl_println.
// map: §3 | B | rejected | - | AGORA-1201: a number held in a binding handed to an FFI pointer parameter from safe code
@ main → i {
    : i n 5
    ( nurl_println n )
    ^ 0
}
