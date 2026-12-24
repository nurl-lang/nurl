// element_holding_a_result_whose_error_has_a_destructor_in_a_nested_struct: the same one struct deeper (AGORA-1489).
// map: §7.6 | A2 | rejected | - | …a struct deeper
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `D` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ( nurl_print `M` ) ( nurl_println_int n ) ^ @ H { n ( string_from `some text on the heap, long` ) } }

: I { ! i H r }
: W { I a i n }

@ eatw sink W w → i { ^ . w n }

@ main → i { : ( Vec W ) v ( vec_new [W] ) ( vec_push [W] v @ W { @ I { @ !i H { F ( mkh 1 ) } } 5 } ) ?? ( vec_get [W] v 0 ) { T x → ( nurl_println_int ( eatw x ) ) F → {} } ^ 0 }
