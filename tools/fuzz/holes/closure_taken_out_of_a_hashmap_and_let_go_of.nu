// closure_taken_out_of_a_hashmap_and_let_go_of: `map_remove` hands back a closure that is let go of: the `% Drop` of its capture replaces what is viewed
// A function of memory managed by hand says only that its result holds what the map held: where, the types say, or nothing does.
// map: §2.11 | A2 | rejected | - | AGORA-2270: `map_remove` hands back a closure that is let go of: the `% Drop` of its capture replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( HashMap i ( @ i ) ) m ( map_new [i ( @ i )] )
    ?? ( map_set [i ( @ i )] m 1 ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) \ i k → i { ^ ( hash_int k ) } \ i a i b → b { ^ == a b } ) { T o → {} F → {} }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : ?( @ i ) o ( map_remove [i ( @ i )] m 1 \ i k → i { ^ ( hash_int k ) } \ i a i b → b { ^ == a b } ) }
    ^ ( first w )
}
