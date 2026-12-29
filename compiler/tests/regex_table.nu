// regex_table.nu — a search on the table (stdlib/ext/regex.nu, a lazy DFA)
// finds what the simulation finds: random patterns, anchors among them, over
// random texts, with the table from the first position on against none at all,
// for one search, a test, a whole scan and the scan's bit table. Then a
// pattern whose table outgrows its memory, and the crossover itself.
// (regex_oracle.nu checks the simulation against the definition of a match.)

$ `stdlib/core/io.nu`
$ `stdlib/ext/regex.nu`

: Rng { i x }

@ rnd inout Rng g i n → i {
    = . g x & + * . g x 1103515245 12345 2147483647
    ^ % >> . g x 12 n
}

@ gen_atom inout Rng g String out i depth → v {
    : i k ( rnd g ? > depth 0 15 11 )
    ? < k 5 {
        ( string_push_char out + 97 ( rnd g 3 ) )
        ^
    } {}
    ? < k 11 {
        ( string_push_str out ? == k 5 `.` ? == k 6 `[ab]` ? == k 7 `[^a]` ? == k 8 `[\\Wb]` ? == k 9 `^` `$` )
        ^
    } {}
    ( string_push_str out `(` )
    ( gen_alt g out - depth 1 )
    ( string_push_str out `)` )
}

@ gen_seq inout Rng g String out i depth → v {
    : i n ( rnd g 5 )
    : ~ i k 0
    ~ < k n {
        ( gen_atom g out depth )
        : i q ( rnd g 7 )
        ? < q 3 { ( string_push_str out ? == q 0 `*` ? == q 1 `+` `?` ) } {}
        = k + k 1
    }
}

@ gen_alt inout Rng g String out i depth → v {
    ( gen_seq g out depth )
    ~ == 0 ( rnd g 3 ) {
        ( string_push_str out `|` )
        ( gen_seq g out depth )
    }
}

// Every match of a scan (mode 3), or the one of a search, as text; the table
// from round `from` on.
@ spans Regex r ( Slice u ) t i mode i from → String {
    : ~ RxRun run ( _rx_run_new 1 )
    : ~ RxHunt h ( _rx_hunt )
    = . run dfa_at from
    : String out ( string_new )
    : ~ i at 0
    ~ ( _rx_search r t at mode run h ) {
        ? != mode 1 {
            ( string_push_int out . run start )
            ( string_push_char out 45 )
            ( string_push_int out . run end )
        } {}
        ( string_push_char out 32 )
        ? != mode 3 { break } {}
        = at ( _rx_after run )
    }
    ^ out
}

: i NEVER 9223372036854775807

@ main → i {
    : ~ Rng g @ Rng { 20261224 }
    : ~ i patterns 0
    : ~ i searches 0
    : ~ i matches 0
    : ~ i wrong 0
    ~ < patterns 3000 {
        : String pat ( string_new )
        ( gen_alt g pat 2 )
        ?? ( regex_compile ( string_data pat ) ) {
            F _ → {}
            T r → {
                = patterns + patterns 1
                : ~ i k 0
                ~ < k 4 {
                    : String text ( string_new )
                    : i n ( rnd g 60 )
                    ~ < ( string_len text ) n { ( string_push_char text + 97 ( rnd g ? == k 0 1 4 ) ) }
                    : ( Slice u ) t ( string_bytes text )
                    : ~ i mode 0
                    ~ < mode 4 {
                        : String plain ( spans r t mode NEVER )
                        = searches + searches 1
                        ? > ( string_len plain ) 0 { = matches + matches 1 } {}
                        : i late ( rnd g 30 )
                        ? | ! ( string_eq plain ( spans r t mode 0 ) ) ! ( string_eq plain ( spans r t mode late ) ) {
                            = wrong + wrong 1
                            ? < wrong 5 {
                                ( nurl_print `WRONG ` ) ( nurl_print ( string_data pat ) ) ( nurl_print ` on ` ) ( nurl_print ( string_data text ) )
                                ( nurl_print ` mode ` ) ( nurl_print_int mode ) ( nurl_print `: ` )
                                ( nurl_print ( string_data plain ) ) ( nurl_print `| ` ) ( nurl_println ( string_data ( spans r t mode 0 ) ) )
                            } {}
                        } {}
                        = mode + mode 1
                    }
                    = k + k 1
                }
            }
        }
    }
    ( nurl_print `searches: ` ) ( nurl_println_int searches )
    ( nurl_print `with a match: ` ) ( nurl_println_int matches )
    ( nurl_print `told apart: ` ) ( nurl_println_int wrong )

    // As many states as there are texts of 12 letters: the table fills up, is
    // made again or given up, and the answer is the same.
    ?? ( regex_compile `(a|b)*a(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)c` ) {
        F _ → ( nurl_println `did not compile` )
        T r → {
            : String text ( string_new )
            ~ < ( string_len text ) 60000 { ( string_push_char text + 97 ( rnd g 2 ) ) }
            ( string_push_str text `abbbbbbbbbbbc` )
            : ( Slice u ) t ( string_bytes text )
            ( nurl_println ? ( string_eq ( spans r t 0 NEVER ) ( spans r t 0 0 ) ) `a table that fills up: ok` `a table that fills up: WRONG` )
        }
    }
    ^ 0
}
