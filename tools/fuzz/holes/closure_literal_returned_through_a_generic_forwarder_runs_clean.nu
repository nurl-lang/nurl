// closure_literal_returned_through_a_generic_forwarder_runs_clean: the same through a generic `idg [T] T f → T`.
// Closed: a literal handed to the call a `^` hands back is built as one written in the `^`: its environment owns what the frame releases, and views a parameter the frame borrows.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: the same through a generic `idg [T] T f → T`
$ `stdlib/core/string.nu`

@ idg [T] T f → T { ^ f }

@ mk → ( @ i ) {
    : String s ( string_from `a local string long enough for the heap` )
    ^ ( idg [( @ i )] \ → i { ^ ( string_len s ) } )
}

@ main → i {
    : ( @ i ) f ( mk )
    ( nurl_println_int ( f ) )
    ^ 0
}
