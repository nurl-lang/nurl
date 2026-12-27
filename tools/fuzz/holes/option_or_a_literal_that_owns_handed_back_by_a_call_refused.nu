// option_or_a_literal_that_owns_handed_back_by_a_call_refused: `( uso ( or a @ ?H { T ( mk 2 ) } ) )`: `or` hands back `a` or the literal, and nothing says which one is left to release.
// Closed: the result was released as the caller's own, and `a` released it again. A call's result in the literal's place was refused.
// AGORA-1921. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a literal that a call may hand back in place of another argument is bound to a name first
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
    ( nurl_println_int ( uso ( or a @ ?H { T ( mk 2 ) } ) ) )
    ^ 0
}
