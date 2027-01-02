// callee_hands_its_own_closure_with_the_argument_refused: a callee runs the caller's closure on a closure of its own and on the argument
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs the caller's closure on a closure of its own and on the argument
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ ap2 ( @ v ( @ v ( Vec i ) ) ( Vec i ) ) f ( Vec i ) x → v { ( f \ ( Vec i ) p → v { ( grow p ) } x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( ap2 \ ( @ v ( Vec i ) ) a ( Vec i ) x → v { ( a x ) } v )
    ^ ( first w )
}
