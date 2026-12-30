// changeable_name_of_an_options_payload_given_another_on_some_runs_and_pushed_runs_clean: AGORA-2113 — `?? o { T p → { : ~ X b p ? c { = b ( mk ) } {} ( vec_push [X] v b ) } … }`, `o` a parameter's option (or result, at any depth) of a value with no copy: the function gave the payload away on the runs the `=` did not happen, and its summary did not say that it takes `o` over. The caller released it as well. Use after free.
// map: §7.6 | A2 | runs-clean | - | AGORA-2113: a name that owns its value on some runs stands on the others for the payload of a parameter's option as it does for a parameter
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0

: ~ i g_gone 0

: X { i n String t }

% Drop X { @ drop X h → v { = g_gone + g_gone ( string_len . h t ) } }

@ mk i n → X { : String t ( string_from `a string that is long enough` ) = g_made + g_made ( string_len t ) ^ @ X { n t } }

@ of_an_option b c ? X o → i {
    : ( Vec X ) v ( vec_new [X] )
    ?? o { T p → { : ~ X b p ? c { = b ( mk 5 ) } {} ( vec_push [X] v b ) } F → {} }
    ^ ? > ( vec_len [X] v ) 0 . ( vec_at [X] v 0 ) n 0
}

@ of_a_result b c ! X i o → i {
    : ( Vec X ) v ( vec_new [X] )
    ?? o { T p → { : ~ X b p ? c { = b ( mk 6 ) } {} ( vec_push [X] v b ) } F e → {} }
    ^ ? > ( vec_len [X] v ) 0 . ( vec_at [X] v 0 ) n 0
}

@ deeper b c ?? X o → i {
    : ( Vec X ) v ( vec_new [X] )
    ?? o { T g → { ?? g { T p → { : ~ X b p ? c { = b ( mk 7 ) } {} ( vec_push [X] v b ) } F → {} } } F → {} }
    ^ ? > ( vec_len [X] v ) 0 . ( vec_at [X] v 0 ) n 0
}

@ all b c → i {
    : ~ i r 0
    { : ?X q @ ?X { T ( mk 1 ) } = r + r ( of_an_option c q ) }
    { : !X i q @ !X i { T ( mk 2 ) } = r + r ( of_a_result c q ) }
    { : ?? X q @ ?? X { T @ ?X { T ( mk 3 ) } } = r + r ( deeper c q ) }
    { : ?X q @ ?X { F } = r + r ( of_an_option c q ) }
    ^ r
}

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ main → i { ( report ( all T ) 18 ) ( report ( all F ) 6 ) ^ 0 }
