// raw_function_calling_one_that_changes_what_an_rc_shares_refused: an unsafe function that calls a safe one, which replaces an element of a Vec behind the Rc its argument holds.
// Closes AGORA-1862.
// map: §7.3 | A3 | rejected | - | what a safe function changes behind an Rc is changed by the raw function that calls it
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: K { String text i n }

@ mr → ( Rc K ) { ^ ( rc_new [K] @ K { ( string_from `short` ) 1 } ) }

: KV { ( Vec String ) xs i n }

@ mkv → ( Rc KV ) { : ( Vec String ) x ( vec_new [String] ) ( vec_push [String] x ( string_from `a text long enough for the heap` ) ) ^ ( rc_new [KV] @ KV { x 1 } ) }

@ g3 ( Rc KV ) h → v { ( vec_set [String] . ( rc_get [KV] h ) xs 0 ( string_from `other text, long enough for heap` ) ) }

@ g2 ( Vec ( Rc KV ) ) v → v { ( g3 ( vec_at [( Rc KV )] v 0 ) ) }

unsafe @ grow ( Vec ( Rc KV ) ) v → v { : *u p ( nurl_alloc 8 ) ( nurl_free p ) ( g2 v ) }

@ main → i { : ( Rc KV ) mine ( mkv ) : ( Vec ( Rc KV ) ) v ( vec_new [( Rc KV )] ) ( vec_push [( Rc KV )] v ( rc_clone [KV] mine ) ) : s view ( string_data ( vec_at [String] . ( rc_get [KV] mine ) xs 0 ) ) ( grow v ) ( nurl_println view ) ^ 0 }
