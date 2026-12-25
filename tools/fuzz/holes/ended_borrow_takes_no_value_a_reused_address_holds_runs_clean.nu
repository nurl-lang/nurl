// ended_borrow_takes_no_value_a_reused_address_holds_runs_clean: `: ~ String e . h a`, a closure gives `. h a` another value, and a later value of the field has the address the first one had: the store that replaces it told who reads the old value by the address, gave it to `e`, whose borrow had ended, and `= e ( tx 5 )` released it under `r`.
// Told by the address alone, and so seen only where the allocator hands the address out again: the default build is run too, and stops where a text is wrong.
// map: §2.1, §7.6 | A2 | runs-clean | - | AGORA-1670
// check: default-build
$ `stdlib/core/string.nu`

: H { String a i n }

@ tx i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ run ( @ v ) g → v { ( g ) }

@ another inout String x i n → v { = x ( tx n ) }

@ is String s i n → v {
    ? == 0 ( nurl_str_eq ( string_data s ) ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) { ( nurl_panic ( nurl_str_cat `probe check failed: not text ` ( nurl_str_int n ) ) ) } {}
}

@ by_a_closure → v {
    : ~ H h @ H { ( tx 1 ) 1 }
    : ~ String e . h a
    : ( @ v ) k \ → v { = . h a ( tx 2 ) }
    ( run k )
    = . h a ( tx 3 )
    : String r . h a
    = . h a ( tx 4 )
    = e ( tx 5 )
    : String x ( tx 6 )
    : String y ( tx 7 )
    ( is r 3 ) ( is x 6 ) ( is y 7 ) ( is e 5 ) ( is . h a 4 )
}

@ by_a_call → v {
    : ~ H h @ H { ( tx 1 ) 1 }
    : ~ String e . h a
    ( another . h a 2 )
    = . h a ( tx 3 )
    : String r . h a
    = . h a ( tx 4 )
    = e ( tx 5 )
    : String x ( tx 6 )
    : String y ( tx 7 )
    ( is r 3 ) ( is x 6 ) ( is y 7 ) ( is e 5 ) ( is . h a 4 )
}

// …and one that still reads the field takes the old value over.
@ still_read → v {
    : ~ H h @ H { ( tx 1 ) 1 }
    : ~ i k 0
    ~ < k 3 {
        : String e . h a
        = . h a ( tx + k 2 )
        ( is e + k 1 )
        = k + k 1
    }
}

@ main → i {
    ( by_a_closure )
    ( by_a_call )
    ( still_read )
    ^ 0
}
