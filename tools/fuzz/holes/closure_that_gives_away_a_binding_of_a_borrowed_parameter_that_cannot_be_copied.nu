// closure_that_gives_away_a_binding_of_a_borrowed_parameter_that_cannot_be_copied: `: ~ D z b`, b a parameter that is no `sink`, given away by a closure that holds z by pointer
// Closed (AGORA-1507): refused where the closure runs; the caller keeps b's value, and a D cannot be copied.
// main 3986f4e: accepted; the D was released twice.
// map: §7.5 | A1 | rejected | - | AGORA-1507: a closure gives away a binding it holds by pointer that borrows a parameter with no copy
$ `stdlib/core/string.nu`

: D { String s i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ mk i n → D { ^ @ D { ( string_from `a string that is long` ) n } }

@ eat sink D a → i { ^ + . a n ( string_len . a s ) }

@ work D b → i {
    : ~ D z b
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ main → i {
    : D v ( mk 3 )
    ( nurl_println_int ( work v ) )
    ^ 0
}
