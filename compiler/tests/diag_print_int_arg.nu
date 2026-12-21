// diag_print_int_arg.nu — a number passed to 'nurl_print', whose parameter
// is a string. The diagnostic leads with the conversion.
@ fib i n → i {
    ? < n 2 { ^ n } {}
    ^ + ( fib - n 1 ) ( fib - n 2 )
}

@ main → v {
    ( nurl_print ( fib 20 ) )
}
