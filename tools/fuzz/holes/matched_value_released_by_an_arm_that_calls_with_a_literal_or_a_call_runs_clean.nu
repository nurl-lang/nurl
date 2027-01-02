// matched_value_released_by_an_arm_that_calls_with_a_literal_or_a_call_runs_clean: a match's arm whose value is a call given a literal, or another call, over what was made outside the arm
// The arm released what it had bound only where each argument of its call was a name
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: what an arm bound ends with it where its value comes from outside
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: B { H f }

@ mb H a → B { ^ @ B { a } }

@ lit H p i k → B { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → ( id [B] @ B { p } ) F → @ B { ( mk 4 ) } } }

@ call H p i k → B { ^ ?? @ ?H { T ( mk 3 ) } { T w → ( id [B] ( mb p ) ) F → @ B { ( mk 4 ) } } }

@ part H p i k → B { ^ ?? @ ?H { T ( mk 3 ) } { T w → ( mb ( id [H] p ) ) F → @ B { ( mk 4 ) } } }

@ block H p i k → B { ^ ?? @ ?H { T ( mk 3 ) } { T w → { : i e . w n ( id [B] @ B { p } ) } F → @ B { ( mk 4 ) } } }

@ bound H p i k → i { : B z ?? @ ?H { T ( mk 3 ) } { T w → ( id [B] @ B { p } ) F → @ B { ( mk 4 ) } } ^ . . z f n }

@ own H p i k → B { ^ ?? @ ?H { T ( mk 3 ) } { T w → ( id [B] @ B { ( mk . w n ) } ) F → @ B { ( mk 4 ) } } }

@ main → i {
    : ~ i sum 0
    : H l ( mk 5 )
    { : B y ( lit l 1 ) = sum + sum . . y f n }
    { : B y ( call l 1 ) = sum + sum . . y f n }
    { : B y ( part l 1 ) = sum + sum . . y f n }
    { : B y ( block l 1 ) = sum + sum . . y f n }
    { : B y ( own l 1 ) = sum + sum . . y f n }
    { : B y ( lit ( mk 6 ) 1 ) = sum + sum . . y f n }
    = sum + sum ( bound l 1 )
    { : H z l = sum + sum . z n }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
