// …handed back (AGORA-1489).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ first i k → H {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mkh 1 ) )
    ?? ( vec_get [H] v 0 ) { T x → { ^ x } F → {} }
    ^ ( mkh 2 )
}

@ main → i { : H h ( first 0 ) ( nurl_println_int . h n ) ^ 0 }
