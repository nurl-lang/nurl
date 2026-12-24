// closure_made_after_its_binding_gave_its_value_away_gives_it_a_new_one_runs_clean: `( eat m )  : k \ → v { = m ( mk 3 ) ( eat m ) }  ( run k )`
// Guard: a binding that has no value where the closure is made has nothing to copy, whether another binding, a call or one arm of a join took it (found by claude-formal in review).
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: the closure's body gives its binding a value before it hands it on
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String s → v { ( nurl_println_int ( string_len s ) ) }

@ run ( @ v ) g → v { ( g ) }

@ gone → v {
    : ~ String m ( mk 1 )
    ( eat m )
    : ( @ v ) k \ → v { = m ( mk 3 ) ( eat m ) }
    ( run k )
}

@ moved → v {
    : ~ String m ( mk 1 )
    : String e m
    ( eat e )
    : ( @ v ) k \ → v { = m ( mk 3 ) ( eat m ) }
    ( run k )
}

@ on_one_path b c → v {
    : ~ String m ( mk 1 )
    : String e ? c m ( mk 2 )
    ( eat e )
    : ( @ v ) k \ → v { = m ( mk 3 ) ( eat m ) }
    ( run k )
}

@ given_one_later → v {
    : ~ String m ( mk 1 )
    ( eat m )
    : ( @ v ) k \ → v { ( eat m ) = m ( mk 3 ) }
    = m ( mk 2 )
    ( run k )
    ( nurl_println ( string_data m ) )
}

@ main → i {
    ( gone )
    ( moved )
    ( on_one_path T )
    ( on_one_path F )
    ( given_one_later )
    ^ 0
}
