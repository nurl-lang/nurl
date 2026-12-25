// field_of_a_local_picked_by_a_join_and_given_to_a_sink_runs_clean: `: String k ? c . w s . w s  ( eat k )`: the `sink` takes the field out of `w`, which released it again.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1547
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: B { String s i k }

@ eat sink String x → v {}

@ both b c → i {
    : B w @ B { ( txt ) 1 }
    : String k ? c . w s . w s
    ( eat k )
    ^ 1
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
