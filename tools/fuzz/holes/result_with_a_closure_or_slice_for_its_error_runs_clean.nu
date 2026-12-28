// result_with_a_closure_or_slice_for_its_error_runs_clean: AGORA-1963 — a result whose error is a closure, a slice, or an option of one: nothing released it, nor the payload beside it, because the type's spelling was split at a comma inside it. Leak.
// map: §7.5 | B | runs-clean | - | AGORA-1963: a result owns its payload and its error whatever their types are
$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a string that is long enough` ) }

@ clo i k → ( @ i ) { : String w ( text ) ^ \ → i { ^ + k ( string_len w ) } }

@ a i k → !String ( @ i ) { ? > k 0 { ^ @ !String ( @ i ) { T ( text ) } } {} ^ @ !String ( @ i ) { F ( clo 1 ) } }

@ b i k → !( @ i ) ( @ i ) { ? > k 0 { ^ @ !( @ i ) ( @ i ) { T ( clo 2 ) } } {} ^ @ !( @ i ) ( @ i ) { F ( clo 3 ) } }

@ c i k → !String [String { ? > k 0 { ^ @ !String [String { T ( text ) } } {} ^ @ !String [String { F [String | ( text )] } }

@ d i k → ![String ( @ i ) { ? > k 0 { ^ @ ![String ( @ i ) { T [String | ( text )] } } {} ^ @ ![String ( @ i ) { F ( clo 4 ) } }

@ round i k → v {
    ( nurl_println_int ?? ( a k ) { T x → ( string_len x ) F f → ( f ) } )
    ( nurl_println_int ?? ( b k ) { T g → ( g ) F f → ( f ) } )
    ( nurl_println_int ?? ( c k ) { T x → ( string_len x ) F l → . l length } )
    : ~ ! [String ( @ i ) r ( d k )
    = r ( d - 1 k )
    ( nurl_println_int ?? r { T l → . l length F f → ( f ) } )
}

@ main → i { ( round 1 ) ( round 0 ) ^ 0 }
