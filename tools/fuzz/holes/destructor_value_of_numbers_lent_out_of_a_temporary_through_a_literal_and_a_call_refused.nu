// destructor_value_of_numbers_lent_out_of_a_temporary_through_a_literal_and_a_call_refused: a temporary of a type with a destructor and nothing but numbers, given to a function that puts it into a literal and hands that on through a call; the result goes to a `sink` parameter
// Nothing was recorded as lent, since the value holds no address: the temporary's destructor ran after the call, and the callee's ran it again (AGORA-2220)
// map: §7.6 | A2 | rejected | - | AGORA-2220: a value that a destructor ends is lent like one that owns memory
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

@ hand B x → B { ^ x }

@ f H a → B { ^ ( hand @ B { a } ) }

@ use sink B x → i { ^ . . x f n }

@ main → i { ( nurl_println_int ( use ( f ( mk 5 ) ) ) ) ^ 0 }
