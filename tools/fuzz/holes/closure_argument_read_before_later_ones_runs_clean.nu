// A closure named before an argument that runs statements, and one stored in a literal, which copies it; used again.
// Beside AGORA-1926: reading it moves nothing.
// map: §2.10 | A2 | runs-clean | - | a view of a closure that is given a new value ends
: C { ( @ i i ) f i n }

@ add i k → ( @ i i ) { ^ \ i a → i { ^ + a k } }

@ app ( @ i i ) f i n → i { ^ ( f n ) }

@ take sink ( @ i i ) f i n → i { ^ ( f n ) }

@ main → i {
    : ~ ( @ i i ) f ( add 1 )
    : ( @ i i ) g ( add 10 )
    : ~ i n 0
    ( nurl_println_int ( app f { = n + n 1 4 } ) )
    ( nurl_println_int ( app g { = n + n 1 4 } ) )
    ( nurl_println_int ( app f ( app g n ) ) )
    : C c @ C { f { = n + n 1 4 } }
    = f ( add 2 )
    ( nurl_println_int ( app . c f . c n ) )
    ( nurl_println_int ( app f n ) )
    ( nurl_println_int ( take g { = n + n 1 n } ) )
    ^ 0
}
