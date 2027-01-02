// closure_taken_out_of_an_rc_and_let_go_of: a function copies a closure out of an Rc, gives that another, and lets go of the copy, whose capture has a `% Drop` that replaces what is viewed
// A capture that has no copy goes with the copy of the closure (MEMORY.md §7.5): the parameter it came from does not hold it beside.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function copies a closure out of an Rc, gives that another, and lets go of the copy, whose capture has a `% Drop` that replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ swap ( Rc ( @ i ) ) h → v { : ( @ i ) c ( rc_get [( @ i )] h ) ( rc_set [( @ i )] h \ → i { ^ 0 } ) : i y ( c ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( @ i ) ) h ( rc_new [( @ i )] ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( swap h )
    ^ ( first w )
}
