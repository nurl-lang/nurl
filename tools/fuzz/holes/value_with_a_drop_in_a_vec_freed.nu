// value_with_a_drop_in_a_vec_freed: `vec_free` of a Vec whose elements have a `% Drop` that replaces what is viewed
// A function that is not walked does not say what the destructors do that it runs.
// map: §2.14 | A2 | rejected | - | AGORA-2270: `vec_free` of a Vec whose elements have a `% Drop` that replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

: Hold { ( @ i ) f i n }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec Wr ) c ( vec_new [Wr] )
    ( vec_push [Wr] c @ Wr { ( rc_clone [( Vec i )] r ) } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( vec_free [Wr] c )
    ^ ( first w )
}
