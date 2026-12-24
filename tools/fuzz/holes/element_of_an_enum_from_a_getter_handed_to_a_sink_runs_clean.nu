// element_of_an_enum_from_a_getter_handed_to_a_sink_runs_clean: an enum's zeros are a variant with nothing in it: taken out of its slot, the element is released once (beside AGORA-1489).
// map: §7.6 | A2 | runs-clean | - | an enum element, whose emptied slot releases nothing
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

: | E { A H B i }

@ eate sink E e → i { ^ 3 }

@ main → i { : ( Vec E ) v ( vec_new [E] ) ( vec_push [E] v @ E { A ( mkh 1 ) } ) ?? ( vec_get [E] v 0 ) { T x → { ( nurl_println_int ( eate x ) ) } F → {} } ^ 0 }
