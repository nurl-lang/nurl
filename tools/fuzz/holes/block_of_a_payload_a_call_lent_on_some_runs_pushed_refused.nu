// block_of_a_payload_a_call_lent_on_some_runs_pushed_refused: `?? ( some c v ) { T a → { ( vec_push [H] y { a } ) } … }`, `some` hands back an element of `v` or a value of its own.
// Closed: on the runs that lent the element, both Vecs released it. `( vec_push [H] y a )` was refused.
// AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a second name of what a call lends on some runs, stored by a callee: it is lent on those runs
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ eat sink H x → i { ^ . x n }

@ some b c ( Vec H ) v → ?H { ? c { ^ ( vec_get [H] v 0 ) } {} ^ @ ?H { T ( mk 5 ) } }

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 1 ) )
    ?? ( some T v ) {
        T a → {
            : ( Vec H ) y ( vec_new [H] )
            ( vec_push [H] y { a } )
            ( nurl_println_int ( us ( vec_at [H] y 0 ) ) )
        }
        F → {}
    }
    ^ 0
}
