// sink_parameter_read_after_a_joins_binding_of_it_was_handed_on: where `c` holds
// `e` is `q`, which this function has. 'eat' takes it over, and `q` reads what it
// released.
// map: §2.2 | A2 | rejected | - | a sink parameter that an arm names goes with the join's binding, `: ~` too (AGORA-1580)
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ + ( string_len . x s ) . x n }

@ eat sink N x → i { ^ ( look x ) }

@ f b c sink N q → i {
    : ~ N e ? c q ( mk 2 )
    : i a ( eat e )
    ^ + a ( look q )
}

@ main → i {
    ( nurl_println_int ( f T ( mk 1 ) ) )
    ( nurl_println_int ( f F ( mk 1 ) ) )
    ^ 0
}
