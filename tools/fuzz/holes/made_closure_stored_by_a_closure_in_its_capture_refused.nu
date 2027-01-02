// made_closure_stored_by_a_closure_in_its_capture_refused: a closure keeps, in a binding that it captured, what another that it captured made
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure keeps, in a binding that it captured, what another that it captured made
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ last ( Vec ( @ v ( Vec i ) ) ) q ( Vec i ) v → v { ?? ( vec_get [( @ v ( Vec i ) )] q - ( vec_len [( @ v ( Vec i ) )] q ) 1 ) { T g → { ( g v ) } F → {} } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ~ ( @ v ( Vec i ) ) slot \ ( Vec i ) p → v {}
    : ( @ ( @ v ( Vec i ) ) i ) f \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } }
    : ( @ v ) set \ → v { = slot ( f 3 ) }
    ( set )
    ( slot v )
    ^ ( first w )
}
