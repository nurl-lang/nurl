// literal_of_what_an_arm_names_of_two_parameters_is_a_lend: `^ @ B { ? c a b
// 1 }`, a and b parameters: the literal is a lend of the caller's, which no
// temporary outlives. The function answered that, and that it had taken both
// over: neither was released (AGORA-1518).
// map: §2.2, §7.6 | A2 | rejected | - | a literal of a borrow is a borrow
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

: B { H f i k }

@ f b c H a H b → B { ^ @ B { ? c a b 1 } }

@ main → i { : B r ( f T ( mkh 1 ) ( mkh 2 ) ) ( nurl_println_int ( ush . r f ) ) ^ 0 }
