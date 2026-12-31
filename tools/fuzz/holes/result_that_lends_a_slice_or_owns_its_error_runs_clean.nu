// result_that_lends_a_slice_or_owns_its_error_runs_clean: AGORA-2192 — the good side of a result is a view of a parameter, the error a value the function made. The caller was told that the call lends, and nobody released the error.
// map: §2.4 | A2 | runs-clean | - | AGORA-2192: what a result owns is its caller's, also beside a view
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Bad { String text }

: Views { ( Slice u ) data }

: Owns { ( Vec u ) data }

@ bad i k → Bad { : String m ( string_from `no bytes there, and a text long enough for the heap: ` ) ( string_push_int m k ) ^ @ Bad { m } }

@ of_views Views w i k → !?( Slice u ) Bad {
    ? > k 1 { ^ @ !?( Slice u ) Bad { F ( bad k ) } } {}
    ? > k 0 { ^ @ !?( Slice u ) Bad { T @ ?( Slice u ) { F ( slice_empty [u] ) } } } {}
    ^ @ !?( Slice u ) Bad { T @ ?( Slice u ) { T ( slice_window [u] . w data 0 1 ) } }
}

@ of_owner Owns w i k → !( Slice u ) Bad {
    ? > k 0 { ^ @ !( Slice u ) Bad { F ( bad k ) } } {}
    ^ @ !( Slice u ) Bad { T ( slice_window [u] ( slice_from_vec [u] . w data ) 0 1 ) }
}

@ right ! ( Slice u ) Bad r → i { ^ ?? r { T v → ( slice_len [u] v ) F _ → -1 } }

@ main → i {
    : ( Vec u ) a ( vec_new [u] )
    ( vec_push [u] a # u 65 )
    : ( Vec u ) b ( vec_new [u] )
    ( vec_push [u] b # u 66 )
    : Views v @ Views { ( slice_from_vec [u] a ) }
    : Owns o @ Owns { b }
    : ~ i k 0
    ~ < k 3 {
        ( nurl_println_int ?? ( of_views v k ) { T s → ?? s { T x → ( slice_len [u] x ) F _ → 0 } F _ → -1 } )
        ( nurl_println_int ?? ( of_owner o k ) { T x → ( slice_len [u] x ) F e → ( string_len . e text ) } )
        : !?( Slice u ) Bad kept ( of_views v k )
        : !( Slice u ) Bad _dropped ( of_owner o k )
        ( nurl_println_int + ( right ( of_owner o k ) ) ?? kept { T _ → 0 F e → ( string_len . e text ) } )
        = k + k 1
    }
    ( nurl_println_int + ( vec_len [u] a ) ( vec_len [u] . o data ) )
    ^ 0
}
