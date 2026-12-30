// changeable_name_of_a_value_that_may_have_nothing_to_tell_it_by_given_away_runs_clean: AGORA-2049 — a `: ~` name of an enum with a `% Drop` that has a variant of numbers beside one that owns a buffer, of an option of a value that owns no memory, or of a struct of a vector: on the runs it had no address to compare, its value was given away and released by its owner as well. Destructor run twice.
// map: §7.6 | B | runs-clean | - | AGORA-2049: a value that may lack a key on some run is told by all of its parts, the lanes of a vector and the slots of a variant too
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: | E { Num i Txt String }

@ of_e E e → i { ^ ?? e { Num n → n Txt t → ( string_len t ) } }

% Drop E { @ drop E e → v { = g_gone + g_gone ( of_e e ) } }

: N { i n }

% Drop N { @ drop N h → v { = g_gone + g_gone . h n } }

: V { v128 v }

@ of_v V x → i { ^ # i ( nurl_v128_get32 . x v 0 ) }

% Drop V { @ drop V x → v { = g_gone + g_gone ( of_v x ) } }

@ num i n → E { = g_made + g_made n ^ @ E { Num n } }

@ txt → E { = g_made + g_made 12 ^ @ E { Txt ( string_from `twelve chars` ) } }

@ opt i n → ?N { = g_made + g_made n ^ @ ?N { T @ N { n } } }

@ vec i n → V { = g_made + g_made n ^ @ V { ( nurl_v128_set32 n 0 0 0 ) } }

@ eat_e sink E e → i { ^ ( of_e e ) }

@ eat_o sink ? N o → i { ^ ?? o { T h → . h n F → 0 } }

@ eat_v sink V x → i { ^ ( of_v x ) }

@ an_enum b c E a E o → i { : ~ E b a ? c { = b o } {} : E z ? c b b ^ ( eat_e z ) }

@ an_option b c ? N a → i { : ~ ? N b ( opt 5 ) ? c { = b a } {} ^ ( eat_o a ) }

@ a_vector b c V a V o → i { : ~ V b a ? c { = b o } {} : V z ? c b b ^ ( eat_v z ) }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ main → i {
    ( report ( an_enum T ( num 3 ) ( num 7 ) ) 7 )
    ( report ( an_enum F ( num 3 ) ( num 7 ) ) 3 )
    ( report ( an_enum T ( num 3 ) ( txt ) ) 12 )
    ( report ( an_enum F ( num 7 ) ( num 7 ) ) 7 )
    ( report ( an_option T ( opt 2 ) ) 2 )
    ( report ( an_option F ( opt 2 ) ) 2 )
    ( report ( a_vector T ( vec 3 ) ( vec 7 ) ) 7 )
    ( report ( a_vector F ( vec 3 ) ( vec 7 ) ) 3 )
    ^ 0
}
