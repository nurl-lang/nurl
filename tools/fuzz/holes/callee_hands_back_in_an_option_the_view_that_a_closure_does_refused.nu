// callee_hands_back_in_an_option_the_view_that_a_closure_does_refused: a callee hands back in an option what its caller's closure hands back: the view that it was given
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee hands back in an option what its caller's closure hands back: the view that it was given
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ ap ( @ ( Slice i ) ( Slice i ) ) f ( Slice i ) x → ?( Slice i ) { ^ @ ?( Slice i ) { T ( f x ) } }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ?( Slice i ) q ( ap \ ( Slice i ) p → ( Slice i ) { ^ p } ( slice_from_vec [i] v ) )
    = v ( mk 8 )
    ^ ?? q { T d → ( first d ) F → 0 }
}
