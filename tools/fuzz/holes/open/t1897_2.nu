$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ main → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y { . q 1 } )
    ^ - ( string_len . ( vec_at [H] y 0 ) t ) 31
}
