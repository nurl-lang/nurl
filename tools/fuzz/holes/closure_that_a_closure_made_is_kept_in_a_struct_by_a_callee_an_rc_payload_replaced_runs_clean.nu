// closure_that_a_closure_made_is_kept_in_a_struct_by_a_callee_an_rc_payload_replaced_runs_clean: a callee puts what its caller's closure made into a struct that it hands back, which gives an Rc that it has a handle of another value
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee puts what its caller's closure made into a struct that it hands back, which gives an Rc that it has a handle of another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

: K { ( @ v ) f i n }

@ make ( @ ( @ v ) i ) f → K { ^ @ K { ( f 3 ) 1 } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : K k ( make \ i n → ( @ v ) { ^ \ → v { ( look ( rc_get [( Vec i )] q ) ) } } )
    : ( @ v ) g . k f ( g )
    ^ ( first w )
}
