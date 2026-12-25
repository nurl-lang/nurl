// parameter_read_after_a_name_that_was_its_on_one_path_was_given_away: `? c {
// = v a } {}  ( eat v )  ( us a )`: on the path of the `=`, the value given
// away was the parameter's (AGORA-1844).
// map: §2.2, §7.6 | A2 | rejected | - | the owner is moved on the path where the name was its
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f H a b c → i { : ~ H v ( mkh 9 ) ? c { = v a } {} : i r ( eath v ) ^ + r ( ush a ) }

@ main → i { ( nurl_println_int ( f ( mkh 1 ) > ( nurl_argc ) 0 ) ) ^ 0 }
