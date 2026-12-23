$ `stdlib/core/string.nu`

: Bx { String v i n }

@ mk → String { ^ ( string_from `a text long enough for the heap, surely` ) }

@ id String s → String { ^ s }

@ f b c String y → String {
    : ~ String r y
    ? c { = r ( id { : Bx l @ Bx { ( mk ) 1 } . l v } ) } {}
    ^ r
}

@ main → i {
    : String y ( mk )
    ( nurl_println ( string_data ( f T y ) ) )
    ^ 0
}
