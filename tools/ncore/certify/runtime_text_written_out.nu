$ `stdlib/core/string.nu`

@ show s label i n → v {
    ( nurl_print label )
    ( nurl_print `: ` )
    ( nurl_print_int n )
    ( nurl_print `\n` )
}

@ main → i {
    : String t ( string_from `abc` )
    : s v ( string_data t )
    ( nurl_print v )
    ( nurl_eprint v )
    ( nurl_eprintln v )
    ( nurl_eprint_int ( string_len t ) )
    ( nurl_eprintln_int 4 )
    ( show `abc` 3 )
    ^ 0
}
