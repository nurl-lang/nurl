$ `stdlib/core/string.nu`

// AGORA-1260: a view of a String handed to a closure taking raw text after
// the String was handed to a sink: the closure would read freed text. nurlc
// refuses it ("'v' uses a view of 't', which ended"), and so does the
// checker, as for a function's raw parameter.

@ make_len → ( @ i s ) { ^ \ s x → i { ^ ( nurl_str_len x ) } }

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : ( @ i s ) f ( make_len )
    : String t ( string_from `hello` )
    : s v ( string_data t )
    : i a ( eat t )
    : i b ( f v )
    ^ + a b
}
