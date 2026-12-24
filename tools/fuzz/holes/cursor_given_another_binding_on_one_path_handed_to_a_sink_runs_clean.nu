// cursor_given_another_binding_on_one_path_handed_to_a_sink_runs_clean: `: ~ String w x  ? c { = w y } {}  ( eat w )`, on both paths
// Closed (AGORA-1508): what `w` holds goes on by the drop flag of the binding whose value it is, and that binding alone gives its value up.
// main d22dd8a: the callee released `y`'s value, and `y` released it again (heap-use-after-free). The other shape of agora #1455, a field given to `w` and handed back, is open.
// map: §7.6 | A1 | runs-clean | - | AGORA-1508, agora #1455: a cursor re-pointed on one path, then handed to a sink
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

@ eat sink String a → v { ( nurl_println ( string_data a ) ) }

@ f b c → v {
    : String x ( string_from `x long string on the heap` )
    : String y ( string_from `y long string on the heap` )
    : ~ String w x
    ? c { = w y } {}
    ( eat w )
}

@ main → i { ( f F ) ( f T ) ^ 0 }
