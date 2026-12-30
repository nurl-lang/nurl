// slice_argument_before_a_computed_one.nu — a `( Slice A )` a function of raw
// memory hands out is read as often as one likes, also where an argument
// after it is computed: the reading moves nothing.
$ `stdlib/core/slice.nu`

: ~ i g_text 0

: i TEXT_LEN 5

// SAFETY: g_text is 0 or the address of TEXT_LEN bytes that are never freed.
unsafe @ text → ( Slice u ) {
    ? == g_text 0 { = g_text # i ( nurl_strdup `abcde` ) } {}
    ^ @ ( Slice u ) { # *u # s g_text TEXT_LEN }
}

@ last_of i c → i {
    : ( Slice u ) v ( text )
    : ~ i k TEXT_LEN
    ~ & > k 0 != ( slice_byte v - k 1 ) c { = k - k 1 }
    ^ + * 1000 ( slice_byte v - k 1 ) ( slice_byte v ( slice_len [u] v ) )
}

@ main → i {
    ( nurl_println ( nurl_str_int ( last_of 99 ) ) )
    ( nurl_println ( nurl_str_int ( last_of 101 ) ) )
    ^ 0
}
