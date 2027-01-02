// temporary_not_handed_back_where_the_function_hands_back_nothing_runs_clean: a temporary with no copy given to a function that hands it back in an option, by an arm or a call, and on some runs hands back none
// The function answered that it lends its argument on every run, so on those runs the temporary was released by no one
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: a temporary ends with the call, or goes on with what it hands back
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

: V { H h i k }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

@ arm H a i k → ?H { ? > k 1 { ^ @ ?H { F } } {} ^ @ ?H { T ? > k 0 a a } }

@ call H a i k → ?H { ? > k 1 { ^ @ ?H { F } } {} ^ @ ?H { T ? > k 0 a ( id [H] a ) } }

@ of_lit V a i k → ?V { ? > k 1 { ^ @ ?V { F } } {} ^ @ ?V { T ? > k 0 a a } }

@ see ? H o → i { ^ ?? o { T h → . h n F → 0 } }

@ seev ? V o → i { ^ ?? o { T v → . . v h n F → 0 } }

@ main → i {
    : ~ i sum 0
    : ~ i k 0
    {
        : H l ( mk 7 )
        ~ < k 4 {
            = sum + sum ( see ( arm ( mk 1 ) k ) )
            = sum + sum ( see ( call ( mk 2 ) k ) )
            = sum + sum ( seev ( of_lit @ V { ( mk 3 ) 4 } k ) )
            { : ?H y ( arm l k ) = sum + sum ( see y ) }
            ( arm ( mk 5 ) k )
            = k + k 1
        }
        = sum + sum . l n
    }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
