// callee_runs_what_a_maker_of_makers_made_runs_clean: a callee runs what the closure made that its caller's closure made
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs what the closure made that its caller's closure made
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ run ( @ ( @ ( @ v ) i ) i ) f → v { : ( @ ( @ v ) i ) h ( f 1 ) : ( @ v ) g ( h 2 ) ( g ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ i n → ( @ ( @ v ) i ) { ^ \ i m → ( @ v ) { ^ \ → v { ( look v ) } } } )
    ^ ( first w )
}
