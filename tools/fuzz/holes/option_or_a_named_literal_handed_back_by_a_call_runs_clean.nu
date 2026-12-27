// option_or_a_named_literal_handed_back_by_a_call_runs_clean: `: ?H d @ ?H { T ( mk 2 ) }  ( uso ( or a d ) )`: the binding keeps the literal, as the refusal of `( or a @ ?H { T ( mk 2 ) } )` says to write.
// Twin: accepted before and after.
// AGORA-1921. ASan: clean.
// map: §7.6 | A2 | runs-clean | - | two named owners, one of which a call lends: each binding releases its own
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ uso ? H x → i { ^ ?? x { T h → ( us h ) F → 0 } }

@ or ? H a ? H b → ?H {
    ?? a {
        T h → { ^ a }
        F → { ^ b }
    }
}

@ main → i {
    : ?H a ( mko 1 )
    : ?H d @ ?H { T ( mk 2 ) }
    ( nurl_println_int ( uso ( or a d ) ) )
    ^ 0
}
