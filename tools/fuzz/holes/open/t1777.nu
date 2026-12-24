$ `stdlib/core/string.nu`

@ h String x → String {
    : ~ String r x
    : ( @ v ) q \ → v { = r ( string_from `fresh` ) }
    ( q )
    ^ r
}

@ main → i { : String x ( string_from `x` ) ( nurl_println ( string_data ( h x ) ) ) ^ 0 }
