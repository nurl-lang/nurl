// regex_linear.nu — a regex search costs O(n·m), and so do all the
// searches of one find_all / replace / split together (stdlib/ext/regex.nu,
// "Match engine").
//
// What is counted is the positions the simulation entered (`round`) and the
// bytes that the table of ext/regex_table.nu read, the same on every machine: at most m threads are advanced at each. A search
// that starts over at every position enters n²/2 of them for the patterns
// below, and a scan that forgets what its earlier searches read past their
// matches does so for the second group. Each line prints the count per
// text byte, rounded up, at n and at 4n: equal means linear.

$ `stdlib/core/io.nu`
$ `stdlib/ext/regex.nu`

@ text_of s unit i n → String {
    : String t ( string_new )
    ~ < ( string_len t ) n { ( string_push_str t unit ) }
    ^ t
}

// Positions entered per text byte, rounded up: one search (`mode` 0), or a
// whole scan (3).
@ per_byte Regex r s text i mode → i {
    : ( Slice u ) t ( slice_of_str text )
    : ~ RxRun run ( _rx_run_new 1 )
    : ~ RxHunt h ( _rx_hunt )
    : ~ i from 0
    ~ ( _rx_search r t from mode run h ) {
        ? == mode 0 { break } {}
        = from ( _rx_after run )
    }
    ^ / - + . run round . t len 1 . t len
}

@ check s pat s unit i mode → v {
    ?? ( regex_compile pat ) {
        T r → {
            : String small ( text_of unit 2000 )
            : String large ( text_of unit 8000 )
            ( nurl_print pat )
            ( nurl_print ` on ` )
            ( nurl_print unit )
            ( nurl_print `: ` )
            ( nurl_print ( nurl_str_int ( per_byte r ( string_data small ) mode ) ) )
            ( nurl_print ` ` )
            ( nurl_print ( nurl_str_int ( per_byte r ( string_data large ) mode ) ) )
            ( nurl_print `\n` )
        }
        F _ → { ( nurl_print `compile failed\n` ) }
    }
}

@ main → i {
    ( nurl_print `one search, no match\n` )
    ( check `a*b` `a` 0 )
    ( check `[a-z ]+@example` `lorem ipsum ` 0 )
    ( check `(a|aa|aaa)*c` `a` 0 )
    ( check `(\\w+\\s?)*$x` `ab ` 0 )
    ( check `^a*b` `a` 0 )
    ( nurl_print `one scan, each search reading past its match\n` )
    ( check `a|a+b` `a` 3 )
    ( check `a|[ab]*c[ab]*d` `ab` 3 )
    ( check `(a|ab|abc)*d|a` `a` 3 )
    ( check `(ab)*c|a|b` `ab` 3 )
    ( check `a|(aaa)*b|(aaaaa)*c` `a` 3 )
    ( check `x*` `ab` 3 )
    ( nurl_print `one scan, plain\n` )
    ( check `[a-z]+` `hello, ` 3 )
    ( check `dolor` `lorem ipsum dolor ` 3 )
    ^ 0
}
