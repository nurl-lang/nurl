// closure_of_a_parameter_lent_beside_its_release_ends_what_is_viewed_refused: a function reads a closure out of its 'inout' struct and gives that another value: the old one is released
// The name that the closure was read by was taken for one that has it still.
// map: §2.14 | A2 | rejected | - | AGORA-2254: a function reads a closure out of its 'inout' struct and gives that another value: the old one is released
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Hold { ( @ i ) f }

@ reset inout Hold h → v { : ( @ i ) c . h f : i y ( c ) = h @ Hold { \ → i { ^ 0 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ~ Hold h @ Hold { ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( reset h )
    ^ ( first w )
}
