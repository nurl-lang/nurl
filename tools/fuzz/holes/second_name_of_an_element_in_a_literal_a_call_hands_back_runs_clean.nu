// second_name_of_an_element_in_a_literal_a_call_hands_back_runs_clean: `: H j a  ( rd ( may c @ L { j 1 } ) )`, `a` an element of a parameter's Vec: on the runs `may` hands the literal back, the element is the Vec's still.
// Closed: the result was released as the caller's own, and the Vec released the element again.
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

@ may b c L x → L { ^ ? c x @ L { ( mk 7 ) 7 } }

@ rd L x → i { ^ ( us . x v ) }

@ f b c ( Vec H ) v → i {
    ^ ?? ( vec_get [H] v 0 ) {
        T a → {
            : H j a
            ( rd ( may c @ L { j 1 } ) )
        }
        F → 0
    }
}

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 3 ) )
    ( nurl_println_int ( f T v ) )
    ( nurl_println_int ( f F v ) )
    ^ 0
}
