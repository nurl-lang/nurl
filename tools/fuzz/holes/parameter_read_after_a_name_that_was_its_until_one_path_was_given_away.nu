// parameter_read_after_a_name_that_was_its_until_one_path_was_given_away: `:
// ~ H v a  ? c { = v ( mk ) } {} : H z v  ( eat z )  ( us a )`: the same the
// other way round (AGORA-1844).
// map: §2.2, §7.6 | A2 | rejected | - | the owner is moved on the path where the name was itsthe owner is moved on the path where the name was its
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f H a b c → i { : ~ H v a ? c { = v ( mkh 9 ) } {} : H z v : i r ( eath z ) ^ + r ( ush a ) }

@ main → i { ( nurl_println_int ( f ( mkh 1 ) > ( nurl_argc ) 0 ) ) ^ 0 }
