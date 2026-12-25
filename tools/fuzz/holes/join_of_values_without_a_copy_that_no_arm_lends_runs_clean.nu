// join_of_values_without_a_copy_that_no_arm_lends_runs_clean: a `?` or a `??` whose arms are calls, a block that ends in its own binding, a field out of a call's result, a payload of a call's option, of an option bound here or of a `sink` one, a `sink` parameter, a literal, an inner join; stored into a field, a literal, an option, pushed, handed to a `sink`
// Closed (AGORA-1487): each arm's call answers at module end, as it does where its result is stored alone, whether the callee is defined above or below; the join is refused only where an arm lends.
// main b9286bdd8: refused where the join was handed to a `sink`.
// map: §7.6 | A2 | runs-clean | - | AGORA-1487: a join of fresh values with no copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_open 0

: H { String s }

% Drop H { @ drop sink H h → v { = g_open - g_open 1 } }

: W { i n H c }

: | K { KA KB }

@ len H x → i { ^ ( string_len . x s ) }

@ eat sink H x → i { ^ ( len x ) }

@ arms i k → i {
    : ~ W w @ W { 1 ( mk ) }
    = . w c ? > k 0 { : H a ( mk ) a } ( mk )
    = . w c ?? ( kof k ) { KA → ( mk ) KB → { : H a ( mk ) a } }
    : W l @ W { 2 ? > k 0 . ( mkw ) c ( mk ) }
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ? > k 0 ( mk ) ? > k 5 ( mk ) { ( mk ) } )
    : ?H o @ ?H { T ?? ( opt k ) { T h → h F → ( mk ) } }
    : i n ?? o { T h → ( len h ) F → 0 }
    ^ + + ( len . w c ) ( len . l c ) + n ( eat ? > k 0 ( mk ) { : H a ( mk ) a } )
}

@ bound sink H x i k → i {
    : ~ W w @ W { 1 ( mk ) }
    : ?H o ( opt k )
    = . w c ?? o { T h → h F → x }
    ^ ( len . w c )
}

@ given sink H x sink ? H o i k → i {
    : ~ W w @ W { 1 ( mk ) }
    = . w c ?? o { T h → ? > k 1 h x F → x }
    ^ ( len . w c )
}

@ mk → H { = g_open + g_open 1 ^ @ H { ( string_from `a string on the heap` ) } }

@ mkw → W { ^ @ W { 1 ( mk ) } }

@ opt i k → ?H { ? > k 0 { ^ @ ?H { T ( mk ) } } {} ^ @ ?H { F } }

@ kof i k → K { ? > k 0 { ^ @ K { KA } } {} ^ @ K { KB } }

@ main → i {
    ( nurl_println_int ( arms 1 ) )
    ( nurl_println_int ( arms 0 ) )
    ( nurl_println_int + ( bound ( mk ) 1 ) ( bound ( mk ) 0 ) )
    ( nurl_println_int + + ( given ( mk ) ( opt 2 ) 2 ) ( given ( mk ) ( opt 1 ) 1 ) ( given ( mk ) ( opt 0 ) 0 ) )
    ( nurl_print `left open: ` )
    ( nurl_println_int g_open )
    ^ 0
}
