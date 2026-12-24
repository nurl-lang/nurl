// closure_literal_over_a_sink_parameter_returned_through_a_forwarder_runs_clean: the same over a parameter the function takes over.
// Closed: a literal handed to the call a `^` hands back is built as one written in the `^`: its environment owns what the frame releases, and views a parameter the frame borrows.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: the same over a parameter the function takes over
$ `stdlib/core/string.nu`

@ id ( @ i ) f → ( @ i ) { ^ f }

@ mk sink String s → ( @ i ) { ^ ( id \ → i { ^ ( string_len s ) } ) }

@ main → i {
    : ( @ i ) f ( mk ( string_from `a text handed over, long enough for the heap` ) )
    ( nurl_println_int ( f ) )
    ^ 0
}
