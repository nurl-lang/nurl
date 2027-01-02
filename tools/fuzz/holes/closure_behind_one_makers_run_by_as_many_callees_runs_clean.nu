// closure_behind_one_makers_run_by_as_many_callees_runs_clean: …each in a callee of its own
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: …each in a callee of its own
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ r0 ( @ v ( Vec i ) ) g ( Vec i ) x → v { ( g x ) }

@ r1 ( @ ( @ v ( Vec i ) ) i ) g ( Vec i ) x → v { ( r0 ( g 1 ) x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( r1 \ i n0 → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } v )
    ^ ( first w )
}
