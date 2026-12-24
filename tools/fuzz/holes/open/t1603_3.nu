$ `stdlib/core/string.nu`

: W { String s i n }

@ f String t b c b d → String {
    : String o ( string_from `the text of a local, on the heap` )
    : ~ String m o
    ? c { = m t } {}
    ^ m
}

@ main → i {
    : String t ( string_from `the text of the caller, on the heap` )
    ( nurl_println ( string_data ( f t F T ) ) )
    ( nurl_println ( string_data t ) )
    ^ 0
}
