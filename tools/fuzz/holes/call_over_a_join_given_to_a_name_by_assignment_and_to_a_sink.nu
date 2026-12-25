// call_over_a_join_given_to_a_name_by_assignment_and_to_a_sink: `: ~ H z (
// mkh 3 ) = z ( idh ? c a ( mkh 2 ) )  ^ ( eath z )`: on the runs c holds z
// is a, which a still owns, and both released it. An immutable z was refused;
// one that may change, given it by `=`, was not (AGORA-1844).
// map: §7.6 | A2 | rejected | - | what a call lent on some runs is not given away
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ idh H x → H { ^ x }

@ f b c → i { : ~ H a ( mkh 1 ) : ~ H z ( mkh 3 ) = z ( idh ? c a ( mkh 2 ) ) ^ ( eath z ) }

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
