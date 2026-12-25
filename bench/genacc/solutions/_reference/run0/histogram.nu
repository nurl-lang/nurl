// histogram — count each digit 0-9 in an embedded string and print the
// single highest count. Array-indexed tally over a char scan.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : s text `314159265358979`
    : i n ( nurl_str_len text )
    : ( Vec i ) hist ( vec_new [i] )
    : ~ i j 0
    ~ < j 10 {
        ( vec_push [i] hist 0 )
        = j + j 1
    }
    : ~ i i 0
    ~ < i n {
        : i c ( nurl_str_get text i )
        ? & >= c 48 <= c 57 {
            : i d - c 48
            ( vec_set [i] hist d + ( vec_at [i] hist d ) 1 )
        } {}
        = i + i 1
    }
    : ~ i maxc 0
    : ~ i k 0
    ~ < k 10 {
        : i v ( vec_at [i] hist k )
        ? > v maxc { = maxc v } {}
        = k + k 1
    }
    ( nurl_println_int maxc )
    ^ 0
}
