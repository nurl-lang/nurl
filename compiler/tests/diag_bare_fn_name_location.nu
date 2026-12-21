// diag_bare_fn_name_location.nu — 'fib(- n 1)': a bare function name used
// as a value. Reported at the name, with the line and caret.
@ fib i n → i {
    ^ ? < n 2 n + fib ( - n 1 ) ( fib - n 2 )
}

@ main → i { ^ ( fib 5 ) }
