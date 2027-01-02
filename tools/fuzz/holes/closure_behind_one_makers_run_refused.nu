// closure_behind_one_makers_run_refused: a callee takes one closure out of another until the last, and runs that on its argument
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee takes one closure out of another until the last, and runs that on its argument
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ run ( @ ( @ v ( Vec i ) ) i ) g1 ( Vec i ) x → v { : ( @ v ( Vec i ) ) g0 ( g1 1 ) ( g0 x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ i n0 → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } } v )
    ^ ( first w )
}
