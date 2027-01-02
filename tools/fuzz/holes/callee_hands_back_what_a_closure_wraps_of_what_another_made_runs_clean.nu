// callee_hands_back_what_a_closure_wraps_of_what_another_made_runs_clean: …wrapped
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: …wrapped
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ ( @ v ( Vec i ) ) i ) m → ( @ v ( Vec i ) ) { : ( @ v ( Vec i ) ) t ( m 1 ) : ( @ v ( Vec i ) ) g ( d t ) ^ g }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ v ( Vec i ) ) h ( run \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) q → v { ( a q ) } } \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } ) ( h v )
    ^ ( first w )
}
