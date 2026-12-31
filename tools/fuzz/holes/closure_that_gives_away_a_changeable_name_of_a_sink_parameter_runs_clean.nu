// closure_that_gives_away_a_changeable_name_of_a_sink_parameter_runs_clean: AGORA-2071 — `: ~ H b a  ? c { = b o } {}  : ( @ i ) g \ → i { ^ ( eat b ) }  ( g )`, `a` and `o` `sink` parameters: on the runs of a's value the closure stopped at its first run, "a closure that gave away a value it captured was run again". No memory was touched.
// map: §7.5 | A2 | runs-clean | - | AGORA-2071: a name taken by pointer has its value from its owner before a closure that gives it away is made
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_m 0
: ~ i g_g 0
: H { i n String t }

% Drop H { @ drop H h → v { = g_g + g_g . h n } }

: N { i n }

% Drop N { @ drop N h → v { = g_g + g_g . h n } }

@ mkH i n → H { = g_m + g_m n ^ @ H { n ( string_from `a heap string for this one` ) } }

@ mkN i n → N { = g_m + g_m n ^ @ N { n } }

@ eatH sink H x → i { ^ . x n }

@ eatN sink N x → i { ^ . x n }

@ idH H x → H { ^ x }

@ idN N x → N { ^ x }

@ rdH H x → i { ^ . x n }

@ rdN N x → i { ^ . x n }

@ run1 ( @ i ) f → i { ^ ( f ) }

@ of_the_other b c b d sink H a sink H o → i { : ~ i r 0 : ~ H b a ? c { = b o } {} : ( @ i ) g \ → i { ^ ( eatH b ) } = r ( g ) ^ r }

@ of_a_new_one b c b d sink H a sink H o → i { : ~ i r 0 : ~ H b a ? c { = b ( mkH 9 ) } {} : ( @ i ) g \ → i { ^ ( eatH b ) } = r ( g ) ^ r }

@ given_back b c b d sink H a sink H o → i { : ~ i r 0 : ~ H b a ? c { = b o = b a } {} : ( @ i ) g \ → i { ^ ( eatH b ) } = r ( g ) ^ r }

@ run_by_another b c b d sink H a sink H o → i { : ~ i r 0 { : ~ H b a ? c { = b o } {} : ( @ i ) g \ → i { ^ ( eatH b ) } = r ( run1 g ) } ^ r }

@ not_always_run b c b d sink H a sink H o → i { : ~ i r 0 : ~ H b a ? c { = b o } {} : ( @ i ) g \ → i { ^ ( eatH b ) } ? d { = r ( g ) } {} ^ r }

@ never_run b c b d sink H a sink H o → i { : ~ i r 0 : ~ H b a ? c { = b o } {} : ( @ i ) g \ → i { ^ ( eatH b ) } ^ r }

@ report → v {
    ? != g_g g_m { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
    = g_g 0 = g_m 0
}

@ all b c b d → v {
    { : i r ( of_the_other c d ( mkH 1 ) ( mkH 2 ) ) } ( report )
    { : i r ( of_a_new_one c d ( mkH 1 ) ( mkH 2 ) ) } ( report )
    { : i r ( given_back c d ( mkH 1 ) ( mkH 2 ) ) } ( report )
    { : i r ( run_by_another c d ( mkH 1 ) ( mkH 2 ) ) } ( report )
    { : i r ( not_always_run c d ( mkH 1 ) ( mkH 2 ) ) } ( report )
    { : i r ( never_run c d ( mkH 1 ) ( mkH 2 ) ) } ( report )
}

@ main → i { ( all T T ) ( all F T ) ( all T F ) ( all F F ) ^ 0 }
