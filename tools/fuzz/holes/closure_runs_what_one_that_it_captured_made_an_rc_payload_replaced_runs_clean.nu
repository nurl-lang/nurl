// closure_runs_what_one_that_it_captured_made_an_rc_payload_replaced_runs_clean: a closure runs what another that it captured made, which gives an Rc that it has a handle of another value
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a closure runs what another that it captured made, which gives an Rc that it has a handle of another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( @ ( @ v ) i ) f \ i n → ( @ v ) { ^ \ → v { ( look ( rc_get [( Vec i )] q ) ) } }
    : ( @ v ) r \ → v { : ( @ v ) g ( f 1 ) ( g ) }
    ( r )
    ^ ( first w )
}
