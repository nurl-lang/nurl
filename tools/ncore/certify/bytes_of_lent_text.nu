// AGORA-2250: the bytes of a text read through a slice, without a name for the
// text in between: what `string_data` and `vec_at` answer is lent, and the end
// of the statement ends nothing.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ count String t u x → i {
    : ( Slice u ) b ( slice_of_str ( string_data t ) )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( slice_len [u] b ) { ? == # i ( slice_byte b k ) # i x { = n + n 1 } {} = k + k 1 }
    ^ n
}

@ width ( Vec String ) words i k → i {
    : s w ( string_data ( vec_at [String] words k ) )
    ^ ( nurl_str_len w )
}

@ main → i {
    : ( Vec String ) words ( vec_new [String] )
    ( vec_push [String] words ( string_from `banana` ) )
    ^ - + ( count ( vec_at [String] words 0 ) 97 ) ( width words 0 ) 9
}
