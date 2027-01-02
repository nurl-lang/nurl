// part_of_a_param_chosen_by_an_arm_in_a_literal_given_to_a_call_refused: a literal given to a call holds a field of a parameter that a `?` chooses
// The literal was released after the call, and the parameter's owner released the field again (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a literal takes over what it names, and a part of a parameter is not the function's to give
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

@ rd B x → i { ^ . . x f n }

@ f B a i k → i { ^ ( rd @ B { ? > k 1 . a f . a f } ) }

@ main → i {
    : B b @ B { ( mk 5 ) }
    ( nurl_println_int ( f b 2 ) )
    ^ 0
}
