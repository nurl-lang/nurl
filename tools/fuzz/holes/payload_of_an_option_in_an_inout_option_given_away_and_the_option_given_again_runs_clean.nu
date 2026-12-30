// payload_of_an_option_in_an_inout_option_given_away_and_the_option_given_again_runs_clean: AGORA-2148 — the same of an option in an option.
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

: | EN { HasX X NoX }
: W3 { X x String s }

@ eatw sink W w → i { ^ . . w x n }

@ eate sink EN e → i { ^ 0 }

@ eat3 sink W3 e → i { ^ 0 }

@ eato sink ? X e → i { ^ 0 }

@ run b c b d ( Vec X ) v inout ?? X o → v { ?? o { T q → ?? q { T p → { : ~ X b p ? d { ( eat b ) } {} } F → {} } F → {} } = o @ ?? X { T @ ?X { T ( mk 50 ) } } }

@ report → v {
    ? != g_d g_m { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
    = g_d 0 = g_m 0
}

@ one b c b d → v { { : ( Vec X ) v ( vec_new [X] ) : ~ ?? X o @ ?? X { T @ ?X { T ( mk 100 ) } } ( run c d v o ) } ( report ) }

@ main → i { ( one T T ) ( one F T ) ( one T F ) ( one F F ) ^ 0 }
