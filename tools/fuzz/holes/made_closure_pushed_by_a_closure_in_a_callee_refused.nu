// made_closure_pushed_by_a_closure_in_a_callee_refused: a callee runs a closure that pushes what its argument made onto a Vec of the callee
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs a closure that pushes what its argument made onto a Vec of the callee
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ go ( @ v ( Vec ( @ v ( Vec i ) ) ) ( @ ( @ v ( Vec i ) ) i ) ) put ( @ ( @ v ( Vec i ) ) i ) m ( Vec i ) x → v {
    : ( Vec ( @ v ( Vec i ) ) ) q ( vec_new [( @ v ( Vec i ) )] )
    ( put q m )
    ?? ( vec_get [( @ v ( Vec i ) )] q 0 ) { T g → { ( g x ) } F → {} }
}

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( go \ ( Vec ( @ v ( Vec i ) ) ) x ( @ ( @ v ( Vec i ) ) i ) m → v { ( vec_push [( @ v ( Vec i ) )] x ( m 3 ) ) }
    \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } } v )
    ^ ( first w )
}
