// temporary_lost_by_a_function_that_hands_on_what_may_be_nothing_runs_clean: a temporary given to a function that hands on the result of one which hands it back, or nothing
// The function that hands back nothing on some runs said so, the one that handed its result on did not
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: a result that is nothing on some runs is so through every call that hands it on
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

@ f H a i k → ?H { ? == k 2 { ^ @ ?H { F } } {} ^ @ ?H { T a } }

@ on H a i k → ?H { ^ ( f a k ) }

@ twice H a i k → ?H { ^ ( on a k ) }

@ by_id H a i k → ?H { ^ ( id [? H] ( f a k ) ) }

@ block H a i k → ?H { ^ { : i e k ( f a e ) } }

@ see ? H o → i { ^ ?? o { T h → . h n F → 0 } }

@ main → i {
    : ~ i sum 0
    : ~ i k 1
    ~ < k 4 {
        = sum + sum ( see ( on ( mk 1 ) k ) )
        = sum + sum ( see ( twice ( mk 2 ) k ) )
        = sum + sum ( see ( by_id ( mk 3 ) k ) )
        = sum + sum ( see ( block ( mk 4 ) k ) )
        ( on ( mk 5 ) k )
        { : H l ( mk 6 ) { : ?H y ( on l k ) = sum + sum ( see y ) } = sum + sum . l n }
        = k + k 1
    }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
