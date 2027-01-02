// closure_that_was_made_hands_back_another_than_it_is_given_runs_clean: what the caller's closure made hands back a closure of its own, not the harmless one that it is given
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: what the caller's closure made hands back a closure of its own, not the harmless one that it is given
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) i ) e ( Vec i ) x → v { : ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( e 1 ) : ( @ v ( Vec i ) ) g ( d \ ( Vec i ) p → v { ( look p ) } ) ( g x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ i n → ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) { ^ \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } } v )
    ^ ( first w )
}
