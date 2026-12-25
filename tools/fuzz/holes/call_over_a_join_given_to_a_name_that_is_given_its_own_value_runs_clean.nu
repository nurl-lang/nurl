// call_over_a_join_given_to_a_name_that_is_given_its_own_value_runs_clean: `:
// ~ H z ( idh ? c a ( mkh 2 ) )  = z ( mkh 4 )  ( eath z )`: z owns what it
// was given last, and a what it had (AGORA-1844).
// map: §7.6 | A2 | runs-clean | - | a name given a value of its own hands it on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ idh H x → H { ^ x }

@ f b c → i { : ~ H a ( mkh 1 ) : ~ H z ( idh ? c a ( mkh 2 ) ) = z ( mkh 4 ) ^ ( eath z ) }

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
