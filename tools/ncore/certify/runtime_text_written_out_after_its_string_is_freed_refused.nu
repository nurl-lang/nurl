$ `stdlib/core/string.nu`

@ main → i {
    : String t ( string_from `abcdefghijklmnopqrstuvwxyz0123456789` )
    : s v ( string_data t )
    ( string_free t )
    ( nurl_print v )
    ^ 0
}
