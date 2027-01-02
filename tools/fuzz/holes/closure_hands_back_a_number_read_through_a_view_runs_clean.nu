// closure_hands_back_a_number_read_through_a_view_runs_clean: a callee hands back what its caller's closure read through a view: a number, no view
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a callee hands back what its caller's closure read through a view: a number, no view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ ap ( @ i ( Slice i ) ) f ( Slice i ) x → ?i { ^ @ ?i { T ( f x ) } }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ?i q ( ap \ ( Slice i ) p → i { ^ ( first p ) } ( slice_from_vec [i] v ) )
    = v ( mk 8 )
    ^ ?? q { T d → d F → 0 }
}
