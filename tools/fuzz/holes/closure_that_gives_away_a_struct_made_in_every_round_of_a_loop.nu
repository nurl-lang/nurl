// closure_that_gives_away_a_struct_made_in_every_round_of_a_loop: a loop makes and runs a closure that gives away `: ~ P z`, bound before the loop
// Closed (AGORA-1507): refused where the closure is made, z having no value from the second round on.
// main 3986f4e: accepted; the second round handed on a value the first had released.
// map: §7.5 | A1 | rejected | - | AGORA-1507: a closure that gives away a struct it holds by pointer is made in a loop round after the one that gave it away
$ `stdlib/core/string.nu`

: P { String s i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ main → i {
    : ~ P z ( mk 7 )
    : ~ i k 0
    ~ < k 3 {
        : ( @ i ) g \ → i { ^ ( eat z ) }
        ( nurl_println_int ( g ) )
        = k + k 1
    }
    ^ 0
}
