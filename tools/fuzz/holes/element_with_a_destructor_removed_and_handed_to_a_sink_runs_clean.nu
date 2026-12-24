// element_with_a_destructor_removed_and_handed_to_a_sink_runs_clean: the way out of AGORA-1489: `vec_pop` takes the element out of the Vec, and it is released once, by who got it.
// map: §7.6 | A2 | runs-clean | - | an element with a destructor popped and handed to a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh 1 ) ) ^ v }

@ main → i { : ( Vec H ) v ( one ) ?? ( vec_pop [H] v ) { T x → { ( nurl_println_int ( eat x ) ) } F → {} } ^ 0 }
