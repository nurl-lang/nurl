// parameter_in_a_literal_its_callee_only_reads_runs_clean: `( rd @ B { a 1 }
// )`, a a parameter with no copy: the function keeps a where the callee keeps
// the literal, and leaves it with its caller where the callee only reads it.
// It said "kept" whatever the callee did, and a temporary its caller passed
// was released by nobody (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | a field goes where its literal goes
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

: B { H f i k }
: BO { ? H f i k }

@ rd B w → i { ^ ( ush . w f ) }

@ rdo BO w → i { ^ ( uso . w f ) }

@ reads H a → i { ^ ( rd @ B { a 1 } ) }

@ reado ? H a → i { ^ ( rdo @ BO { a 1 } ) }

@ later H a → i { ^ ( rd2 @ B { a 1 } ) }

@ rd2 B w → i { ^ ( ush . w f ) }

@ gives H a → i { ^ ( take @ B { a 1 } ) }

@ take sink B w → i { ^ ( ush . w f ) }

@ keeps H a → i { : ( Vec B ) y ( vec_new [B] ) ( vec_push [B] y @ B { a 1 } ) ^ ( vec_len [B] y ) }

@ main → i {
    ( nurl_println_int ( reads ( mkh 1 ) ) )
    ( nurl_println_int ( reado ( mko 2 ) ) )
    ( nurl_println_int ( later ( mkh 3 ) ) )
    ( nurl_println_int ( gives ( mkh 4 ) ) )
    ( nurl_println_int ( keeps ( mkh 5 ) ) )
    : H p ( mkh 6 )
    ( nurl_println_int + ( reads p ) ( ush p ) )
    ^ 0
}
