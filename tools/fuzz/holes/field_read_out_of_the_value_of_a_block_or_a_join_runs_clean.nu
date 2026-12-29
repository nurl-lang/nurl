// field_read_out_of_the_value_of_a_block_or_a_join_runs_clean: AGORA-1979 — a field read out of a value that a block, a `?`, a `??`, a `\` or a slice's literal makes, `. ? c { ( mk 1 ) } { ( mk 2 ) } n`: only a call in that place left a value the read releases. Leak, and the destructor never ran.
// map: §7.6 | B | runs-clean | - | AGORA-1979: the object of a field read is released after it on the runs on which it is the read's own, whatever made it
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: P { String t i n }

: H { String t i n }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

: C { ( @ i ) f i n }

@ text → String { ^ ( string_from `a string that is long enough` ) }

@ mk i n → P { ^ @ P { ( text ) n } }

@ mkh i n → H { : String t ( text ) = g_made + g_made ( string_len t ) ^ @ H { t n } }

@ mkc i n → C { : String w ( text ) ^ @ C { \ → i { ^ ( string_len w ) } n } }

@ try i k → !P i { ? > k 1 { ^ @ !P i { T ( mk k ) } } {} ^ @ !P i { F 5 } }

@ of_a_block i k → i { ^ . { ( mk k ) } n }

@ of_a_choice i k → i { ^ . ? > k 1 { ( mkh k ) } { ( mkh 0 ) } n }

@ of_a_match ? P o i k → i { ^ . ?? o { T x → x F → ( mk k ) } n }

// …`a` stays the caller's.
@ on_some_runs i k H a → i { ^ . ? > k 1 { a } { ( mkh 9 ) } n }

@ text_of_one i k P a → String { ^ . ? > k 1 a ( mk 2 ) t }

@ of_a_try i k → !i i { ^ @ !i i { T . \ ( try k ) n } }

@ in_a_loop → i { : ~ i r 0 : ~ i k 0 ~ < . { ( mkh k ) } n 3 { = r + r . { ( mkh k ) } n = k + k 1 } ^ r }

@ main → i {
    ( nurl_println_int + ( of_a_block 3 ) ( of_a_choice 3 ) )
    ( nurl_println_int + ( of_a_match @ ?P { F } 4 ) ( of_a_match @ ?P { T ( mk 5 ) } 4 ) )
    {
        : H a ( mkh 7 )
        ( nurl_println_int + ( on_some_runs 3 a ) ( on_some_runs 0 a ) )
        ( nurl_println ( string_data . a t ) )
    }
    : P p ( mk 1 )
    ( nurl_println ( string_data ( text_of_one 3 p ) ) )
    ( nurl_println ( string_data ( text_of_one 0 p ) ) )
    ( nurl_println ( string_data . p t ) )
    ( nurl_println_int ?? ( of_a_try 3 ) { T x → x F e → e } )
    ( nurl_println_int ?? ( of_a_try 0 ) { T x → x F e → e } )
    ( nurl_println_int ( in_a_loop ) )
    : ( @ i ) f . { ( mkc 1 ) } f
    ( nurl_println_int + ( f ) . [String | ( text )] length )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
    ^ 0
}
