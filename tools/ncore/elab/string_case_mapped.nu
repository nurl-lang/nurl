// (AGORA-1187) `string_to_lower` and `string_to_upper`, proved rows: a
// string's bytes mapped into a fresh one (`.new .int`), the string read
// before it, checked live. The copy is the caller's own buffer: a borrow of
// it is fresh (`edit false`). C.Elab's intrStringP.
$ `stdlib/core/string.nu`

@ main → i {
    : String s ( string_from `Hello, World` )
    : ~ String lo ( string_to_lower s )
    ( string_push_char lo 33 )
    : String up ( string_to_upper lo )
    ( nurl_println ( string_data lo ) )
    ( nurl_println ( string_data up ) )
    ^ - ( string_len up ) 13
}
