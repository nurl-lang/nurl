// diag_infix_call_arg.nu — an infix argument, '( fib n - 1 )'. The
// diagnostic names '-' as short of an operand and shows '- n 1'.
@ fib i n → i {
    ? < n 2 { ^ n } {}
    ^ + ( fib n - 1 ) ( fib - n 2 )
}

@ main → i { ^ ( fib 5 ) }
