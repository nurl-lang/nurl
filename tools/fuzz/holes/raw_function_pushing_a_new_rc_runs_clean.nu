// raw_function_pushing_a_new_rc_runs_clean: an `unsafe` function that puts an Rc it has just made into its argument, while a view of another payload of the type is held.
// Guard for AGORA-1862: a new handle shares nothing that was there, and the call was refused.
// map: §7.6 | A2 | runs-clean | - | an Rc a raw function made itself is no way to change what another one shares
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `other text, long enough for heap` ) }

@ vs i n → ( Vec String ) { : ( Vec String ) x ( vec_new [String] ) ( vec_push [String] x ( st n ) ) ^ x }

@ vi i n → ( Vec i ) { : ( Vec i ) x ( vec_new [i] ) ( vec_push [i] x n ) ^ x }

: KS { String t i n }

unsafe @ grow ( Vec ( Rc KS ) ) v → v { : *u p ( nurl_alloc 8 ) ( nurl_free p ) ( vec_push [( Rc KS )] v ( rc_new [KS] @ KS { ( st 2 ) 1 } ) ) }

@ main → i { : ( Rc KS ) mine ( rc_new [KS] @ KS { ( st 1 ) 1 } ) : ( Vec ( Rc KS ) ) v ( vec_new [( Rc KS )] ) ( vec_push [( Rc KS )] v ( rc_clone [KS] mine ) ) : s w ( string_data . ( rc_get [KS] mine ) t ) ( grow v ) ( nurl_println w ) ^ 0 }
