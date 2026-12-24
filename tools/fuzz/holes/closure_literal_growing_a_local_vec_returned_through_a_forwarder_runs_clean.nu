// closure_literal_growing_a_local_vec_returned_through_a_forwarder_runs_clean: the same with a Vec the closure grows, run twice.
// Closed: a literal handed to the call a `^` hands back is built as one written in the `^`: its environment owns what the frame releases, and views a parameter the frame borrows.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: the same with a Vec the closure grows, run twice
$ `stdlib/core/vec.nu`

@ id ( @ i ) f → ( @ i ) { ^ f }

@ mk → ( @ i ) {
    : ( Vec i ) v ( vec_new [i] )
    ^ ( id \ → i { ( vec_push [i] v 2 ) ^ ( vec_len [i] v ) } )
}

@ main → i {
    : ( @ i ) f ( mk )
    ( nurl_println_int ( f ) )
    ( nurl_println_int ( f ) )
    ^ 0
}
