// AGORA-1644: `: ~ Reader r from` is a value of its own: the view copied, and
// the numbers. What is stored into it is not the parameter's, which is read
// again after it.
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Reader { ( Slice u ) data i pos i seen }

@ total Reader from → i {
    : ~ Reader r from
    : ~ i sum 0
    ~ < . r pos ( slice_len [u] . r data ) {
        = sum + sum ( slice_byte . r data . r pos )
        = . r pos + . r pos 1
    }
    ^ + sum . from pos
}

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 3 )
    ( vec_push [u] v # u 4 )
    : i got ( total @ Reader { ( slice_from_vec [u] v ) 0 0 } )
    ( nurl_println_int got )
    ^ 0
}
