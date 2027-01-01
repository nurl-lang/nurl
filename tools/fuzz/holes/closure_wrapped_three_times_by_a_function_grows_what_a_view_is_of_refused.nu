// closure_wrapped_three_times_by_a_function_grows_what_a_view_is_of_refused: a function hands back a closure three closures deep, whose run grows a Vec that is viewed
// The summary cut the path of what the closure holds at three steps and the one of its body at six: its run changed nothing.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a function hands back a closure three closures deep, whose run grows a Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ pusher ( Vec i ) x → ( @ i ) { ^ \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } ^ 0 } }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ made ( Vec i ) x → ( @ i ) { ^ ( keep 1 ( keep 2 ( keep 3 ( pusher x ) ) ) ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( @ i ) g ( made v )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : i z ( g )
    ^ + z ( first w )
}
