$ `stdlib/core/string.nu`

// AGORA-1260: a closure type whose argument is raw text (`( @ i s )`): the
// text is lent, its interface's `.inp` view as a function's raw parameter.
// Handed a literal (its static text), a view of a String, and the text a
// mutable binding owns (a view of it); and through a closure with a capture,
// whose code numbers the capture before its parameter.

@ make_len → ( @ i s ) { ^ \ s x → i { ^ ( nurl_str_len x ) } }

@ make_off i bias → ( @ i s ) { ^ \ s x → i { ^ + bias ( nurl_str_len x ) } }

@ main → i {
    : ( @ i s ) f ( make_len )
    : String t ( string_from `hello` )
    : i a ( f `abc` )
    : i b ( f ( string_data t ) )
    : ~ s m `xyz`
    : i c ( f m )
    : ( @ i s ) g ( make_off 10 )
    : i d ( g `abcd` )
    ^ + + + a b c d
}
