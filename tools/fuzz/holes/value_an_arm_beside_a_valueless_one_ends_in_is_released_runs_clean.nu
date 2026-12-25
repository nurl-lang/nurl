// value_an_arm_beside_a_valueless_one_ends_in_is_released_runs_clean: `? c { ( mk ) } { = k 1 }`, `? c {} { ( mk ) }`, `{ ( mk ) }` and the same in a loop, a match and a closure, for a String, a slice, an option and a type with a destructor
// Closed (agora #1536): a join without a value still knows what its arms made: each live arm's value is released on that arm's way out, and a bare block's at its end.
// main e08a59649: LeakSanitizer: all leaked, and the destructor never ran.
// map: §1 | A1 | runs-clean | - | agora #1536: the value of an arm or a block nothing takes
$ `stdlib/core/string.nu`

: ~ i g_dropped 0

: H { String t }

% Drop H { @ drop sink H h → v { = g_dropped + g_dropped 1 } }

@ mk → H { ^ @ H { ( string_from `a text long enough for the heap` ) } }

@ text → String { ^ ( string_from `another text long enough for the heap` ) }

@ nums i n → [i { ^ [i | n n n] }

@ maybe i n → ?String { ? > n 0 { ^ @ ?String { T ( text ) } } {} ^ @ ?String { F } }

@ go b c ? i o → v {
    : ~ i k 0
    ? c { ( mk ) } { = k 1 }
    ? c {} { ( mk ) }
    { ( mk ) }
    ? c { { ( mk ) } } { ( nurl_print `` ) }
    ~ < k 4 { = k + k 1 ? == k 3 { ( mk ) } { = k + k 0 } }
    ?? o { T n → { { ( mk ) } } F → { = k 5 } }
    : ( @ v ) h \ → v { ? c { ( mk ) } { = k 6 } }
    ( h )
    ? c { ( text ) } { = k 1 }
    ? c {} { ( text ) }
    { { ( text ) } }
    ? c { ( nums 1 ) } { = k 1 }
    ? c {} { ( nums 2 ) }
    ?? o { T n → ( nums n ) F → { = k 7 } }
    { ( nums 3 ) }
    ? c { ( maybe 1 ) } { = k 1 }
    ? c {} { ( maybe 1 ) }
}

@ main → i {
    ( go T @ ?i { T 1 } )
    ( go F @ ?i { F } )
    // T: the 1st, 3rd, 4th, loop, match and closure ones; F: 2nd, 3rd, loop.
    ? != g_dropped 9 { ( nurl_eprintln `probe check failed: the destructor did not run once for each value` ) ^ 1 } {}
    ^ 0
}
