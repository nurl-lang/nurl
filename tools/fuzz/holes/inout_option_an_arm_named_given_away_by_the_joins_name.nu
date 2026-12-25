// inout_option_an_arm_named_given_away_by_the_joins_name: `: ?H z ? c a ( mk
// )  ( eat z )`, a an `inout` option: on the runs c holds the caller's value
// went, and the caller read it after it was released (AGORA-1857).
// map: §2.4, §7.6 | A2 | rejected | - | taken by any name, it is taken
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

@ f b c inout ? H a → i { : ?H z ? c a ( mko 2 ) ^ ( eato z ) }

@ main → i { : ~ ? H p ( mko 1 ) ( nurl_println_int ( f > ( nurl_argc ) 0 p ) ) ( nurl_println_int ( uso p ) ) ^ 0 }
