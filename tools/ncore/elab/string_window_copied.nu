// (AGORA-1187) `string_substr`, a proved row: a window of a string copied
// into a fresh one (`.new .int`), its two numbers read first (a field's
// projection among them, checked live), the string read before it. The
// copy is the caller's own buffer: a borrow of it is fresh (`edit false`).
// C.Elab's intrStringP.
$ `stdlib/core/string.nu`

: Span { i at i len }

@ main → i {
    : String s ( string_from `hello, world` )
    : String a ( string_substr s 0 5 )
    : Span w @ Span { 7 5 }
    : ~ String b ( string_substr s . w at . w len )
    ( string_push_char b 33 )
    : String c ( string_substr s 20 -1 )
    ( nurl_println ( string_data a ) )
    ( nurl_println ( string_data b ) )
    ^ - + ( string_len a ) ( string_len c ) 5
}
