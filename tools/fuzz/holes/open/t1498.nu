$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ mk s a → s { ^ ( nurl_str_cat a `x` ) }

@ main → i {
    : ( Slice u ) v ( slice_of_str ( mk `hello` ) )
    ^ - ( slice_byte v 0 ) 104
}
