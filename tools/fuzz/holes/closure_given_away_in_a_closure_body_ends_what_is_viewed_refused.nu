// closure_given_away_in_a_closure_body_ends_what_is_viewed_refused: a closure lets go of a closure that it captured of its maker's parameter
// What a body releases of its captures was released where it ran, but not said of the function that made it.
// map: §2.14 | A2 | rejected | - | AGORA-2254: a closure lets go of a closure that it captured of its maker's parameter
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Hold { ( @ i ) f }

@ eat sink Hold x → v {}

@ f sink Hold x → v { : ( @ v ) g \ → v { ( eat x ) } ( g ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : Hold h @ Hold { ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( f h )
    ^ ( first w )
}
