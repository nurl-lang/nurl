// one_closure_body_in_sixteen_places_grows_what_a_view_is_of_refused: a closure that holds sixteen of one maker, each of which grows the Vec that is viewed
// One loan held in more than eight places of a value is held at the place around them, where the run of a closure did not look for it.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a closure that holds sixteen of one maker, each of which grows the Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ pusher ( Vec i ) x → ( @ i ) { ^ \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } ^ 0 } }

@ two sink ( @ i ) a sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + ( a ) ( b ) } }

@ four ( Vec i ) v → ( @ i ) { ^ ( two ( two ( pusher v ) ( pusher v ) ) ( two ( pusher v ) ( pusher v ) ) ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( @ i ) g ( two ( two ( four v ) ( four v ) ) ( two ( four v ) ( four v ) ) )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : i z ( g )
    ^ + z ( first w )
}
