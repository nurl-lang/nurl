// slice_find_bytes.nu — the first occurrence of a run of bytes in a view
// at or past an offset (stdlib/core/slice.nu): the view's own length ends
// the search, not a NUL, and an offset outside the view finds nothing.

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

@ show s what i at → v {
    ( nurl_print what )
    ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int at ) )
    ( nurl_print `\n` )
}

@ main → i {
    : ( Slice u ) t ( slice_of_str `one two one two` )
    ( show `from the start` ( slice_find_bytes t 0 ( slice_of_str `two` ) ) )
    ( show `at the offset itself` ( slice_find_bytes t 4 ( slice_of_str `two` ) ) )
    ( show `past it` ( slice_find_bytes t 5 ( slice_of_str `two` ) ) )
    ( show `past the last` ( slice_find_bytes t 13 ( slice_of_str `two` ) ) )
    ( show `one byte` ( slice_find_bytes t 3 ( slice_of_str `o` ) ) )
    ( show `the whole view` ( slice_find_bytes t 0 t ) )
    ( show `longer than the view` ( slice_find_bytes t 1 t ) )
    ( show `empty needle` ( slice_find_bytes t 7 ( slice_of_str `` ) ) )
    ( show `empty needle at the end` ( slice_find_bytes t 15 ( slice_of_str `` ) ) )
    ( show `offset past the end` ( slice_find_bytes t 16 ( slice_of_str `` ) ) )
    ( show `negative offset` ( slice_find_bytes t -1 ( slice_of_str `one` ) ) )
    ( show `empty view` ( slice_find_bytes ( slice_empty [u] ) 0 ( slice_of_str `a` ) ) )
    // A match that would run over the window's end is not one.
    ( show `cut by the window` ( slice_find_bytes ( slice_prefix [u] t 6 ) 0 ( slice_of_str `two` ) ) )
    // Bytes past a NUL are the view's too.
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 97 )
    ( vec_push [u] v # u 0 )
    ( vec_push [u] v # u 98 )
    ( vec_push [u] v # u 0 )
    ( vec_push [u] v # u 99 )
    : ( Vec u ) w ( vec_new [u] )
    ( vec_push [u] w # u 0 )
    ( vec_push [u] w # u 99 )
    ( show `over a NUL` ( slice_find_bytes ( slice_from_vec [u] v ) 0 ( slice_from_vec [u] w ) ) )
    ^ 0
}
