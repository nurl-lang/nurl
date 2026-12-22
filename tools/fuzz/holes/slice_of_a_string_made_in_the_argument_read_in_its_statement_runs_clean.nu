// slice_of_a_string_made_in_the_argument_read_in_its_statement_runs_clean: the string a call makes in the argument of `slice_of_str`, `( slice_of_str ( mk … ) )`, read before the statement ends: the slice views it.
// AGORA-1498: the string is released when the call that reads the slice is done, once, and the program reads what mk wrote
// main 3eef0e3e: accepted, reads freed memory.
// map: §2.13 | A2 | runs-clean | - | AGORA-1498: a slice over a raw string made in its argument, read before the statement ends
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ mk s a → s { ^ ( nurl_str_cat a `x` ) }

@ sum ( Slice u ) v → i { : ~ i n 0 : ~ i k 0 ~ < k . v len { = n + n ( slice_byte v k ) = k + k 1 } ^ n }

@ over s t → ( Slice u ) { ^ ( slice_of_str t ) }

@ maybe s a i n → s { ? > n 0 { ^ ( nurl_str_cat a `y` ) } {} ^ a }

@ main → i {
    : ( @ ( Slice u ) s ) f \ s t → ( Slice u ) { ^ ( slice_of_str t ) }
    : ~ i n ( sum ( slice_of_str ( mk `hello` ) ) )
    = n + n ( sum ( over ( mk `hello` ) ) )
    = n + n ( sum ( over t : ( mk `hello` ) ) )
    = n + n ( sum ( f ( mk `hello` ) ) )
    = n + n ( sum ( slice_of_str ( maybe `hello` 0 ) ) )
    = n + n ( sum ( slice_of_str ( maybe `hello` 1 ) ) )
    = n + n . ( slice_of_str ( mk `hello` ) ) len
    = n + n ( sum ? > n 3 ( slice_of_str ( mk `hello` ) ) ( slice_of_str ( mk `hi` ) ) )
    : String head ( string_from_slice ( slice_of_str ( mk `hello` ) ) 0 3 )
    ( nurl_println ( string_data head ) )
    : ~ i k 0
    ~ < k 3 { = n + n ( sum ( slice_of_str ( mk `hello` ) ) ) = k + k 1 }
    ( nurl_println_int n )
    ^ 0
}
