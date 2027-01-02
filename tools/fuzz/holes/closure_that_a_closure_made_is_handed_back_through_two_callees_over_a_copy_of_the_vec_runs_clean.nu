// closure_that_a_closure_made_is_handed_back_through_two_callees_over_a_copy_of_the_vec_runs_clean: two callees hand back what the caller's closure made, which has a copy of the Vec that it grows: what a closure hands back owns what it captured
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: two callees hand back what the caller's closure made, which has a copy of the Vec that it grows: what a closure hands back owns what it captured
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ a ( @ ( @ v ) i ) f → ( @ v ) { ^ ( f 1 ) }

@ b ( @ ( @ v ) i ) f → ( @ v ) { ^ ( a f ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ v ) g ( b \ i n → ( @ v ) { ^ \ → v { ( grow v ) } } )
    ( g )
    ^ ( first w )
}
