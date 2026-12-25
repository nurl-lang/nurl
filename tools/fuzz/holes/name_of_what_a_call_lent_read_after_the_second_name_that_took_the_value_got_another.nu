// name_of_what_a_call_lent_read_after_the_second_name_that_took_the_value_got_another:
// `: ~ H v a  : H y ( id a )  = a ( mk )  = v ( mk )`, then y read: v had the
// value, and gave it up (AGORA-1879).
// map: §2.4, §7.6 | A2 | rejected | - | a store ends the borrows of the value it replaces
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ idh H x → H { ^ x }

@ pick b c H x → H { ? c { ^ x } {} ^ ( mkh 5 ) }

@ f → i { : ~ H a ( mkh 1 ) : ~ H v a : H y ( idh a ) = a ( mkh 9 ) = v ( mkh 8 ) ^ ( ush y ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
