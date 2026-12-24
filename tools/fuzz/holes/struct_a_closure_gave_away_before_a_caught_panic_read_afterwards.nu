// struct_a_closure_gave_away_before_a_caught_panic_read_afterwards: a closure gives `: ~ P z` away and gives it a new value at its end, a panic between the two is caught by `recover`, and z is read
// Closed (AGORA-1507): refused where z is read (the summary's `gives`: gone where the body may unwind).
// main 3986f4e: accepted; the read found a released String.
// map: §7.5 | A3 | rejected | - | AGORA-1507: a struct a closure gave away before a panic a recover caught is read afterwards
$ `stdlib/core/string.nu`
$ `stdlib/core/result.nu`
$ `stdlib/std/panic.nu`

: P { String s i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ main → i {
    : ~ P z ( mk 7 )
    : ~ i t 0
    : ( @ v ) g \ → v { = t ( eat z ) ? > t 5 { ( nurl_panic `stopped` ) } {} = z ( mk 9 ) }
    : !v PanicInfo r ( recover \ → v { ( g ) } )
    ( nurl_println_int + t ( string_len . z s ) )
    ^ 0
}
