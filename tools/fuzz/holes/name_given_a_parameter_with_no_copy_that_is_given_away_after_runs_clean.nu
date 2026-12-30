// name_given_a_parameter_with_no_copy_that_is_given_away_after_runs_clean: AGORA-2049 — an `=` that gives a `: ~` name the value of a parameter with no copy, `: ~ H b ( mk 5 ) = b a ( eat a )`: the name took the ownership flag from the parameter, and released on the way out what had been given away by the parameter's name. Use after free.
// map: §7.6 | B | runs-clean | - | AGORA-2049: a name that an `=` gives a parameter its function only borrows is a cursor over it, as a name declared with it is: the parameter keeps the ownership flag
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: H { i n String t }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

@ mk i n → H { : String t ( string_from `a string that is long enough` ) = g_made + g_made ( string_len t ) ^ @ H { n t } }

@ eat sink H x → i { ^ . x n }

@ given H a → i { : ~ H b ( mk 5 ) = b a ^ ( eat a ) }

@ given_on_some_runs b c H a → i { : ~ H b ( mk 5 ) ? c { = b a } {} ^ ( eat a ) }

@ by_a_join b c H a H o → i { : ~ H b a = b o : H z ? c b o ^ ( eat z ) }

@ in_a_loop H a → i { : ~ H b ( mk 5 ) : ~ i k 0 ~ < k 2 { ? == k 1 { = b a } {} = k + k 1 } ^ ( eat a ) }

@ given_twice b c H a H o → i { : ~ H b ( mk 5 ) = b a = b o : H z ? c b a ^ ( eat z ) }

@ opt i n → ?H { ^ @ ?H { T ( mk n ) } }

@ eat_o sink ? H o → i { ^ ?? o { T h → . h n F → 0 } }

@ an_option ? H a → i { : ~ ? H b ( opt 5 ) = b a ^ ( eat_o a ) }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ main → i {
    ( report ( given ( mk 1 ) ) 1 )
    ( report ( given_on_some_runs T ( mk 2 ) ) 2 )
    ( report ( given_on_some_runs F ( mk 2 ) ) 2 )
    ( report ( by_a_join T ( mk 1 ) ( mk 2 ) ) 2 )
    ( report ( by_a_join F ( mk 1 ) ( mk 2 ) ) 2 )
    ( report ( an_option ( opt 4 ) ) 4 )
    ( report ( in_a_loop ( mk 3 ) ) 3 )
    ( report ( given_twice T ( mk 1 ) ( mk 2 ) ) 2 )
    ( report ( given_twice F ( mk 1 ) ( mk 2 ) ) 1 )
    ^ 0
}
