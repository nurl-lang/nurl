$ `stdlib/core/string.nu`

: W { String s i n }

@ f String t b c b d → String {
    : W w @ W { ( string_from `the text of a local, on the heap` ) 1 }
    : ~ String m ( string_from `its own text, on the heap` )
    ? c { = m t } {}
    ? d { = m . w s } {}
    ^ m
}

@ main → i {
    : String t ( string_from `the text of the caller, on the heap` )
    ( nurl_println ( string_data ( f t F T ) ) )
    ( nurl_println ( string_data t ) )
    ^ 0
}
