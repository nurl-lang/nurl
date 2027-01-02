// closure_hands_back_what_another_made_runs_clean: a callee runs what one closure of its caller's hands back of what another made
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee runs what one closure of its caller's hands back of what another made
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ ( @ v ( Vec i ) ) i ) m ( Vec i ) x → v { : ( @ v ( Vec i ) ) t ( m 1 ) : ( @ v ( Vec i ) ) g ( d t ) ( g x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ a } \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } v )
    ^ ( first w )
}
