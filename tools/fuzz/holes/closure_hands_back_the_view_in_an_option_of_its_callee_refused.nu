// closure_hands_back_the_view_in_an_option_of_its_callee_refused: a callee runs its caller's closure on the view in an option, and hands back what it does
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs its caller's closure on the view in an option, and hands back what it does
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ ap ( @ ( Slice i ) ( Slice i ) ) f ? ( Slice i ) o → ( Slice i ) { ?? o { T x → { ^ ( f x ) } F → { ^ ( slice_empty [i] ) } } }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Slice i ) d ( ap \ ( Slice i ) p → ( Slice i ) { ^ p } @ ?( Slice i ) { T ( slice_from_vec [i] v ) } )
    = v ( mk 8 )
    ^ ( first d )
}
