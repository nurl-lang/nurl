// field_of_a_temporary_a_call_lends_dropped_in_an_arm_of_a_loop_runs_clean: `~ < k 2 { … ? c { ( ido . ( mb 1 ) f ) } {} }`: the temporary is released at the arm's end.
// Closed: its flag stayed set, so the next turn of the loop released it again. AGORA-1918. ASan: double free.
// map: §7.6 | A2 | runs-clean | - | a temporary released at an arm's end is told released
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

: B { ? String f i k }

@ mb i n → B { ^ @ B { @ ?String { T ( st n ) } n } }

@ ido ? String x → ?String { ^ x }

@ f b c → i {
    : ~ i k 0
    ~ < k 3 {
        = k + k 1
        ? c { ( ido . ( mb 1 ) f ) } {}
    }
    ^ k
}

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
