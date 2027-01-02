// closure_behind_eight_makers_run_refused: a callee takes one closure out of another until the last, and runs that on its argument
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee takes one closure out of another until the last, and runs that on its argument
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ run ( @ ( @ ( @ ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) i ) i ) i ) g8 ( Vec i ) x → v { : ( @ ( @ ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) i ) i ) g7 ( g8 1 ) : ( @ ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) i ) g6 ( g7 1 ) : ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) g5 ( g6 1 ) : ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) g4 ( g5 1 ) : ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) g3 ( g4 1 ) : ( @ ( @ ( @ v ( Vec i ) ) i ) i ) g2 ( g3 1 ) : ( @ ( @ v ( Vec i ) ) i ) g1 ( g2 1 ) : ( @ v ( Vec i ) ) g0 ( g1 1 ) ( g0 x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ i n7 → ( @ ( @ ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) i ) i ) { ^ \ i n6 → ( @ ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) i ) { ^ \ i n5 → ( @ ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) i ) { ^ \ i n4 → ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) { ^ \ i n3 → ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) { ^ \ i n2 → ( @ ( @ ( @ v ( Vec i ) ) i ) i ) { ^ \ i n1 → ( @ ( @ v ( Vec i ) ) i ) { ^ \ i n0 → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } } } } } } } } } v )
    ^ ( first w )
}
