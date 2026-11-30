$ `stdlib/core/string.nu`

: Glyph { i code i width }

@ main → i {
    : Glyph g @ Glyph { 120 1 }
    : ~ String s ( string_from `a` )
    ( string_push_char s . g code )
    ^ ( string_len s )
}
