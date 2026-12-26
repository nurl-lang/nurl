// payload_of_an_option_a_join_borrows_pushed_refused: `: ~ ?H q ? c o ( mk 1 )  ( vec_push [H] v ?? q { T a → a F → ( mk 2 ) } )`, `o` a parameter. Where `c` holds, the Vec got the payload of the caller's option.
// Closed: a payload of what a join or an `=` gave a binding on some runs is lent on those runs.
// AGORA-1845. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | the payload of an option that borrows a parameter on some runs, handed out by a match and pushed: released twice
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ f b c ? H o → i {
    : ~ ? H q ? c o @ ?H { T ( mk 1 ) }
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ?? q { T a → a F → ( mk 2 ) } )
    ^ ( vec_len [H] v )
}

@ main → i { : ?H a @ ?H { T ( mk 9 ) } : i n + ( f T a ) ( f F a ) ?? a { T x → { ( nurl_println_int ( string_len . x t ) ) } F → {} } ^ - n 2 }
