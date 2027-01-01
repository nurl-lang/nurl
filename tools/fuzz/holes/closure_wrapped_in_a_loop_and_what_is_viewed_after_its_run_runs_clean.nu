// closure_wrapped_in_a_loop_and_what_is_viewed_after_its_run_runs_clean: a closure wrapped round after round grows a Vec, which is viewed after the run, and another one that it does not hold, viewed across it
// What the chain holds ends with a run, and nothing else.
// map: §2.10 | A2 | runs-clean | - | AGORA-2254: a closure wrapped round after round grows a Vec, which is viewed after the run, and another one that it does not hold, viewed across it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ pusher ( Vec i ) x → ( @ i ) { ^ \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } ^ 0 } }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o 9 )
    : ( Slice i ) other ( slice_from_vec [i] o )
    : ~ ( @ i ) g ( pusher v )
    : ~ i k 0
    ~ < k 12 { = g ( keep k g ) = k + k 1 }
    : i z ( g )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( nurl_println_int + z + ( first w ) ( first other ) )
    ^ 0
}
