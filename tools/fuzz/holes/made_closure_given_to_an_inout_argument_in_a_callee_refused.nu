// made_closure_given_to_an_inout_argument_in_a_callee_refused: a callee runs a closure that gives its inout argument what another made
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs a closure that gives its inout argument what another made
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ go ( @ v inout ( @ v ( Vec i ) ) ( @ ( @ v ( Vec i ) ) i ) ) set ( @ ( @ v ( Vec i ) ) i ) m ( Vec i ) x → v {
    : ~ ( @ v ( Vec i ) ) slot \ ( Vec i ) p → v {}
    ( set slot m )
    ( slot x )
}

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( go \ inout ( @ v ( Vec i ) ) s ( @ ( @ v ( Vec i ) ) i ) m → v { = s ( m 3 ) }
    \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } } v )
    ^ ( first w )
}
