// closure_hands_back_the_view_in_an_option_into_another_still_there_runs_clean: as closure_hands_back_the_view_in_an_option_into_another, read while it is there
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: as closure_hands_back_the_view_in_an_option_into_another, read while it is there
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ ap ( @ ( Slice i ) ( Slice i ) ) f ? ( Slice i ) o → ?( Slice i ) { ?? o { T x → { ^ @ ?( Slice i ) { T ( f x ) } } F → { ^ @ ?( Slice i ) { F } } } }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ?( Slice i ) q ( ap \ ( Slice i ) p → ( Slice i ) { ^ p } @ ?( Slice i ) { T ( slice_from_vec [i] v ) } )

    ^ ?? q { T d → ( first d ) F → 0 }
}
