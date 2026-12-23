// packages/dnsd/src/engine.nu — the engine as a program of its own: zones
// from their files, requests from standard input, responses on standard
// output. It is what the certificate is about (tests/certify_test.sh), and
// what the differential and the fuzz tests drive.
//
//   engine [<zone> <file>]...
//
// A line of input is a request in hex after the way it came in: `u` for
// UDP, `t` for TCP. A line of output is the response in hex, empty for
// none. An empty line, or the end of the input, ends the program.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `nums.nu`
$ `zone.nu`
$ `load.nu`
$ `query.nu`
$ `answer.nu`

@ say_error s file i line i e → v {
    ( nurl_eprint file )
    ? > line 0 { ( nurl_eprint `:` ) ( nurl_eprint_int line ) } {}
    ( nurl_eprint `: ` )
    ( nurl_eprintln ( zone_error_text e ) )
}

// Add the zone named `zarg` from the text `whole` of its file. F when it is
// refused, which is said on standard error.
@ add_zone_text s zarg s file s whole ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) zones ( Vec i ) ztable ( Vec i ) zhashes → b {
    : ( Vec u ) zname ( vec_new [u] )
    : ( Vec u ) ztext ( vec_new [u] )
    ( text_bytes zarg ztext )
    : b named ( name_from_text ztext zname )
    : ( Vec u ) text ( vec_new [u] )
    ( text_bytes whole text )
    : ( Vec i ) l ( lex_new )
    : i e ? named ( zone_add names nodes table hashes sets data refs zones ztable zhashes text zname l ) E_NAME
    ? != e E_NONE { ( say_error file ( num l L_LINE ) e ) } {}
    ^ == e E_NONE
}

// The zones the arguments name, as one image; one that is refused is counted
// in `bad`.
@ zones_of_args ( Vec i ) bad → Zone {
    : ( Vec u ) names ( vec_new [u] )
    : ( Vec i ) nodes ( vec_new [i] )
    : ( Vec i ) table ( vec_new [i] )
    : ( Vec i ) hashes ( vec_new [i] )
    : ( Vec i ) sets ( vec_new [i] )
    : ( Vec u ) data ( vec_new [u] )
    : ( Vec i ) refs ( vec_new [i] )
    : ( Vec i ) zones ( vec_new [i] )
    : ( Vec i ) ztable ( vec_new [i] )
    : ( Vec i ) zhashes ( vec_new [i] )
    : i argc ( nurl_argv_count )
    : ~ i k 1
    ~ & < + k 1 argc == ( vec_len [i] bad ) 0 {
        : s zarg ( nurl_argv_get k )
        : s file ( nurl_argv_get + k 1 )
        : s whole ( nurl_read_file file )
        ? ! ( add_zone_text zarg file whole names nodes table hashes sets data refs zones ztable zhashes ) { ( vec_push [i] bad k ) } {}
        = k + k 2
    }
    ^ @ Zone { names nodes table sets data refs zones ztable }
}

// The bytes of a line of hex from its second character on.
@ request_of ( Slice u ) line ( Vec u ) q → v {
    ( vec_clear [u] q )
    : i n ( slice_len [u] line )
    : ~ i k 1
    ~ < + k 1 n {
        ( vec_push [u] q # u | << ( _nibble ( slice_byte line k ) ) 4 ( _nibble ( slice_byte line + k 1 ) ) )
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
    ? == 0 & ( nurl_argv_count ) 1 {
        ( nurl_eprintln `engine: every zone needs its file: engine [<zone> <file>]...` )
        ^ 2
    } {}
    : ( Vec i ) bad ( vec_new [i] )
    : Zone z ( zones_of_args bad )
    ? > ( vec_len [i] bad ) 0 { ^ 1 } {}
    : ( Vec u ) q ( vec_new [u] )
    : ( Vec i ) a ( answer_state )
    : ( Vec i ) w ( vec_new [i] )
    : ( Vec i ) comp ( vec_new [i] )
    : ( Vec u ) out ( vec_new [u] )
    : ~ b more T
    ~ more {
        : s text ( nurl_read_line )
        : ( Slice u ) line ( slice_of_str text )
        = more > ( slice_len [u] line ) 0
        ? more {
            ( request_of line q )
            ( vec_clear [u] out )
            : i _n ( respond z q 0 ( vec_len [u] q ) == ( slice_byte line 0 ) 116 a w comp out )
            : String o ( put_hex out )
            ( nurl_println ( string_data o ) )
        } {}
    }
    ^ 0
}
