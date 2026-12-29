// regex_linear.nu — a regex search costs O(n·m), and so do all the
// searches of one find_all / replace / split together (stdlib/ext/regex.nu,
// "Match engine").
//
// What is counted is the positions the simulation entered (`round`), at each of
// which at most m threads are advanced, and the bytes that the table of
// ext/regex_table.nu read, where the CPU has what that takes. A search that
// starts over at every position enters n²/2 of them for the patterns below, and
// a scan that forgets what its earlier searches read past their matches does so
// for the second group. Per text byte, rounded up, the count is at most 8, and
// the same at n and at 4n: which way a CPU goes changes it by one at the most.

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
            : i at_n ( per_byte r ( string_data small ) mode )
            : i at_4n ( per_byte r ( string_data large ) mode )
            ? & == at_n at_4n <= at_n 8 { ( nurl_print `linear` ) } {
                ( nurl_print_int at_n )
                ( nurl_print ` a byte, and ` )
                ( nurl_print_int at_4n )
                ( nurl_print ` in four times the text` )
            }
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
