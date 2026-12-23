// loop_body_join_binding_gives_an_outer_owner_back_each_round_runs_clean: a binding of a join in a
// loop body takes the outer owner an arm selects and gives it back at the end
// of the round, with the arm's own bindings released in each.
// map: §2.2 | A3 | runs-clean | - | what a body's join binding took from an outer owner goes back to it where the binding ends
$ `stdlib/core/string.nu`

@ want i got i is i round → v {
    ? != got is { ( nurl_eprint `probe check failed: another value than the arm it selects in round ` ) ( nurl_eprintln ( nurl_str_int round ) ) } {}
}

@ main → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `outer yy` )
    : ~ i j 0
    ~ < j 4 {
        : String keep ? == % j 2 0 { : String mine ( string_from `made by the arm` ) x } { ? == j 1 y ( string_from `z` ) }
        ( want ( string_len keep ) ? == % j 2 0 7 ? == j 1 8 1 j )
        = j + j 1
    }
    ^ 0
}
