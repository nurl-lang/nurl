// parameter_in_a_returned_literal_beside_a_closure_of_its_own_read_after_the_call: `: R r ( clo t 5 )` and then `t`, `clo` handing back `@ R { p \ → i { ^ k } }`: the literal takes t over.
// map: §7.6 | A2 | rejected | - | AGORA-1494: beside a closure's environment, as beside a String of the literal's own, the parameter goes with the literal
$ `stdlib/core/string.nu`

: R { String a ( @ i ) f }

@ clo String p i k → R { ^ @ R { p \ → i { ^ k } } }

@ main → i {
    : String t ( string_from `a text long enough for a block of its own` )
    { : R r ( clo t 5 ) ( nurl_println_int ( string_len . r a ) ) }
    ( nurl_println_int ( string_len t ) )
    ^ 0
}
