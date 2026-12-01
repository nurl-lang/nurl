$ `stdlib/core/string.nu`

@ main → i {
    : ~ String s ( string_from `ab` )
    ( string_push_char s 99 )
    : ~ i k 0
    ~ < k 3 {
        ( string_push_char s + 100 k )
        = k + k 1
    }
    ( nurl_println ( string_data s ) )
    ^ ( string_len s )
}
