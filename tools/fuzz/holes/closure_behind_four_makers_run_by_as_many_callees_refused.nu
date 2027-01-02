// closure_behind_four_makers_run_by_as_many_callees_refused: …each in a callee of its own
// map: §2.11 | A2 | rejected | - | AGORA-2270: …each in a callee of its own
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ r0 ( @ v ( Vec i ) ) g ( Vec i ) x → v { ( g x ) }

@ r1 ( @ ( @ v ( Vec i ) ) i ) g ( Vec i ) x → v { ( r0 ( g 1 ) x ) }

@ r2 ( @ ( @ ( @ v ( Vec i ) ) i ) i ) g ( Vec i ) x → v { ( r1 ( g 1 ) x ) }

@ r3 ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) g ( Vec i ) x → v { ( r2 ( g 1 ) x ) }

@ r4 ( @ ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) i ) g ( Vec i ) x → v { ( r3 ( g 1 ) x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( r4 \ i n3 → ( @ ( @ ( @ ( @ v ( Vec i ) ) i ) i ) i ) { ^ \ i n2 → ( @ ( @ ( @ v ( Vec i ) ) i ) i ) { ^ \ i n1 → ( @ ( @ v ( Vec i ) ) i ) { ^ \ i n0 → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } } } } } v )
    ^ ( first w )
}
