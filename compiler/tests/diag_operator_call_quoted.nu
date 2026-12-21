// diag_operator_call_quoted.nu — an operator written as a call, '( < n 2 )'.
// The diagnostic quotes the expression back without the parentheses.
@ f i n → i {
    ? ( < n 2 ) { ^ 1 } {}
    ^ n
}

@ main → i { ^ ( f 3 ) }
