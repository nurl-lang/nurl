// closure_runs_what_one_argument_makes_of_another_runs_clean: a closure of the caller's runs what one of its arguments makes of another
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a closure of the caller's runs what one of its arguments makes of another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ v ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) ( @ v ( Vec i ) ) ( Vec i ) ) r ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ v ( Vec i ) ) a ( Vec i ) x → v { ( r d a x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d ( @ v ( Vec i ) ) a ( Vec i ) x → v { : ( @ v ( Vec i ) ) g ( d a ) ( g x ) } \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ a } \ ( Vec i ) p → v { ( look p ) } v )
    ^ ( first w )
}
