// raw_string_nobody_takes_is_released_runs_clean: a call that hands back a raw string its caller owns - always, or on some runs - as a statement, in a then arm, an else arm, a bare block, a loop, a match arm, a closure's body
// Closed (agora #1491): the statement, the arm or the block that nothing takes a value from releases the string, by its guard where the call owns it on some runs.
// main e08a59649: LeakSanitizer: every one of them leaked.
// map: §1 | A1 | runs-clean | - | agora #1491: a discarded raw string
$ `stdlib/core/string.nu`

@ f s x → s { ^ ( nurl_str_cat x ` is a string of its own` ) }

@ g i k s x → s { ? > k 0 { ^ ( nurl_str_cat x ` is a string of its own` ) } {} ^ x }

@ go b c ? i o → v {
    ( f `a` )
    ( g 1 `a` )
    ( g 0 `a` )
    ? c { ( f `b` ) } {}
    ? c {} { ( f `c` ) }
    ? c { ( g 1 `d` ) } { ( nurl_print `` ) }
    ? c ( f `e` ) ( f `e` )
    ( nurl_print `` )
    { ( f `f` ) }
    : ~ i k 0
    ~ < k 3 { = k + k 1 ( f `g` ) }
    ?? o { T n → ( g n `h` ) F → {} }
    : ( @ v ) h \ → v { ( f `i` ) }
    ( h )
}

@ main → i { ( go T @ ?i { T 1 } ) ( go F @ ?i { F } ) ( go T @ ?i { T 0 } ) ^ 0 }
