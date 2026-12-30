// histogram — count each digit 0-9 in an embedded string and print the
// single highest count. Array-indexed tally over a char scan.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : s text `314159265358979`
    : i n ( nurl_str_len text )
    : ( Slice u ) bytes ( slice_of_str text )
    : ( Vec i ) hist__vec ( vec_zeroed [i] 10 )
    : ( Slice i ) hist ( slice_prefix [i] ( slice_from_vec [i] hist__vec ) 10 )
    : ~ i i 0
    ~ < i n {
        : i c ( slice_byte bytes i )
        ? & >= c 48 <= c 57 {
            : i d - c 48
            ( slice_put [i] hist d + ( slice_at [i] hist d ) 1 )
        } {}
        = i + i 1
    }
    : ~ i maxc 0
    : ~ i k 0
    ~ < k 10 {
        : i v ( slice_at [i] hist k )
        ? > v maxc { = maxc v } {}
        = k + k 1
    }
    ( nurl_println_int maxc )
    ^ 0
}
