// changeable_name_of_a_parameter_with_no_copy_beside_a_value_of_the_literals_own_refused: AGORA-2005 — a `: ~` name of a parameter with no copy in a returned literal that makes a value of its own, `: ~ H m a ^ @ B2 { m ( mk 9 ) }`: accepted, and the literal was handed back as a lend, so its own field was released by no one. Beside the parameter by its own name, `@ B3 { m a ( mk 9 ) }`, the value was released twice.
// map: §7.6 | B | rejected | - | AGORA-2005: a literal that holds a value of its own beside any it only borrows that cannot be copied, a part of a parameter or a changeable name of one, is refused
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: B2 { H f H g }

@ mk i n → H { ^ @ H { n ( string_from `a string that is long enough` ) } }

@ f H a → B2 { : ~ H m a ^ @ B2 { m ( mk 9 ) } }

@ main → i { : H p ( mk 1 ) : B2 z ( f p ) ( nurl_println_int . . z g n ) ^ 0 }
