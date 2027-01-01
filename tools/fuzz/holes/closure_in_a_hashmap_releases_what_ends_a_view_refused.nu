// closure_in_a_hashmap_releases_what_ends_a_view_refused: the release of a HashMap releases the closures in it: the drop of what one captured empties an Rc's Vec that is viewed
// The type of a container of the library's does not say where in it its values are.
// map: §2.14 | A2 | rejected | - | AGORA-2254: the release of a HashMap releases the closures in it: the drop of what one captured empties an Rc's Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/hashmap.nu`

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    {
        : ( HashMap i ( @ i ) ) m ( map_new [i ( @ i )] )
        : ?( @ i ) o ( map_set [i ( @ i )] m 1 ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
    }
    ^ ( first w )
}
