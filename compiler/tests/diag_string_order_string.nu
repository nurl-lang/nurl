// diag_string_order_string.nu — '<' on two raw strings compares their
// addresses, not their text. Refused with the text comparison as the cure.
@ main → i {
    : s a `apple`
    : s b `banana`
    ? < a b { ^ 1 } {}
    ^ 0
}
