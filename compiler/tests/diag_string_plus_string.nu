// diag_string_plus_string.nu — '+' on two raw strings. Refused by nurlc
// with the way to join text, not handed to clang as `add i8*`.
@ main → i {
    : s a `foo`
    : s b + a `bar`
    ( nurl_print b )
    ^ 0
}
