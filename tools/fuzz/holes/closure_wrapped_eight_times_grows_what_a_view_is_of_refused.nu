// closure_wrapped_eight_times_grows_what_a_view_is_of_refused: a closure eight closures deep, whose run grows a Vec that is viewed
// What a value holds is followed eight steps in: the mark that says which body the innermost one is was cut off.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a closure eight closures deep, whose run grows a Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ pusher ( Vec i ) x → ( @ i ) { ^ \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } ^ 0 } }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( @ i ) g ( keep 1 ( keep 2 ( keep 3 ( keep 4 ( keep 5 ( keep 6 ( keep 7 ( keep 8 ( pusher v ) ) ) ) ) ) ) ) )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : i z ( g )
    ^ + z ( first w )
}
