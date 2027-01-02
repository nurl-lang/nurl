// callee_runs_what_a_decorator_hands_back_refused: a callee wraps one closure of the caller's with another and runs the result on the argument
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee wraps one closure of the caller's with another and runs the result on the argument
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ deco ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) m ( @ v ( Vec i ) ) h ( Vec i ) x → v { : ( @ v ( Vec i ) ) g ( m h ) ( g x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( deco \ ( @ v ( Vec i ) ) n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( n p ) } } \ ( Vec i ) p → v { ( grow p ) } v )
    ^ ( first w )
}
