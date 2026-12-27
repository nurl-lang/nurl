// element_of_a_captured_vec_in_a_literal_given_away_refused: `?? ( vec_get [?H] v 0 ) { T a → ( eat @ L { a 1 } ) … }` in a closure, `v` a capture: the closure's environment keeps the element.
// Closed: `eat` released it, and so did the Vec. Outside a closure the element is taken out of its slot.
// AGORA-1915. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a container a closure captured keeps its elements: none is taken out of it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ uso ? H x → i { ^ ?? x { T h → ( us h ) F → 0 } }

: L { ? H v i k }

@ eat sink L x → i { ^ ( uso . x v ) }

@ main → i {
    : ~ i n 0
    : ( Vec ? H ) v ( vec_new [? H] )
    ( vec_push [? H] v ( mko 3 ) )
    : ( @ v ) g \ → v {
        ?? ( vec_get [? H] v 0 ) {
            T a → { = n ( eat @ L { a 1 } ) }
            F → {}
        }
    }
    ( g )
    ( nurl_println_int n )
    ^ 0
}
