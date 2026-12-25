// name_of_what_a_call_lent_reads_on_where_a_second_name_took_the_value_runs_clean:
// `: ~ H v a  : H y ( id a )  = a ( mk )`: v takes the value that the store
// replaces, on every run, and y reads it there. It was refused (AGORA-1879).
// map: §7.6 | A2 | runs-clean | - | a replaced value lives on in the name that took it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ idh H x → H { ^ x }

@ pick b c H x → H { ? c { ^ x } {} ^ ( mkh 5 ) }

@ f → i { : ~ H a ( mkh 1 ) : ~ H v a : H y ( idh a ) = a ( mkh 9 ) ^ + ( ush y ) ( ush v ) }

@ joined b c → i { : ~ H a ( mkh 1 ) : ~ H o ( mkh 2 ) : ~ H v ( mkh 7 ) = v ? c a o = a ( mkh 9 ) ^ ( ush v ) }

@ main → i { ( nurl_println_int ( f ) ) ( nurl_println_int ( joined T ) ) ( nurl_println_int ( joined F ) ) ^ 0 }
