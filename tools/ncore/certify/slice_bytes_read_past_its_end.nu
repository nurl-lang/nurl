$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ~ ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 7 )
    ( vec_push [u] v # u 9 )
    : ( Slice u ) sl ( slice_from_vec [u] v )
    : ~ i sum 0
    : ~ i k 0
    ~ < k 4 {
        = sum + sum ( slice_byte sl k )
        = k + k 1
    }
    ^ sum
}
