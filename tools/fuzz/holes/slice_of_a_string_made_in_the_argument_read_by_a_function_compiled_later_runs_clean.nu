// slice_of_a_string_made_in_the_argument_read_by_a_function_compiled_later_runs_clean: `( sum ( slice_of_str ( mk … ) ) )` where sum stands below its caller and calls a generic (`slice_len`)
// AGORA-1498: the string is released when sum is done, once: an instance of a generic whose body is compiled later is no foreign function
// main 3eef0e3e: of_string refused; total alone is accepted and reads freed memory.
// map: §2.13 | A2 | runs-clean | - | AGORA-1498: a slice over a raw string made in its argument, read by a function compiled after its caller
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ mk s a → s { ^ ( nurl_str_cat a `x` ) }

@ total → i { ^ ( sum ( slice_of_str ( mk `hello` ) ) ) }

@ of_string → i { ^ ( sum ( string_bytes ( string_from `hello` ) ) ) }

@ sum ( Slice u ) v → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k ( slice_len [u] v ) {
        = t + t # i ( slice_byte v k )
        = k + k 1
    }
    ^ t
}

@ main → i {
    ( nurl_println_int ( total ) )
    ( nurl_println_int ( of_string ) )
    ^ 0
}
