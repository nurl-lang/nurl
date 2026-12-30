// (AGORA-2059) A slice literal made for a call is a new value from where it is made: over the
// join of the next argument's two ways, and in the panic journal over it, since `pick` may
// panic. It is released once, after the call. selftest.sh takes the release out, doubles it, and
// moves it to one of two ways.
$ `stdlib/std/panic.nu`

@ pick i b [i a i k → i {
    ? > . a 0 90 { ( panic `no` ) } {}
    ^ + b + . a 1 k
}

@ joined i n → i { ^ ( pick n [i | n 1] ? < n 8 97 98 ) }

@ two i n → i { ^ + ( pick n [i | n 1] ? < n 8 97 98 ) ( pick n [i | n 2] 3 ) }

@ main → i {
    ?? ( recover \ → v { ( nurl_print ( nurl_str_int + ( joined 2 ) ( two 3 ) ) ) } ) { T u → {} F e → {} }
    ^ 0
}
