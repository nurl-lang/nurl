// parameter_with_no_copy_in_a_literal_a_callee_hands_back_runs_clean: AGORA-2005 — a parameter with no copy named in a literal given to a call that hands the literal back, `@ f sink H a → B { ^ ( hand @ B { a 1 } ) }`: the function released the value it handed back. Use after free. The same of an `in` parameter beside a value the literal made, `@ B2 { a ( mk 9 ) }`, by its own name and by a second one.
// map: §7.6 | B | runs-clean | - | AGORA-2005: a parameter with no copy goes with the literal it is named in where the callee hands that back and it is a `sink` one or the literal holds a value of its own beside it
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: H { i n String t }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

@ mk i n → H { : String t ( string_from `a string that is long enough` ) = g_made + g_made ( string_len t ) ^ @ H { n t } }

: B { H f i k }

: B2 { H f H g }

@ hand B x → B { ^ x }

@ hand2 B2 x → B2 { ^ x }

@ hand_named B2 x → B2 { : B2 y x ^ y }

@ hand_some b c B2 x → B2 { ? c { ^ x } {} ^ @ B2 { ( mk 5 ) ( mk 6 ) } }

@ of_a_sink sink H a → B { ^ ( hand @ B { a 1 } ) }

@ of_its_name sink H a → B { : H b a ^ ( hand @ B { b 1 } ) }

@ of_a_locals_name i n → B { : H l ( mk n ) : H m l : B z ( hand @ B { m 1 } ) ^ z }

@ beside_one sink H a → B2 { : B2 z ( hand2 @ B2 { a ( mk 9 ) } ) ^ z }

@ of_an_in H a → B2 { ^ ( hand2 @ B2 { a ( mk 9 ) } ) }

@ of_an_ins_name H a → B2 { : H b a ^ ( hand_named @ B2 { b ( mk 9 ) } ) }

@ on_some_runs b c H a → B2 { ^ ( hand_some c @ B2 { a ( mk 9 ) } ) }

@ named H a → B2 { ^ ( hand2 x : @ B2 { a ( mk 9 ) } ) }

@ hand_k B2 x i k → B2 { ^ x }

@ out_of_order H a → B2 { ^ ( hand_k k : 1 x : @ B2 { a ( mk 9 ) } ) }

@ hand_opt ? B2 x → ?B2 { ^ x }

@ in_an_option H a → ?B2 { ^ ( hand_opt @ ?B2 { T @ B2 { a ( mk 9 ) } } ) }

@ sum B2 z → i { ^ + . . z f n . . z g n }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ main → i {
    { : B z ( of_a_sink ( mk 1 ) ) ( nurl_println_int . . z f n ) }
    ( report 0 0 )
    { : H p ( mk 2 ) : B z ( of_its_name p ) ( nurl_println_int . . z f n ) }
    ( report 0 0 )
    { : B z ( of_a_locals_name 3 ) ( nurl_println_int . . z f n ) }
    ( report ( sum ( beside_one ( mk 4 ) ) ) 13 )
    { : H p ( mk 5 ) ( nurl_println_int ( sum ( of_an_in p ) ) ) }
    ( report 0 0 )
    { : H p ( mk 6 ) ( nurl_println_int ( sum ( of_an_ins_name p ) ) ) }
    ( report 0 0 )
    { : H p ( mk 7 ) ( nurl_println_int ( sum ( on_some_runs T p ) ) ) }
    ( report 0 0 )
    { : H p ( mk 7 ) ( nurl_println_int ( sum ( on_some_runs F p ) ) ) }
    ( report 0 0 )
    { : H p ( mk 8 ) ( nurl_println_int ( sum ( named p ) ) ) }
    ( report 0 0 )
    { : H p ( mk 8 ) ( nurl_println_int ( sum ( out_of_order p ) ) ) }
    ( report 0 0 )
    { : H p ( mk 8 ) ( nurl_println_int ?? ( in_an_option p ) { T z → ( sum z ) F → 0 } ) }
    ( report 0 0 )
    ^ 0
}
