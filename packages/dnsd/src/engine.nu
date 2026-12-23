// packages/dnsd/src/engine.nu — the engine as a program of its own:
// requests from standard input, responses on standard output. It is what
// the certificate is about (tests/certify_test.sh).
//
// A line of input is a request in hex after the way it came in: `u` for
// UDP, `t` for TCP. A line of output is the response in hex, empty for
// none. An empty line, or the end of the input, ends the program.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `nums.nu`
$ `query.nu`
$ `answer.nu`

@ hex_value i c0 → i {
    : i c ( dns_fold c0 )
    ^ ? & >= c 97 <= c 102 - c 87 & c 15
}

// The bytes of a line of hex from its second character on.
@ request_of ( Slice u ) line ( Vec u ) q → v {
    ( vec_clear [u] q )
    : i n ( slice_len [u] line )
    : ~ i k 1
    ~ < + k 1 n {
        ( vec_push [u] q # u | << ( hex_value ( slice_byte line k ) ) 4 ( hex_value ( slice_byte line + k 1 ) ) )
        = k + k 2
    }
}

@ hex_digit i d → i { ^ ? < d 10 + 48 d + 87 d }

@ put_hex ( Vec u ) bytes → String {
    : String o ( string_new )
    : i n ( vec_len [u] bytes )
    : ~ i k 0
    ~ < k n {
        : i c ( dns_byte bytes k )
        ( string_push_char o ( hex_digit >> c 4 ) )
        ( string_push_char o ( hex_digit & c 15 ) )
        = k + k 1
    }
    ^ o
}

@ main → i {
    : ( Vec u ) q ( vec_new [u] )
    : ( Vec i ) a ( answer_state )
    : ( Vec u ) out ( vec_new [u] )
    : ~ b more T
    ~ more {
        : s text ( nurl_read_line )
        : ( Slice u ) line ( slice_of_str text )
        = more > ( slice_len [u] line ) 0
        ? more {
            ( request_of line q )
            ( vec_clear [u] out )
            : i _n ( respond q 0 ( vec_len [u] q ) a out )
            : String o ( put_hex out )
            ( nurl_println ( string_data o ) )
        } {}
    }
    ^ 0
}
