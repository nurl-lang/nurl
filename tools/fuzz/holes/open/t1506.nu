$ `stdlib/core/string.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : i k 0
    : [String xs [String | ( string_from `first string that is long` )]
    ( nurl_println_int ( eat . xs k ) )
    ( nurl_println ( string_data . xs k ) )
    ^ 0
}
