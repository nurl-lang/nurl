// callee_hands_its_own_closure_and_its_argument_to_a_closure_refused: …on one of its own and on the argument, which the one is run on
// map: §2.11 | A2 | rejected | - | AGORA-2270: …on one of its own and on the argument, which the one is run on
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ run ( @ v ( @ v ( Vec i ) ) ( Vec i ) ) f ( Vec i ) x → v { ( f \ ( Vec i ) p → v { ( grow p ) } x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ v ( Vec i ) ) g ( Vec i ) q → v { ( g q ) } v )
    ^ ( first w )
}
