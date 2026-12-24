// struct_given_away_by_its_function_then_read_by_a_closure: a closure holds `: ~ P z` by pointer, the function hands z to a `sink`, and the closure runs after that
// Closed (AGORA-1507): refused where the closure runs.
// main 3986f4e: accepted; the closure read a released String.
// map: §7.5 | A3 | rejected | - | AGORA-1507: a closure reads a struct it holds by pointer after the function that made it gave its value away
$ `stdlib/core/string.nu`

: P { String s i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ main → i {
    : ~ P z ( mk 7 )
    : ( @ i ) g \ → i { ^ ( string_len . z s ) }
    ( nurl_println_int ( eat z ) )
    ( nurl_println_int ( g ) )
    ^ 0
}
