// regex_long.nu — the matches of a long text, which ext/regex_table.nu finds:
// a pattern for each way that its finder knows a place by, on a text that is
// longer than what the simulation takes, against the matches of the same text
// asked for one at a time from a place near them, which the simulation finds.
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/ext/regex.nu`

@ next inout u64 state → i {
    = state + * state 6364136223846793005 1442695040888963407
    ^ # i >> state 33
}

@ words i n → String {
    : ( Vec String ) w ( string_split ( string_from `kernel cache thread took 4740ms user=audio984@ 10.0.0.1 compiler index 3.14 aaab ERROR parser[17] -- x` ) ` ` )
    : String t ( string_new )
    : ~ u64 state 9
    ~ < ( string_len t ) n {
        : i r ( next state )
        ( string_push_str t ( string_data ( vec_at [String] w % r ( vec_len [String] w ) ) ) )
        ( string_push_char t ? == & >> r 9 31 0 10 32 )
    }
    ^ t
}

@ check s pattern String text → v {
    ?? ( regex_compile pattern ) {
        T re → {
            : ( Slice u ) t ( string_bytes text )
            : ( Vec Match ) all ( vec_new [Match] )
            ( regex_find_all_in re t all )
            : i n ( vec_len [Match] all )
            // Piece by piece: 400 bytes are the simulation's.
            : ~ RegexScan scan ( regex_scan re )
            : ~ RegexScan caps ( regex_scan_caps re )
            : ~ ? Match m ( regex_first caps t )
            : ( Vec i ) slots ( vec_new [i] )
            : ~ i sum 0
            : ~ i wrong 0
            : ~ i k 0
            ~ < k n {
                : Match g ( vec_at [Match] all k )
                = sum + + sum * 3 . g start . g len
                : Match last ? == k 0 @ Match { 0 0 } ( vec_at [Match] all - k 1 )
                // (After an empty one the next place is asked.)
                : ~ i before ? == k 0 0 + . last start ? > . last len 0 . last len 1
                ~ > - . g start before 300 {
                    // Nothing begins in the 200 bytes from there on.
                    ?? ( regex_first scan ( slice_window [u] t before 400 ) ) { T x → { ? < . x start 200 { = wrong + wrong 1 } {} } F → {} }
                    = before + before 200
                }
                : ( Slice u ) piece ( slice_window [u] t before ? < - . t len before 400 - . t len before 400 )
                ?? ( regex_first scan piece ) {
                    T x → { ? | != + before . x start . g start != . x len . g len { = wrong + wrong 1 } {} }
                    F → { = wrong + wrong 1 }
                }
                ?? m {
                    T x → {
                        ( regex_groups caps slots )
                        ? | != . x start . g start != ( vec_at [i] slots 1 ) + . g start . g len { = wrong + wrong 1 } {}
                    }
                    F → { = wrong + wrong 1 }
                }
                = m ( regex_next caps t )
                = k + k 1
            }
            ( nurl_print pattern )
            ( nurl_print `: ` )
            ( nurl_print_int n )
            ( nurl_print ` sum ` )
            ( nurl_print_int sum )
            ( nurl_print ` wrong ` )
            ( nurl_println_int wrong )
        }
        F _ → { ( nurl_println `refused` ) }
    }
}

@ main → i {
    : String text ( words 40000 )
    ( check `ERROR parser` text )
    ( check `took [0-9]+ms user=[a-z]+[0-9]+@` text )
    ( check `[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+` text )
    ( check `(kernel|compiler) (cache|thread|index)` text )
    ( check `[A-Za-z]+` text )
    ( check `[a-z]+[a-k]` text )
    ( check `[^ \\n]+` text )
    ( check `.(a|b|c|d|e|f|g|h|i|j)x?` text )
    ( check `x*` text )
    ( check `a|a+b` text )
    // A search from before the end of the last one finds what is there.
    ?? ( regex_compile `(xy)*` ) {
        T re → {
            : ~ RegexScan scan ( regex_scan re )
            : ( Slice u ) t ( slice_of_str `abxyxyab` )
            : ~ ? Match m ( regex_first scan t )
            : ~ i k 0
            ~ < k 9 { = m ( regex_next scan t ) = k + k 1 }
            = k 0
            ~ < k 5 {
                ?? ( regex_next_from scan t k ) { T g → { ( nurl_print_int . g start ) ( nurl_print `+` ) ( nurl_print_int . g len ) ( nurl_print ` ` ) } F → {} }
                = k + k 1
            }
            ( nurl_print `\n` )
        }
        F _ → {}
    }
    ^ 0
}
