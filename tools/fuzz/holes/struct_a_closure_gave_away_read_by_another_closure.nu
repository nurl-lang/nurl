// struct_a_closure_gave_away_read_by_another_closure: two closures hold `: ~ P z` by pointer; one gives its value away when it runs, the other reads it afterwards
// Closed (AGORA-1507): refused where the reader runs.
// main 3986f4e: accepted; the reader read a released String.
// map: §7.5 | A3 | rejected | - | AGORA-1507: a closure reads a struct it holds by pointer after another closure gave its value away
$ `stdlib/core/string.nu`

: P { String s i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ main → i {
    : ~ P z ( mk 7 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : ( @ i ) r \ → i { ^ ( string_len . z s ) }
    ( nurl_println_int ( g ) )
    ( nurl_println_int ( r ) )
    ^ 0
}
