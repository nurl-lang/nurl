// call_of_a_call_that_lends_on_some_runs_handed_back_runs_clean: `^ ( id ( pick c a ) )`: the function owns what it hands back where `pick` made it, and tells its caller so
// main c31525a62: the function answered "lent" on every run, and the value `pick` made leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1837: a call that hands back what another call made on some runs, returned
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk 5 ) }

@ f b c String a → String { ^ ( id ( pick c a ) ) }

@ g b c String a → String { ^ ( id ( id ( pick c a ) ) ) }

@ run b c → i {
    : String p ( mk 1 )
    : String a ( f c p )
    : String b ( g c p )
    ^ + + ( string_len a ) ( string_len b ) ( string_len p )
}

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( run T ) ( run F ) 186 `the values read` )
    ^ 0
}
