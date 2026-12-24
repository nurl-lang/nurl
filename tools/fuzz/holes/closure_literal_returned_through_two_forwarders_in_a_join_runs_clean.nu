// closure_literal_returned_through_two_forwarders_in_a_join_runs_clean: the same through two calls, in an arm of the join the `^` hands back.
// Closed: a literal handed to the call a `^` hands back is built as one written in the `^`: its environment owns what the frame releases, and views a parameter the frame borrows.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: the same through two calls, in an arm of the join the `^` hands back
$ `stdlib/core/string.nu`

@ id ( @ i ) f → ( @ i ) { ^ f }

@ mk b k → ( @ i ) {
    : String s ( string_from `a local string long enough for the heap` )
    ^ ? k ( id ( id \ → i { ^ ( string_len s ) } ) ) \ → i { ^ 0 }
}

@ main → i {
    : ( @ i ) f ( mk T )
    ( nurl_println_int ( f ) )
    ^ 0
}
