// inout_option_an_arm_named_given_to_a_sink_and_refilled_runs_clean: …and
// given a value again, its place is the caller's to read (AGORA-1857).
// map: §2.4, §7.6 | A2 | runs-clean | - | given a value, the place may be read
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

@ f b c inout ? H a → i { : i r ( eato ? c a ( mko 2 ) ) = a ( mko 5 ) ^ r }

@ main → i {
    : ~ ? H p ( mko 1 )
    ( nurl_println_int ( f > ( nurl_argc ) 0 p ) ) ( nurl_println_int ( uso p ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 p ) ) ( nurl_println_int ( uso p ) )
    ^ 0
}
