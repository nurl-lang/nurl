// joined_options_with_no_copy_handed_to_a_sink_runs_clean: `( eat ? c a z )`, a
// and z options of a `% Drop` value: the one the arm names goes to the callee, as
// `( eat a )` would hand it on, and the other is released here. Once each: it had
// gone to the callee with its binding releasing it again (AGORA-1465), and was
// refused then (AGORA-1518).
// map: §2.2, §7.6 | A2 | runs-clean | - | an option with no copy that an arm names goes to a `sink` on that path
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap` ) } } }

@ eat sink ? H o → i { ^ ?? o { T x → . x n F → 0 } }

@ f b c → i {
    : ?H a ( mk 1 )
    : ?H z ( mk 2 )
    ^ ( eat ? c a z )
}

@ main → i {
    ( nurl_println_int + ( f T ) ( f F ) )
    ^ 0
}
