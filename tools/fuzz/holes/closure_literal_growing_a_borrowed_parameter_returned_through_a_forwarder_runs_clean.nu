// closure_literal_growing_a_borrowed_parameter_returned_through_a_forwarder_runs_clean: the control: over a parameter the function only borrows the closure still views the caller's Vec, which each run grows.
// (Moved into the environment, or copied, the caller's Vec would stay empty.)
// map: §7.5 | A2 | runs-clean | - | AGORA-1680: the control
$ `stdlib/core/vec.nu`

@ id ( @ i ) f → ( @ i ) { ^ f }

@ mk ( Vec i ) xs → ( @ i ) { ^ ( id \ → i { ( vec_push [i] xs 1 ) ^ ( vec_len [i] xs ) } ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    : ( @ i ) f ( mk v )
    ( nurl_println_int ( f ) )
    ( nurl_println_int ( f ) )
    ( nurl_println_int ( vec_len [i] v ) )
    ^ 0
}
