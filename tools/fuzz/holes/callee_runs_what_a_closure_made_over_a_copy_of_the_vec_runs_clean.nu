// callee_runs_what_a_closure_made_over_a_copy_of_the_vec_runs_clean: a callee runs what its caller's closure made, which has a copy of the Vec that it grows
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs what its caller's closure made, which has a copy of the Vec that it grows
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ run ( @ ( @ v ) i ) f → v { : ( @ v ) g ( f 3 ) ( g ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ i n → ( @ v ) { ^ \ → v { ( grow v ) } } )
    ^ ( first w )
}
