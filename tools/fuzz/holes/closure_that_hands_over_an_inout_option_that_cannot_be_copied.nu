// closure_that_hands_over_an_inout_option_that_cannot_be_copied: `: g \ → i { ^ ( eat z ) }` over an `inout ?D`, D with a `% Drop` of its own
// Closed (AGORA-1526): refused where the closure is made; the caller keeps the option, and a D cannot be copied.
// main 949df9abd: accepted; the store after the call released the D again.
// map: §7.5 | A1 | rejected | - | AGORA-1526: a closure hands over an `inout` option with no copy
$ `stdlib/core/string.nu`

: D { String s i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ mk i n → ?D { ^ @ ?D { T @ D { ( string_from `a string that is long enough` ) n } } }

@ eat sink ? D a → i { ^ ?? a { T d → . d n F → 0 } }

@ refill inout ? D z → i {
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i n ( g )
    = z ( mk 2 )
    ^ n
}

@ main → i {
    : ~ ? D v ( mk 1 )
    ( nurl_println_int ( refill v ) )
    ^ 0
}
