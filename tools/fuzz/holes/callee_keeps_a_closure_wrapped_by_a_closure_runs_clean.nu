// callee_keeps_a_closure_wrapped_by_a_closure_runs_clean: a callee pushes what its caller's closure wraps onto the caller's Vec
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee pushes what its caller's closure wraps onto the caller's Vec
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ v ( Vec i ) ) a ( Vec ( @ v ( Vec i ) ) ) q → v { : ( @ v ( Vec i ) ) g ( d a ) ( vec_push [( @ v ( Vec i ) )] q g ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( Vec ( @ v ( Vec i ) ) ) q ( vec_new [( @ v ( Vec i ) )] ) ( run \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) q → v { ( a q ) } } \ ( Vec i ) p → v { ( look p ) } q ) ?? ( vec_get [( @ v ( Vec i ) )] q 0 ) { T g → { ( g v ) } F → {} }
    ^ ( first w )
}
