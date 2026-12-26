// element_of_an_enum_removed_from_its_vec_handed_to_a_sink_runs_clean: how an enum element is taken out of its Vec: its place goes with it (beside AGORA-1903).
// map: §7.6 | A2 | runs-clean | - | an enum element removed from its Vec and given to a sink: released once, and its place is gone
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

: | E { A H B i }

@ eate sink E e → i { ^ 3 }

@ main → i { : ( Vec E ) v ( vec_new [E] ) ( vec_push [E] v @ E { A ( mkh 1 ) } ) ?? ( vec_remove [E] v 0 ) { T x → { ( nurl_println_int ( eate x ) ) } F → {} } ?? ( vec_get [E] v 0 ) { T x → ( nurl_println `there` ) F → ( nurl_println `gone` ) } ^ 0 }
