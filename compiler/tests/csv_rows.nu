// CSVRows against csv_parse_dialect: the same rows and the same cells, for
// texts whose quotes, delimiters and line ends fall on every place of the 64
// bytes looked at together, with each kind of line end, cells that double a
// quote, blank lines, and a last line that ends in nothing.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/csv.nu`

@ next inout u64 state → i {
    = state + * state 6364136223846793005 1442695040888963407
    ^ # i >> state 33
}

@ show ( Slice u ) text → v {
    : ~ CSVRows rows ( csv_rows text ( csv_dialect_default ) )
    ~ ( csv_rows_next rows ) {
        : ~ i k 0
        ~ < k ( csv_rows_len rows ) {
            : ( Slice u ) cell ( csv_rows_cell rows k )
            ( nurl_print `[` )
            ( nurl_print ( string_data ( string_from_slice cell 0 ( slice_len [u] cell ) ) ) )
            ( nurl_print `]` )
            = k + k 1
        }
        ( nurl_print `\n` )
    }
}

// Rows of a few cells, of all that matters to the parser.
@ some inout u64 state i n b quotes → String {
    : String t ( string_new )
    ~ < ( string_len t ) n {
        : i r ( next state )
        : i what % r 12
        ? & quotes == what 0 {
            ( string_push_str t `"` )
            : ~ i k % >> r 8 9
            ~ > k 0 {
                : i c % ( next state ) 6
                ( string_push_str t ? == c 0 `""` ? == c 1 `,` ? == c 2 `\n` ? == c 3 `\r\n` `ab` )
                = k - k 1
            }
            ( string_push_str t `"` )
            ( string_push_str t ? == & r 16 0 `,` `\n` )
        } {
            ( string_push_str t ? < what 4 `,` ? < what 6 `\n` ? == what 6 `\r\n` ? == what 7 `\r` ? < what 10 `x` `some longer words` )
        }
    }
    ^ t
}

@ compare String text CSVDialect dia i which → v {
    : ( Vec ( Vec String ) ) want ?? ( csv_parse_dialect text dia ) { T rows → rows F _ → ( vec_new [( Vec String )] ) }
    : ~ CSVRows rows ( csv_rows ( string_bytes text ) dia )
    : ~ i r 0
    ~ ( csv_rows_next rows ) {
        ? >= r ( vec_len [( Vec String )] want ) { ( nurl_print `a row too many in ` ) ( nurl_println_int which ) ^ } {}
        : ( Vec String ) cells ( vec_at [( Vec String )] want r )
        ? != ( vec_len [String] cells ) ( csv_rows_len rows ) {
            ( nurl_print `cells differ in ` ) ( nurl_println_int which )
            ^
        } {}
        : ~ i k 0
        ~ < k ( csv_rows_len rows ) {
            ? ! ( slice_bytes_eq ( csv_rows_cell rows k ) ( string_bytes ( vec_at [String] cells k ) ) ) {
                ( nurl_print `a cell differs in ` ) ( nurl_println_int which )
                ^
            } {}
            = k + k 1
        }
        ? != 0 ( slice_len [u] ( csv_rows_cell rows k ) ) { ( nurl_println `a cell past the last` ) } {}
        = r + r 1
    }
    ? != r ( vec_len [( Vec String )] want ) { ( nurl_print `a row too few in ` ) ( nurl_println_int which ) } {}
}

@ main → i {
    ( show ( slice_of_str `id,name,"a ""b"" c"\n1,,x\n\n"q,1"zz,2,3\r\n"",7,\n""\nlast,"no end` ) )
    ( show ( slice_of_str `` ) )
    ( show ( slice_of_str `\n\r\n\r` ) )
    ( show ( slice_of_str `,` ) )
    : ~ u64 state 1
    : ~ i k 0
    ~ < k 3000 {
        : String t ( some state % k 300 != % k 4 0 )
        ( compare t ( csv_dialect_default ) k )
        ( compare t ( csv_dialect_unquoted ) k )
        = k + k 1
    }
    ( nurl_println `compared` )
    ^ 0
}
