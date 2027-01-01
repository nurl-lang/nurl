// sink_param_lent_out_of_the_blocks_of_two_arms_refused: both arms of a `?` are blocks that end in a `sink` parameter of a type with no copy; a call lends the choice on, and the function hands that back
// The function released the parameter on the way out, and the caller held it (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: what a call lends out of a parameter the function owns does not outlive the function
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ f sink H a i k → H { ^ ( id [H] ? > k 1 { : i q 1 a } { : i q 2 a } ) }

@ main → i {
    : H y ( f ( mk 5 ) 2 )
    ( nurl_println_int . y n )
    ^ 0
}
