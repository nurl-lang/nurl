// payload_of_what_a_call_lent_out_of_a_join_with_a_parameter_given_away_refused: `?? ( ido ? c o ( mko 4 ) ) { T a → ( eat a ) … }`, `o` a parameter: `a` is the caller's on the runs the join picks it.
// Closed: `eat` released it, and so did the caller. A local in the parameter's place was refused.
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

@ f b c ? H o → i {
    ^ ?? ( ido ? c o ( mko 4 ) ) {
        T a → ( eat a )
        F → 0
    }
}

@ main → i {
    : ?H o ( mko 2 )
    ( nurl_println_int ( f T o ) )
    ^ 0
}
