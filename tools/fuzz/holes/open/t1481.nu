$ `stdlib/core/string.nu`

@ fresh → String { ^ ( string_from `a text of its own, long enough` ) }

@ f b k → i {
    : ~ String c ( fresh )
    : s v ( string_data c )
    = c ? k ( fresh ) c
    ^ ( nurl_str_len v )
}

@ main → i { ( nurl_println_int + ( f F ) ( f T ) ) ^ 0 }
