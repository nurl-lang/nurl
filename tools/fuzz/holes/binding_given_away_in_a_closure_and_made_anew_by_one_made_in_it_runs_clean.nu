// binding_given_away_in_a_closure_and_made_anew_by_one_made_in_it_runs_clean: `k \ → v { ( eat m )  : j \ → v { = m ( mk ) }  ( j ) }`
// Guard: making `j` reads nothing of `m`, which has no value there; it was taken for a second giving away, and the program stopped (found in review).
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: a closure may be made while the binding it holds by pointer has no value
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String s → v { ( nurl_println ( string_data s ) ) }

@ run ( @ v ) g → v { ( g ) }

@ main → i {
    : ~ String m ( mk 1 )
    ( run \ → v {
        ( eat m )
        : ( @ v ) j \ → v { = m ( mk 4 ) ( eat m ) = m ( mk 5 ) }
        ( j )
    } )
    ^ 0
}
