// payload_of_a_sink_option_read_after_a_joins_binding_of_it_was_handed_on: the arm
// takes the payload out of `w`, a `sink` parameter, and 'eat' takes it over.
// map: §2.2 | A2 | rejected | - | a sink option's payload that an arm names goes with the join's binding (AGORA-1580)
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ + ( string_len . x s ) . x n }

@ eat sink N x → i { ^ ( look x ) }

@ f sink ? N w → i {
    : N e ?? w { T d → d F → ( mk 2 ) }
    : i a ( eat e )
    ^ + a ?? w { T d → ( look d ) F → 0 }
}

@ main → i {
    ( nurl_println_int ( f @ ?N { T ( mk 1 ) } ) )
    ^ 0
}
