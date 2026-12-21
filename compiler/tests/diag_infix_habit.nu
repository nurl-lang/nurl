// diag_infix_habit.nu — a conditional written infix. The diagnostic names
// the operator that came up short and the prefix spelling of its operands.
@ fib i n → i {
    ^ ? n < 2 n ( fib n - 1 ) + ( fib n - 2 )
}

@ main → i { ^ ( fib 5 ) }
