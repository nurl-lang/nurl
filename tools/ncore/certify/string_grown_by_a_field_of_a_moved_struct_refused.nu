$ `stdlib/core/string.nu`

: Glyph { String name i code }

@ keep sink Glyph g → i { ^ . g code }

@ main → i {
    : Glyph g @ Glyph { ( string_from `x` ) 120 }
    : i k ( keep g )
    : ~ String s ( string_from `a` )
    ( string_push_char s . g code )
    ^ + k ( string_len s )
}
