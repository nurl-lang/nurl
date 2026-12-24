// view_read_after_a_closure_ran_ok.nu — a view outlives the call of a closure
// that is handed something else, a view itself or a number, and the call of one
// whose body is known and only reads; taken after the call, it may be read; and
// of what an Arc shares, which no closure may change.
// (AGORA-1768)

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

@ one → ( Vec i ) { : ( Vec i ) z ( vec_new [i] ) ( vec_push [i] z 41 ) ^ z }

@ run ( @ v ( Vec i ) ) f ( Vec i ) z → v { ( f z ) }

@ run2 ( @ v ( Vec i ) ) f ( Vec i ) z → v { ( run f z ) }

@ taken_after ( @ v ( Vec i ) ) f → i {
    : ( Vec i ) z ( one )
    ( f z )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ^ ( slice_at [i] q 0 )
}

@ of_another ( @ v ( Vec i ) ) f → i {
    : ( Vec i ) z ( one )
    : ( Vec i ) y ( one )
    : ( Slice i ) q ( slice_from_vec [i] y )
    ( f z )
    ^ ( slice_at [i] q 0 )
}

@ handed_the_view ( @ i ( Slice i ) ) f → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ^ + ( f q ) ( slice_at [i] q 0 )
}

@ handed_a_number ( @ i i ) f → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ^ + ( f ( slice_at [i] q 0 ) ) ( slice_at [i] q 0 )
}

@ reads_only → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ( run2 \ ( Vec i ) x → v { ( nurl_println_int ( vec_len [i] x ) ) } z )
    ^ ( slice_at [i] q 0 )
}

@ of_an_arc ( @ i ( Vec i ) ) f ( Arc ( Vec i ) ) a → i {
    : ( Slice i ) q ( slice_from_vec [i] ( arc_get [( Vec i )] a ) )
    : i n ( f ( arc_get [( Vec i )] a ) )
    ^ + n ( slice_at [i] q 0 )
}

@ main → i {
    ( nurl_println_int ( taken_after \ ( Vec i ) x → v { ( vec_push [i] x 1 ) } ) )
    ( nurl_println_int ( of_another \ ( Vec i ) x → v { ( vec_push [i] x 1 ) } ) )
    ( nurl_println_int ( handed_the_view \ ( Slice i ) x → i { ^ ( slice_at [i] x 0 ) } ) )
    ( nurl_println_int ( handed_a_number \ i x → i { ^ x } ) )
    ( nurl_println_int ( reads_only ) )
    : ( Arc ( Vec i ) ) a ( arc_new [( Vec i )] ( one ) )
    ( nurl_println_int ( of_an_arc \ ( Vec i ) x → i { ^ ( vec_len [i] x ) } a ) )
    ^ 0
}
