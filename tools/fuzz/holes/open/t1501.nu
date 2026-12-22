$ `stdlib/core/string.nu`

: H { ? String f i k }

@ eat sink ? String x → i { ^ 1 }

@ hof H h → H { ^ h }

@ main → i {
    : H h @ H { @ ?String { T ( string_from `a text of its own, long enough` ) } 1 }
    : ?String z . ( hof h ) f
    ( nurl_println_int ( eat z ) )
    ^ 0
}
