$ `stdlib/core/string.nu`

// AGORA-1074's twin: the String the view was taken of is handed to a sink
// before the view is handed on; the callee would read freed text. nurlc
// refuses it ("'v' borrows from 't', which ended"), and so does the checker.

@ same s a s b → i { ^ + ( nurl_str_len a ) ( nurl_str_len b ) }

@ eat sink String t → i { ^ ( string_len t ) }

@ main → i {
    : String t ( string_from `a heap string long enough to be on the heap` )
    : s v ( string_data t )
    : i n ( eat t )
    ^ + n ( same v `abc` )
}
