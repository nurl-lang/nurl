// diag_short_compare.nu — a comparison one operand short. The message
// names the operator as written, '<', with its line and column.
@ main → i {
    : i n 3
    ? < n { ^ 1 } {}
    ^ 0
}
