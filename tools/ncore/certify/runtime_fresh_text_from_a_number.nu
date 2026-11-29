$ `stdlib/core/string.nu`

@ main → i {
    : String t ( string_from `n=` )
    : s v ( string_data t )
    : s d ( nurl_str_int 42 )
    : s k ( nurl_strdup v )
    : s c3 ( nurl_str_cat3 k d `;` )
    : s c4 ( nurl_str_cat4 v d `;` c3 )
    ( nurl_println c4 )
    ^ ( nurl_str_len c3 )
}
