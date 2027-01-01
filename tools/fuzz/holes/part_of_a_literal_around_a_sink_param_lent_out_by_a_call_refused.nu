// part_of_a_literal_around_a_sink_param_lent_out_by_a_call_refused: a `sink` parameter in a literal that a call is given, and the call hands back the literal's field
// The literal had not taken the parameter over: the function released it on the way out, and the caller held it (AGORA-2268)
// map: §7.6 | A2 | rejected | - | AGORA-2268: what a call lends out of a parameter the function owns does not outlive the function
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

@ first B b → H { ^ . b f }

@ f sink H a → H { ^ ( first @ B { a } ) }

@ main → i {
    : H y ( f ( mk 5 ) )
    ( nurl_println_int . y n )
    ^ 0
}
