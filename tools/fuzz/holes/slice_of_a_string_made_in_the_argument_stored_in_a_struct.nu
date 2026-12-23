// slice_of_a_string_made_in_the_argument_stored_in_a_struct: the string a call makes in the argument of `slice_of_str`, `( slice_of_str ( mk … ) )`, stored in a struct: the slice views it.
// AGORA-1498: refused - the string is released with the call, and the slice would read freed memory
// main 3eef0e3e: accepted, reads freed memory.
// map: §2.13 | A2 | rejected | - | AGORA-1498: a slice over a raw string made in its argument, stored in a struct
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ mk s a → s { ^ ( nurl_str_cat a `x` ) }

: Bag { ( Slice u ) v i n }

@ main → i {
    : Bag b @ Bag { ( slice_of_str ( mk `hello` ) ) 1 }
    ^ ( slice_byte . b v 0 )
}
