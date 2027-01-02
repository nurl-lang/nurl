// callee_hands_a_closure_over_its_argument_to_a_closure_runs_clean: a callee runs its caller's closure on one of its own, which grows the callee's argument
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs its caller's closure on one of its own, which grows the callee's argument
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ run ( @ v ( @ v ) ) f ( Vec i ) x → v { ( f \ → v { ( look x ) } ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ v ) g → v { ( g ) } v )
    ^ ( first w )
}
