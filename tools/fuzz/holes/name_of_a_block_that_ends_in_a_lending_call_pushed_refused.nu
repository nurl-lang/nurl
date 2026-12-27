// name_of_a_block_that_ends_in_a_lending_call_pushed_refused: `: ?H k { ( idoh s ) }  = s ( mk 22 )  ( vec_push [?H] v k )`: the block hands on what the call lent.
// Closed: the Vec and `k` both released the value. `: ?H k ( idoh s )`, without the braces, was refused.
// AGORA-1914. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a block that ends in a lending call lends what the call lends
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us ? H x → i { ^ ?? x { T h → + . h n ( string_len . h t ) F → 0 } }

@ idoh ? H x → ?H { ^ x }

@ main → i {
    : ~ ? H s ( mk 1 )
    : ?H k { ( idoh s ) }
    = s ( mk 22 )
    : ( Vec ? H ) v ( vec_new [? H] )
    ( vec_push [? H] v k )
    ( nurl_println_int ( us ( vec_at [? H] v 0 ) ) )
    ^ 0
}
