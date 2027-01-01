// destructor_runs_the_closure_in_its_field_refused: a scope guard: its drop runs the closure in its field, which replaces what is viewed
// What a destructor does was read from its summary, but not the closures that it runs.
// map: §2.14 | A2 | rejected | - | AGORA-2254: a scope guard: its drop runs the closure in its field, which replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Guard { ( @ i ) f }

% Drop Guard { @ drop Guard g → v { : ( @ i ) c . g f : i y ( c ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : Guard g @ Guard { \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 } } }
    ^ ( first w )
}
