// payload_with_no_copy_read_by_position_handed_to_a_sink_runs_clean: AGORA-1465: `: H x . o 1` and `( eat x )`, H a `% Drop` type
// `o` kept its payload and dropped it again. Whoever takes `x` over takes the option with it now, as for a match's payload, on the runs it is handed over.
// map: §7.6 | A2 | runs-clean | - | AGORA-1465: a binding of `. o 1` was no cursor over `o`
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk → ?H { ^ @ ?H { T @ H { 1 ( string_from `some text on the heap` ) } } }

@ eat sink H h → i { ^ . h n }

@ f b c → i {
    : ?H o ( mk )
    : H x . o 1
    : H y x
    ? c { ^ ( eat y ) } {}
    ^ + 1 . y n
}

@ main → i {
    ( nurl_println_int + ( f T ) ( f F ) )
    ^ 0
}
