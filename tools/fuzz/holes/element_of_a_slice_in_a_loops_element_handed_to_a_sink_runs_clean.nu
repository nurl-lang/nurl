// element_of_a_slice_in_a_loops_element_handed_to_a_sink_runs_clean: `~ x ts { ( eat . . x sl k ) }`: the slice in the loop's element keeps its own, the callee gets a copy
// main ec5b67431: the slot was emptied, and the next read was of a null handle (SEGV).
// map: §7.6 | A2 | runs-clean | - | AGORA-1557: an element of a slice field of a loop's element handed to a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { [String sl i n }
@ st i k → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int k ) ) ) }
@ eat sink String a → i { ^ ( string_len a ) }
@ two i k → [String { ^ [String | ( st k ) ( st + k 1 )] }
@ main → i {
    : ( Vec K ) ts ( vec_new [K] )
    ( vec_push [K] ts @ K { ( two 1 ) 1 } ) ( vec_push [K] ts @ K { ( two 3 ) 2 } )
    : ~ i n 0 : i k 0
    ~ x ts { = n + n ( eat . . x sl k ) }
    ~ x ts { = n + n + ( eat . . x sl k ) ( string_len . . x sl k ) }
    : [[String zz [[String | ( two 1 ) ( two 5 )]
    ~ x zz { = n + n + ( eat . x k ) ( string_len . x k ) }
    ( nurl_println_int n )
    ^ 0
}
