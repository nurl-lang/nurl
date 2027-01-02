// value_with_a_drop_in_a_hashmap_that_goes: a HashMap goes whose values have a `% Drop` that replaces what is viewed
// No field of a container with memory of its own says what it is one of: its type arguments do.
// map: §2.14 | A2 | rejected | - | AGORA-2270: a HashMap goes whose values have a `% Drop` that replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

: Hold { ( @ i ) f i n }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ~ ( Slice i ) w ( slice_empty [i] )
    { : ( HashMap i Wr ) c ( map_new [i Wr] ) { : ?Wr q ( map_set [i Wr] c 1 @ Wr { ( rc_clone [( Vec i )] r ) } \ i k → i { ^ ( hash_int k ) } \ i a i b → b { ^ == a b } ) } = w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) }
    ^ ( first w )
}
