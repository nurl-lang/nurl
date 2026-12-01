$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ~ ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 7 )
    : ( Slice u ) sl ( slice_from_vec [u] v )
    ( vec_push [u] v # u 9 )
    ^ ( slice_byte sl 0 )
}
