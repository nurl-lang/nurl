// element_holding_a_destructor_from_a_getter_handed_to_a_sink: the same for a struct with no destructor of its own whose field has one (AGORA-1489).
// map: §7.6 | A2 | rejected | - | …one that holds the destructor in a field
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

: W { H h i n }

@ eatw sink W w → i { ^ . w n }

@ main → i { : ( Vec W ) v ( vec_new [W] ) ( vec_push [W] v @ W { ( mkh 1 ) 5 } ) ( nurl_println_int ?? ( vec_get [W] v 0 ) { T x → ( eatw x ) F → 0 } ) ^ 0 }
