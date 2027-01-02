// closure_hands_back_the_view_in_an_option_that_is_still_there_runs_clean: as closure_hands_back_the_view_in_an_option_of_its_callee, read while it is there
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: as closure_hands_back_the_view_in_an_option_of_its_callee, read while it is there
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ ap ( @ ( Slice i ) ( Slice i ) ) f ? ( Slice i ) o → ( Slice i ) { ?? o { T x → { ^ ( f x ) } F → { ^ ( slice_empty [i] ) } } }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Slice i ) d ( ap \ ( Slice i ) p → ( Slice i ) { ^ p } @ ?( Slice i ) { T ( slice_from_vec [i] v ) } )

    ^ ( first d )
}
