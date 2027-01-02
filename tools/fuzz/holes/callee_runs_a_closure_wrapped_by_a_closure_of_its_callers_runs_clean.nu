// callee_runs_a_closure_wrapped_by_a_closure_of_its_callers_runs_clean: a callee runs a closure that its caller's closure wrapped in a function
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs a closure that its caller's closure wrapped in a function
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ deco sink ( @ v ( Vec i ) ) f → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( f p ) } }

@ run ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ v ( Vec i ) ) h ( Vec i ) x → v { : ( @ v ( Vec i ) ) g ( d h ) ( g x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ v ( Vec i ) ) h → ( @ v ( Vec i ) ) { ^ ( deco h ) } \ ( Vec i ) p → v { ( look p ) } v )
    ^ ( first w )
}
