// two_closure_literals_over_one_local_returned_through_a_pick_runs_clean: two literals over one local, one of them handed back: each environment owns a text of its own.
// Closed: a literal handed to the call a `^` hands back is built as one written in the `^`: its environment owns what the frame releases, and views a parameter the frame borrows.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: two literals over one local, one of them handed back
$ `stdlib/core/string.nu`

@ pick b k ( @ i ) f ( @ i ) g → ( @ i ) { ? k { ^ f } {} ^ g }

@ mk → ( @ i ) {
    : String s ( string_from `a local string long enough for the heap` )
    ^ ( pick F \ → i { ^ ( string_len s ) } \ → i { ^ + ( string_len s ) 1 } )
}

@ main → i {
    : ( @ i ) f ( mk )
    ( nurl_println_int ( f ) )
    ^ 0
}
