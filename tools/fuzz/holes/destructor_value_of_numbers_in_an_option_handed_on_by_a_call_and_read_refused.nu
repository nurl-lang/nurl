// destructor_value_of_numbers_in_an_option_handed_on_by_a_call_and_read_refused: the same through an option, and the result only read: the destructor ran once, before the value was read (AGORA-2220)
// map: §7.6 | A2 | rejected | - | AGORA-2220: a value that a destructor ends is lent like one that owns memory
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ hand ? H x → ?H { ^ x }

@ mk i n → H { ^ @ H { n } }

@ f H a → ?H { ^ ( hand @ ?H { T a } ) }

@ use ? H x → i { ^ ?? x { T h → . h n F → 0 } }

@ main → i { ( nurl_println_int ( use ( f ( mk 5 ) ) ) ) ^ 0 }
