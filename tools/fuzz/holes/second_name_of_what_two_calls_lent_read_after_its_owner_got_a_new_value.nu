// second_name_of_what_two_calls_lent_read_after_its_owner_got_a_new_value: `:
// H v ( id ( pick c a ) )  : H z v  = a ( mk )`, then z read: the name reads
// what `a` had, which goes with the new value; the check had it handed to z,
// and the code did not (AGORA-1879).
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

@ f b c → i { : ~ H a ( mkh 1 ) : H v ( idh ( pick c a ) ) : H z v = a ( mkh 9 ) ^ ( ush z ) }

@ main → i { ( nurl_println_int ( f T ) ) ^ 0 }
