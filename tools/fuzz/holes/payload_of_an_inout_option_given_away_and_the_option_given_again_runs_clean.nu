// payload_of_an_inout_option_given_away_and_the_option_given_again_runs_clean: AGORA-2148 — `?? o { T p → { ( eat p ) } F → {} } = o …`, `o` an `inout` option of a value with no copy: the `=` released the payload that `eat` had released. Destructor twice.
// map: §7.6 | A2 | runs-clean | - | AGORA-2148: a payload that leaves the option of an `inout` parameter leaves it empty
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: X { i n }
: ~ i g_d 0

% Drop X { @ drop X x → v { = g_d + g_d . x n } }

: ~ i g_m 0

@ mk i n → X { = g_m + g_m n ^ @ X { n } }

@ eat sink X x → i { ^ . x n }

@ non → ?X { ^ @ ?X { F } }

@ som i n → ?X { ^ @ ?X { T ( mk n ) } }

: W { X x }
: | En { Has X No }
: | OE { Has2 ? X No2 }

@ mw i n → W { ^ @ W { ( mk n ) } }

@ run b c b d ( Vec X ) v inout ? X o → v { ?? o { T p → { ? d { ( eat p ) } {} } F → {} } = o ( som 50 ) }

@ report → v {
    ? != g_d g_m { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
    = g_d 0 = g_m 0
}

@ one b c b d → v { { : ( Vec X ) v ( vec_new [X] ) : ~ ? X o ( som 100 ) ( run c d v o ) } ( report ) }

@ main → i { ( one T T ) ( one F T ) ( one T F ) ( one F F ) ^ 0 }
