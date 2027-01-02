// sink_param_lent_out_through_two_calls_refused: a `sink` parameter of a type with no copy goes through two calls that lend it on, and the function hands that back
// The function released the parameter on the way out, and the caller held it (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: what a call lends out of a parameter the function owns does not outlive the function
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ lend H a → H { ^ ( id [H] a ) }

@ f sink H a → H { ^ ( id [H] ( lend a ) ) }

@ main → i {
    : H y ( f ( mk 5 ) )
    ( nurl_println_int . y n )
    ^ 0
}
