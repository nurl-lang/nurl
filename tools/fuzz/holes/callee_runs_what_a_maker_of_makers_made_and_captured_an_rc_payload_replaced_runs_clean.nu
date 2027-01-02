// callee_runs_what_a_maker_of_makers_made_and_captured_an_rc_payload_replaced_runs_clean: a callee runs what a closure made that a closure made, which gives an Rc that it has a handle of another value
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs what a closure made that a closure made, which gives an Rc that it has a handle of another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ run ( @ ( @ ( @ v ) i ) i ) f → v { : ( @ ( @ v ) i ) h ( f 1 ) : ( @ v ) g ( h 2 ) ( g ) }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( run \ i n → ( @ ( @ v ) i ) { ^ \ i m → ( @ v ) { ^ \ → v { ( look ( rc_get [( Vec i )] q ) ) } } } )
    ^ ( first w )
}
