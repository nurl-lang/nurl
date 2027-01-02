// sink_param_in_a_generic_literal_lent_out_in_part_by_a_call_refused: a `sink` parameter in a literal of a generic struct of the program's, given to a call that lends its field
// The struct was read as a handle of the library's, which hides what it holds: the value was released on the way out and used after it
// map: §7.6 | A2 | rejected | - | AGORA-2263: a generic struct is its fields
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: Box1 [A] { A f }

@ first ( Box1 H ) b → H { ^ . b f }

@ f sink H a → H { ^ ( first @ ( Box1 H ) { a } ) }

@ main → i {
    : H y ( f ( mk 5 ) )
    ( nurl_println_int . y n )
    ^ 0
}
