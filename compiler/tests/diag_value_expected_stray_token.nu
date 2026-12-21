// diag_value_expected_stray_token.nu — a stray '→' where '+' needs its
// second operand. The diagnostic names '+' as short of an operand, and
// offers no infix reading: 'x' is the binding's name.
@ main → i {
    : i x + 1 →
    ^ x
}
