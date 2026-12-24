$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ eats sink String x → v {}

@ main → i {
    ; {}
    : ~ String x ( string_from `text of its own` )
    : W w ( view x )
    ( eats x )
    ^ 0
}
