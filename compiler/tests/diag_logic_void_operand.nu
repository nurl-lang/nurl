// diag_logic_void_operand.nu — '&' whose left operand is a call returning
// 'v'. Refused at the operator as an operand with no value.
@ main → i {
    : b c & ( nurl_print `x` ) T
    ? c { ^ 1 } {}
    ^ 0
}
