// element_of_an_enum_from_a_getter_handed_to_a_sink_refused: `?? ( vec_get [E] v 0 ) { T x → ( eate x ) … }`, E's first variant with a value in it. It was accepted: the slot's zeros are that variant with nothing in it, which the Vec releases as nothing.
// Closed: they are no value to read, and the next read of the place read one (enum_element_of_a_getter_bound_in_a_literal_read_again_refused). Take the element out with vec_remove or vec_pop.
// AGORA-1903. ASan: SEGV on a null read.
// map: §7.6 | A2 | rejected | - | an enum element whose first variant holds a value with a `% Drop`, taken by a sink: its slot is left with no value to read
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

: | E { A H B i }

@ eate sink E e → i { ^ 3 }

@ main → i { : ( Vec E ) v ( vec_new [E] ) ( vec_push [E] v @ E { A ( mkh 1 ) } ) ?? ( vec_get [E] v 0 ) { T x → { ( nurl_println_int ( eate x ) ) } F → {} } ?? ( vec_get [E] v 0 ) { T x → { ( nurl_println_int ?? x { A h → ( string_len . h t ) B n → n } ) } F → {} } ^ 0 }
