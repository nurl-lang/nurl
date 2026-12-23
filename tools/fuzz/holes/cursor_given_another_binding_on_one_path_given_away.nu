// cursor_given_another_binding_on_one_path_given_away: a `: ~` cursor given another
// binding by `= w y` on one path and then given to a `sink`: it hands on the value
// it holds, and the other binding keeps its own.
// map: §7.6 | A2 | runs-clean | - | AGORA-1455: the first owner's flag answered for the value, whichever the cursor held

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
