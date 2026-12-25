// inout_option_an_arm_named_given_to_a_sink_and_read_by_the_caller: `( eat ?
// c a ( mk ) )`, a an `inout` option: as with `( eat a )`, the caller's place
// is empty after the call until it is given a value again, and may not be
// read (AGORA-1857).
// map: §2.4, §7.6 | A2 | rejected | - | the place is empty until it is given a value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ mko i n → ?H { ^ @ ?H { T ( mkh n ) } }

@ uso ? H h → i { ^ ?? h { T q → ( ush q ) F → 0 } }

@ eato sink ? H h → i { ^ ( uso h ) }

@ f b c inout ? H a → i { ^ ( eato ? c a ( mko 2 ) ) }

@ main → i { : ~ ? H p ( mko 1 ) ( nurl_println_int ( f > ( nurl_argc ) 0 p ) ) ( nurl_println_int ( uso p ) ) ^ 0 }
