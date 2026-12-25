// one_of_two_parameters_given_away_by_a_closure: `= v ? c a o : H z v`, a and
// o parameters, z given away by a closure: the environment has one drop flag
// to reach, and which of the two the value is no flag says. Both were
// released, or neither (AGORA-1844).
// map: §2.2, §7.5 | A2 | rejected | - | one drop flag cannot say which of two went
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f b c H a H o → i { : ~ H v ( mkh 9 ) = v ? c a o : H z v : ( @ i ) g \ → i { ^ ( eath z ) } ^ ( g ) }

@ main → i { ( nurl_println_int ( f > ( nurl_argc ) 0 ( mkh 1 ) ( mkh 2 ) ) ) ^ 0 }
