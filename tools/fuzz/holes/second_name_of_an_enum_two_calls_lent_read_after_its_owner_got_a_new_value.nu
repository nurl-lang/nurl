// second_name_of_an_enum_two_calls_lent_read_after_its_owner_got_a_new_value:
// the same with an enum that holds a value with a destructor: the name reads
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

: | G { Full H Bare i }

@ mkg i n → G { ^ @ G { Full ( mkh n ) } }

@ usg G x → i { ^ ?? x { Full h → ( ush h ) Bare k → k } }

@ idg G x → G { ^ x }

@ pickg b c G x → G { ? c { ^ x } {} ^ ( mkg 5 ) }

@ f b c → i { : ~ G a ( mkg 1 ) : G v ( pickg c ( idg a ) ) : G z v = a ( mkg 9 ) ^ ( usg z ) }

@ main → i { ( nurl_println_int ( f T ) ) ^ 0 }
