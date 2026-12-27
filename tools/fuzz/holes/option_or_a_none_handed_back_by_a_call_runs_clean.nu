// option_or_a_none_handed_back_by_a_call_runs_clean: `( uso ( or a @ ?H { F } ) )`: `or` hands back `a`, which its binding keeps, or the none.
// Closed: the none counted as a literal that went into the result, which was released as the caller's own, and `a` released it again.
// AGORA-1921. ASan: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | a none owns nothing: a call that may hand it back lends what its other argument lends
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
    : ?H e @ ?H { F }
    ( nurl_println_int ( uso ( or a @ ?H { F } ) ) )
    ( nurl_println_int ( uso ( or e @ ?H { F } ) ) )
    ( nurl_println_int ( uso a ) )
    ^ 0
}
