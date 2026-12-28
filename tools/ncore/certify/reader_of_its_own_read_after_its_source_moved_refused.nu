// The copied view views what the first one did: read after the `Vec` grew,
// refused.
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Reader { ( Slice u ) data i pos }

@ main → i {
    : ~ ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 3 )
    : Reader a @ Reader { ( slice_from_vec [u] v ) 0 }
    : ~ Reader b a
    ( vec_push [u] v # u 4 )
    ( nurl_println_int ( slice_byte . b data 0 ) )
    ^ 0
}
