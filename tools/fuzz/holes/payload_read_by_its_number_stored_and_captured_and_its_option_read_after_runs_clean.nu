// payload_read_by_its_number_stored_and_captured_and_its_option_read_after_runs_clean: `: String a . o 1`, stored in a literal and given away by a closure: each has a copy, and `o` its own (AGORA-1949).
// map: §7.6 | A2 | runs-clean | - | AGORA-1949: a payload read by its number is copied by what takes it, and its option keeps its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

: H { String s i n }

@ main → i {
    : ?String o @ ?String { T ( mk `a text long enough for the heap` ) }
    : String a . o 1
    : H k @ H { a 1 }
    : ( @ i ) g \ → i { ^ ( eat a ) }
    ( nurl_println_int + ( g ) ( string_len . k s ) )
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
