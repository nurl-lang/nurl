// closure_literal_returned_through_a_forwarder_runs_clean: a closure literal over a local String, returned through a function that hands its argument back (`^ ( id \ … )`): the environment held only a copy of the handle, the frame released the text, and the caller ran the closure on it.
// Closed: a literal handed to the call a `^` hands back is built as one written in the `^`: its environment owns what the frame releases, and views a parameter the frame borrows.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: a closure literal over a local String, returned through a function that hands its argument back
$ `stdlib/core/string.nu`

@ id ( @ i ) f → ( @ i ) { ^ f }

@ mk → ( @ i ) {
    : String s ( string_from `a local string long enough for the heap` )
    ^ ( id \ → i { ^ ( string_len s ) } )
}

@ main → i {
    : ( @ i ) f ( mk )
    ( nurl_println_int ( f ) )
    ^ 0
}
