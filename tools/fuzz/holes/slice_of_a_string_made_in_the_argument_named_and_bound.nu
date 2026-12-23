// slice_of_a_string_made_in_the_argument_named_and_bound: the string a call makes in the argument of `slice_of_str`, `( slice_of_str ( mk … ) )`, bound, the argument given by its name: the slice views it.
// AGORA-1498: refused - the string is released with the call, and the slice would read freed memory
// main 3eef0e3e: accepted, reads freed memory.
// map: §2.13 | A2 | rejected | - | AGORA-1498: a slice over a raw string made in its argument, bound, the argument given by its name
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ mk s a → s { ^ ( nurl_str_cat a `x` ) }

@ over s t → ( Slice u ) { ^ ( slice_of_str t ) }

@ main → i {
    : ( Slice u ) v ( over t : ( mk `hello` ) )
    ^ ( slice_byte v 0 )
}
