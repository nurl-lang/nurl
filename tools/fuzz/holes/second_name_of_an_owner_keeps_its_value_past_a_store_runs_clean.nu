// second_name_of_an_owner_keeps_its_value_past_a_store_runs_clean: `: ~ H v a
// : H z v  = a ( mk )`: z is handed the value that the store replaces, and
// reads it on (AGORA-1879 refuses only a name of what a call lent).
// map: §7.6 | A2 | runs-clean | - | a replaced value goes to the name that holds it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f → i { : ~ H a ( mkh 1 ) : ~ H v a : H z v = a ( mkh 9 ) ^ + ( ush z ) ( ush a ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
