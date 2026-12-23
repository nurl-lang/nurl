// right: drop 1 | 1
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mkh 1 ) )
    ( nurl_println_int ?? ( vec_get [H] v 0 ) { T x → ( eat x ) F → 0 } )
    ^ 0
}
