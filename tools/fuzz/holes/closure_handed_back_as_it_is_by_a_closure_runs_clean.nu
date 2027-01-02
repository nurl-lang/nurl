// closure_handed_back_as_it_is_by_a_closure_runs_clean: a callee runs what its caller's closure hands back: the closure that it was given
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs what its caller's closure hands back: the closure that it was given
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ v ( Vec i ) ) a ( Vec i ) x → v { : ( @ v ( Vec i ) ) g ( d a ) ( g x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ a } \ ( Vec i ) p → v { ( look p ) } v )
    ^ ( first w )
}
