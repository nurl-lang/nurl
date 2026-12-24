// …put into a literal (AGORA-1489).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

: B { H h i n }

@ eatb sink B b → i { ^ . b n }

@ main → i { : ( Vec H ) v ( one ) ( nurl_println_int ?? ( vec_get [H] v 0 ) { T x → ( eatb @ B { x 3 } ) F → 0 } ) ^ 0 }
