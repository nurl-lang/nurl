// closure_that_a_closure_made_is_kept_in_a_struct_by_a_callee_over_a_copy_of_the_vec_runs_clean: a callee puts what its caller's closure made into a struct that it hands back, which has a copy of the Vec that it grows: what a closure hands back owns what it captured
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee puts what its caller's closure made into a struct that it hands back, which has a copy of the Vec that it grows: what a closure hands back owns what it captured
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

: K { ( @ v ) f i n }

@ make ( @ ( @ v ) i ) f → K { ^ @ K { ( f 3 ) 1 } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : K k ( make \ i n → ( @ v ) { ^ \ → v { ( grow v ) } } )
    : ( @ v ) g . k f ( g )
    ^ ( first w )
}
