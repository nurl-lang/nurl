// (AGORA-1312) `string_from_slice`, a proved row: a window of a view copied
// into a fresh string (`.new .int`), its two numbers read first (a field's
// projection among them, checked live), the view read before it. The copy
// is the caller's own buffer: a borrow of it is fresh (`edit false`).
// C.Elab's intrStringP.
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

: Span { i at i len }

@ main → i {
    : ( Slice u ) t ( slice_of_str `hello, world` )
    : String a ( string_from_slice t 0 5 )
    : Span w @ Span { 7 5 }
    : ~ String b ( string_from_slice t . w at . w len )
    ( string_push_char b 33 )
    : String c ( string_from_slice t 20 -1 )
    ( nurl_println ( string_data a ) )
    ( nurl_println ( string_data b ) )
    ^ - + ( string_len a ) ( string_len c ) 5
}
