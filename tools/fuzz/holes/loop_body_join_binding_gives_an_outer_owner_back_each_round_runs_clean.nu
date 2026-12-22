// loop_body_join_binding_gives_an_outer_owner_back_each_round_runs_clean: a binding of a join in a
// loop body takes the outer owner an arm selects and gives it back at the end
// of the round, with the arm's own bindings released in each.
// map: §2.2 | A3 | runs-clean | - | what a body's join binding took from an outer owner goes back to it where the binding ends
$ `stdlib/core/string.nu`

@ main → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `outer yy` )
    : ~ i sum 0
    : ~ i j 0
    ~ < j 4 {
        : String keep ? == % j 2 0 { : String mine ( string_from `made by the arm` ) x } { ? == j 1 y ( string_from `z` ) }
        = sum + sum ( string_len keep )
        = j + j 1
    }
    ? != sum 23 { ( nurl_eprintln `probe check failed: a round read another value than the arm it selects` ) } {}
    ^ 0
}
