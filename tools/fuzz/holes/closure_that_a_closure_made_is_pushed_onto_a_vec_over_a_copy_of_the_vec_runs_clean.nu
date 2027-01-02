// closure_that_a_closure_made_is_pushed_onto_a_vec_over_a_copy_of_the_vec_runs_clean: a callee pushes what its caller's closure made onto its caller's Vec, which has a copy of the Vec that it grows: what a closure hands back owns what it captured
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee pushes what its caller's closure made onto its caller's Vec, which has a copy of the Vec that it grows: what a closure hands back owns what it captured
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ fill ( @ ( @ v ) i ) f ( Vec ( @ v ) ) o → v { ( vec_push [( @ v )] o ( f 1 ) ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( Vec ( @ v ) ) o ( vec_new [( @ v )] )
    ( fill \ i n → ( @ v ) { ^ \ → v { ( grow v ) } } o )
    ~ g o { ( g ) }
    ^ ( first w )
}
