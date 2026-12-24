$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ g ( @ v ( Vec i ) ) f → i {
    : ( Vec i ) z ( vec_new [i] )
    ( vec_push [i] z 41 )
    : ( Slice i ) q ( slice_from_vec [i] z )
    ( f z )
    ^ ( slice_at [i] q 0 )
}

@ main → i {
    ( nurl_print_int ( g \ ( Vec i ) x → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } } ) )
    ^ 0
}
