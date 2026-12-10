// diag_number_pointer_argument.nu — a number held in a binding where the
// parameter is a pointer, in safe code. `: i n 5 ( nurl_println n )`
// compiled to `inttoptr i64 5` and the callee read memory at address 5
// (AGORA-1201). A number is not an address: only an `unsafe` function,
// which vouches for what it points at, may turn one into a pointer.

@ main → i {
    : i n 5
    ( nurl_println n )
    ^ 0
}
