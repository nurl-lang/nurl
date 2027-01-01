// closure_wrapped_in_a_loop_grows_what_a_view_is_of_refused: a closure wrapped round after round, as middleware is, whose run grows a Vec that is viewed
// As closure_wrapped_eight_times_grows_what_a_view_is_of_refused, for any number of rounds.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a closure wrapped round after round, as middleware is, whose run grows a Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ pusher ( Vec i ) x → ( @ i ) { ^ \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } ^ 0 } }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ~ ( @ i ) g ( pusher v )
    : ~ i k 0
    ~ < k 3 { = g ( keep k g ) = k + k 1 }
    : ( Slice i ) w ( slice_from_vec [i] v )
    : i z ( g )
    ^ + z ( first w )
}
