// closure_released_by_a_sink_ends_what_is_viewed_refused: a closure handed to a function that lets go of it: the drop of what it captured empties an Rc's Vec that is viewed
// The type of the parameter says nothing of what a closure captured, and the function's summary said nothing of the release.
// map: §2.14 | A2 | rejected | - | AGORA-2254: a closure handed to a function that lets go of it: the drop of what it captured empties an Rc's Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ eat sink ( @ i ) x → v {}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( eat ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) )
    ^ ( first w )
}
