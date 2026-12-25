// diag_view_read_after_an_unknown_closure_ran.nu — a closure whose body is not
// known where it is called, a parameter, a field or an element, may grow the
// container it is handed or give its elements new values: a view of its buffer,
// or an element lent out of it, ends at the call, and at a call of a function
// that runs the closure on it. (AGORA-1768)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) xs i k }

: H { ( @ v ( Vec i ) ) f }

@ one → ( Vec i ) { : ( Vec i ) z ( vec_new [i] ) ( vec_push [i] z 41 ) ^ z }

@ fill ( Vec i ) x → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } }

@ run ( @ v ( Vec i ) ) f ( Vec i ) z → v { ( f z ) }

@ run2 ( @ v ( Vec i ) ) f ( Vec i ) z → v { ( run f z ) }

@ parameter ( @ v ( Vec i ) ) f → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ( f z )
    ^ ( slice_at [i] q 0 )
}

@ field H h → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    : ( @ v ( Vec i ) ) f . h f
    ( f z )
    ^ ( slice_at [i] q 0 )
}

@ in_a_struct ( @ v W ) f → i {
    : W w @ W { ( one ) 1 }
    : ( Slice i ) q ( slice_from_vec [i] . w xs )
    ( f w )
    ^ ( slice_at [i] q 0 )
}

@ text ( @ v String ) f → i {
    : String t ( string_from `abc` )
    : s q ( string_data t )
    ( f t )
    ^ ( nurl_str_len q )
}

@ element ( @ v ( Vec String ) ) f → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `abc` ) )
    : String e ( vec_at [String] v 0 )
    ( f v )
    ^ ( string_len e )
}

@ through_a_function ( @ v ( Vec i ) ) f → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ( run f z )
    ^ ( slice_at [i] q 0 )
}

@ known_far_off → i {
    : ( Vec i ) z ( one )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ( run2 \ ( Vec i ) x → v { ( fill x ) } z )
    ^ ( slice_at [i] q 0 )
}

@ main → i {
    : i a ( parameter \ ( Vec i ) x → v { ( fill x ) } )
    : i b ( field @ H { \ ( Vec i ) x → v { ( fill x ) } } )
    : i c ( in_a_struct \ W x → v { ( fill . x xs ) } )
    : i d ( text \ String x → v { ( string_push_str x `a long text that moves the buffer` ) } )
    : i e ( element \ ( Vec String ) x → v { ( vec_clear [String] x ) } )
    : i g ( through_a_function \ ( Vec i ) x → v { ( fill x ) } )
    ( nurl_println_int + a + b + c + d + e + g ( known_far_off ) )
    ^ 0
}
