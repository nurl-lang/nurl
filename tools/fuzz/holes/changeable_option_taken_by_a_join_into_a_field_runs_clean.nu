// changeable_option_taken_by_a_join_into_a_field_runs_clean: `= . y f ?? q { T a → a F → ( mk 2 ) }`, `@ EN { V ?? q … }` and `( vec_push v ?? q … )`, q a `: ~ ?H` made by a literal or by a call, given other values of its own
// The payload is q's own on every run, so it goes over with it (AGORA-1487).
// map: §7.6 | A2 | runs-clean | - | AGORA-1487: a payload with no copy taken out of a `: ~` option by a join
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_open 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_open - g_open 1 } }

: B { H f i k }

: | EN { V H W i }

@ mk i n → H { = g_open + g_open 1 ^ @ H { n ( string_from `a string on the heap` ) } }

@ mko i n → ?H { ? > n 0 { ^ @ ?H { T ( mk n ) } } {} ^ @ ?H { F } }

@ field b c → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    ? c { = q ( mko 0 ) } {}
    : ~ B y @ B { ( mk 7 ) 1 }
    = . y f ?? q { T a → a F → ( mk 2 ) }
    ^ . . y f n
}

@ of_a_call b c → i {
    : ~ ? H q ( mko ? c 1 0 )
    : ~ B y @ B { ( mk 7 ) 1 }
    = . y f { ?? q { T a → a F → ( mk 2 ) } }
    ^ . . y f n
}

@ literal b c → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    : EN y @ EN { V ? c ?? q { T a → a F → ( mk 2 ) } ( mk 3 ) }
    ^ ?? y { V h → . h n W n → n }
}

@ pushed b c → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    ? c { = q @ ?H { T ( mk 4 ) } } {}
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ?? q { T a → a F → ( mk 2 ) } )
    ^ . ( vec_at [H] v 0 ) n
}

@ main → i {
    ( nurl_println_int + * 10 ( field T ) ( field F ) )
    ( nurl_println_int + * 10 ( of_a_call T ) ( of_a_call F ) )
    ( nurl_println_int + * 10 ( literal T ) ( literal F ) )
    ( nurl_println_int + * 10 ( pushed T ) ( pushed F ) )
    ( nurl_print `left open: ` )
    ( nurl_println_int g_open )
    ^ 0
}
