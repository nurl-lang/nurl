$ `stdlib/core/string.nu`

: P { String s i n }

@ eat sink P a → i { ^ . a n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ main → i {
    : ~ P z ( mk 7 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ( nurl_println_int + ( g ) ( g ) )
    ^ 0
}
