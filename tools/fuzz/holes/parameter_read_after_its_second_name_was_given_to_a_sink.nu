// parameter_read_after_its_second_name_was_given_to_a_sink: `= v a : H z v  (
// eat z )  ( us a )`: z is one more name of the caller's value. The checker
// took z for its owner, since v had owned a value before, and a was read
// after the callee released it (AGORA-1844).
// map: §2.2, §7.6 | A2 | rejected | - | a second name of a second name is a name of the owner
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f H a b c → i { : ~ H v ( mkh 9 ) = v a : H z v : i r ( eath z ) ^ + r ( ush a ) }

@ main → i { ( nurl_println_int ( f ( mkh 1 ) > ( nurl_argc ) 0 ) ) ^ 0 }
