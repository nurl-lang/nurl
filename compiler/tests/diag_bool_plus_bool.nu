// diag_bool_plus_bool.nu — '+' on two bools. A bool is T or F, not a
// number: refused with the logical operators as the cure.
@ main → i {
    : b a T
    : b b T
    : b c + a b
    ? c { ^ 1 } {}
    ^ 0
}
