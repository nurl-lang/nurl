// diag_string_amp_string.nu — '&' on two raw strings. Refused at the
// operator, naming the operand type and the way to join text; no claim of
// an earlier error.
@ main → i {
    : s a `x`
    : s b `y`
    : s c & a b
    ( nurl_print c )
    ^ 0
}
