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
