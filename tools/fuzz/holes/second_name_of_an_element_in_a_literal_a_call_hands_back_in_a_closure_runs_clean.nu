// second_name_of_an_element_in_a_literal_a_call_hands_back_in_a_closure_runs_clean: `: H j a  ( rd ( idl @ L { j 1 } ) )` in a closure, `a` an element of a captured Vec: the literal is lent the element, and so is what `idl` hands back.
// Closed: the result was released as the caller's own, and the Vec released the element again. `@ L { a 1 }` was right.
// AGORA-1915. ASan: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | a second name of an element lends what the element's own name lends
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ uso ? H x → i { ^ ?? x { T h → ( us h ) F → 0 } }

: L { H v i k }

@ idl L x → L { ^ x }

@ rd L x → i { ^ ( us . x v ) }

@ main → i {
    : ~ i n 0
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 3 ) )
    : ( @ v ) g \ → v {
        ?? ( vec_get [H] v 0 ) {
            T a → {
                : H j a
                = n ( rd ( idl @ L { j 1 } ) )
            }
            F → {}
        }
    }
    ( g )
    ( g )
    ( nurl_println_int n )
    ^ 0
}
