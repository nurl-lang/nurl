// element_with_a_destructor_from_a_getter_put_into_a_returned_literal: the same through a literal handed back (AGORA-1489).
// map: §7.6 | A2 | rejected | - | …put into a literal handed back
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

: B { H h i n }

@ take → B { : ( Vec H ) v ( one ) ?? ( vec_get [H] v 0 ) { T x → { ^ @ B { x 3 } } F → {} } ^ @ B { ( mkh 2 ) 4 } }

@ main → i { : B b ( take ) ( nurl_println_int . b n ) ^ 0 }
