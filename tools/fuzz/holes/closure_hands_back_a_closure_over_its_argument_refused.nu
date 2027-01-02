// closure_hands_back_a_closure_over_its_argument_refused: the closure that the caller's closure made over the argument is run by the caller
// map: §2.11 | A2 | rejected | - | AGORA-2270: the closure that the caller's closure made over the argument is run by the caller
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ ap ( @ ( @ v ) ( Vec i ) ) f ( Vec i ) x → ( @ v ) { ^ ( f x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ v ) g ( ap \ ( Vec i ) p → ( @ v ) { ^ \ → v { ( grow p ) } } v )
    ( g )
    ^ ( first w )
}
