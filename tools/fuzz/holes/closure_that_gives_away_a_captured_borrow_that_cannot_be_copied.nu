// closure_that_gives_away_a_captured_borrow_that_cannot_be_copied: a closure gives away `: ~ D z`, D with a `% Drop` of its own, and before it runs `=` gives z an element that `vec_at` lends
// Closed (AGORA-1507): refused where the closure runs; the Vec keeps the element, and a D cannot be copied.
// main 3986f4e: accepted; the D was released twice.
// map: §7.5 | A1 | rejected | - | AGORA-1507: a closure gives away a binding it holds by pointer that borrows a value with no copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String s i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ mk i n → D { ^ @ D { ( string_from `a string that is long` ) n } }

@ eat sink D a → i { ^ + . a n ( string_len . a s ) }

@ main → i {
    : ( Vec D ) xs ( vec_new [D] )
    ( vec_push [D] xs ( mk 1 ) )
    : ~ D z ( mk 7 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    = z ( vec_at [D] xs 0 )
    ( nurl_println_int ( g ) )
    ^ 0
}
