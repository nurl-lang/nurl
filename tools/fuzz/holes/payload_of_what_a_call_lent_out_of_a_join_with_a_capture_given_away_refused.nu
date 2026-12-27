// payload_of_what_a_call_lent_out_of_a_join_with_a_capture_given_away_refused: `?? ( ido ? T o ( mko 4 ) ) { T a → ( eat a ) … }` in a closure, `o` a capture: `a` is `o`'s on the runs the join picks it.
// Closed: `eat` released it, and so did the closure's environment. The same with a parameter for the capture.
// AGORA-1915. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | what an arm of a call's argument lends of a parameter or a capture, the result lends on those runs
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ uso ? H x → i { ^ ?? x { T h → ( us h ) F → 0 } }

@ ido ? H x → ?H { ^ x }

@ eat sink H x → i { ^ ( us x ) }

@ main → i {
    : ~ i n 0
    : ?H o ( mko 2 )
    : ( @ v ) g \ → v {
        ?? ( ido ? T o ( mko 4 ) ) {
            T a → { = n ( eat a ) }
            F → {}
        }
    }
    ( g )
    ( nurl_println_int n )
    ^ 0
}
