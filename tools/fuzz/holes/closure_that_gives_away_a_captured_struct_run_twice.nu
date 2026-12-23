// closure_that_gives_away_a_captured_struct_run_twice: `: ~ P z ( mk )  : g \ → i { ^ ( eat z ) }  ( g ) ( g )`, P a struct of two fields: the closure holds z by pointer, and its first run gives z's value away
// Closed (AGORA-1507): refused at the second run; a run that the checker cannot see stops the program instead (compiler/tests/closure_gives_away_captured_struct.nu).
// main 3986f4e: accepted; the second run handed on a value the first had released.
// map: §7.5 | A1 | rejected | - | AGORA-1507: a closure that gives away a struct it holds by pointer is run a second time
$ `stdlib/core/string.nu`

: P { String s i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ main → i {
    : ~ P z ( mk 7 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ( nurl_println_int + ( g ) ( g ) )
    ^ 0
}
