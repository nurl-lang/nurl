// element_holding_a_result_whose_error_has_a_destructor_handed_to_a_sink: the zeros left in the slot are a result's error arm, and the Vec ran the error's destructor on them (AGORA-1489).
// map: §7.6 | A2 | rejected | - | …one whose field is a result with such an error
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `D` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ( nurl_print `M` ) ( nurl_println_int n ) ^ @ H { n ( string_from `some text on the heap, long` ) } }

: W { ! i H r i n }

@ eatw sink W w → i { ^ . w n }

@ main → i { : ( Vec W ) v ( vec_new [W] ) ( vec_push [W] v @ W { @ !i H { F ( mkh 1 ) } 5 } ) ?? ( vec_get [W] v 0 ) { T x → ( nurl_println_int ( eatw x ) ) F → {} } ^ 0 }
