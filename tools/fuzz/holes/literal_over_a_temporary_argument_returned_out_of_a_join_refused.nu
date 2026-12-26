// literal_over_a_temporary_argument_returned_out_of_a_join_refused: `( f T ( mk 1 ) ( mk 2 ) )`, where f is `^ ? c @ B { p 1 } @ B { q 1 }`: the result would borrow a temporary that ends with the call.
// Closes AGORA-1861: the temporary the literal did not take leaked.
// map: §7.6 | A2 | rejected | - | the result of a call may borrow a temporary argument that has no copy, through a literal in an arm the function returns
$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ f b c K p K q → B { ^ ? c @ B { p 1 } @ B { q 1 } }

@ main → i { : B b ( f T ( mk 1 ) ( mk 2 ) ) ^ - . . b k n 1 }
