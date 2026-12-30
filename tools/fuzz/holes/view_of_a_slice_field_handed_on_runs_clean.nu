// view_of_a_slice_field_handed_on_runs_clean: a view made of a slice that stands in a
// field of an argument is of what that slice views, not of the argument: handed
// back by the function that was given the struct, with a number worked out in
// the call, it was refused as a view of a value of the frame.
// v0.106.0: accepted. v0.107.1: refused (AGORA-2086).
// map: §2.8 | A2 | runs-clean | - | guard: a view of a slice in a field of a parameter, a local or a nested struct, made by a call and handed back, views what the slice views
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Look { ( Slice i ) a i n }

@ part Look t i from i n → ( Slice i ) { ^ ( slice_window [i] . t a from n ) }

: Both { Look l ( Slice i ) b }

@ of_a_parameter Look t i k → ( Slice i ) { ^ ( part t + k 1 2 ) }

@ of_a_local ( Vec i ) v i k → ( Slice i ) {
    : Look t @ Look { ( slice_from_vec [i] v ) 1 }
    ^ ( part t + k 1 2 )
}

@ in_there Both t i from → ( Slice i ) { ^ ( slice_window [i] . . t l a from 1 ) }

@ of_a_nested ( Vec i ) v i k → ( Slice i ) {
    : Both t @ Both { @ Look { ( slice_from_vec [i] v ) 1 } ( slice_empty [i] ) }
    ^ ( in_there t * k 3 )
}

@ kept_past_the_field ( Vec i ) v → ( Slice i ) {
    : ~ Look t @ Look { ( slice_from_vec [i] v ) 1 }
    : ( Slice i ) x ( part t + . t n 1 1 )
    = . t a ( slice_empty [i] )
    ^ x
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k 10 { ( vec_push [i] v * k k ) = k + k 1 }
    : Look t @ Look { ( slice_from_vec [i] v ) 1 }
    : ~ b right T
    = right & right == ( slice_at [i] ( of_a_parameter t 1 ) 0 ) 4
    = right & right == ( slice_at [i] ( of_a_local v 2 ) 1 ) 16
    = right & right == ( slice_at [i] ( of_a_nested v 2 ) 0 ) 36
    = right & right == ( slice_at [i] ( kept_past_the_field v ) 0 ) 4
    ? ! right { ( nurl_eprintln `probe check failed: a view reads another place` ) ^ 1 } {}
    ^ 0
}
