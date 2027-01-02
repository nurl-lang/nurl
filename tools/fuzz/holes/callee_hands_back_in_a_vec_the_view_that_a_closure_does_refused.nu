// callee_hands_back_in_a_vec_the_view_that_a_closure_does_refused: a callee pushes the view that its caller's closure hands back onto a Vec that it hands back
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee pushes the view that its caller's closure hands back onto a Vec that it hands back
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ ap ( @ ( Slice i ) ( Slice i ) ) f ( Slice i ) x → ( Vec ( Slice i ) ) { : ( Vec ( Slice i ) ) o ( vec_new [( Slice i )] ) ( vec_push [( Slice i )] o ( f x ) ) ^ o }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Vec ( Slice i ) ) q ( ap \ ( Slice i ) p → ( Slice i ) { ^ p } ( slice_from_vec [i] v ) )
    = v ( mk 8 )
    ^ ( first ( vec_at [( Slice i )] q 0 ) )
}
