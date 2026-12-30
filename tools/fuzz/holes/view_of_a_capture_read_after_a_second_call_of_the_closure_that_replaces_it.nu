// view_of_a_capture_read_after_a_second_call_of_the_closure_that_replaces_it: `( f ) : s old ( string_data out ) ( f )`, `f` giving `out` a new value
// Each call releases the text that `out` held: `old` is a view of the first call's, which the second released.
// map: §2.11 | A2 | rejected | - | AGORA-2038: a closure that replaces a capture, called twice

$ `stdlib/core/string.nu`

@ size → i {
    : ~ String out ( string_from `own` )
    : ( @ v ) f \ → v { = out ( string_from `a text long enough for a block of its own` ) }
    ( f )
    : s old ( string_data out )
    ( f )
    ^ ( nurl_str_len old )
}

@ main → i { ( nurl_println_int ( size ) ) ^ 0 }
