// csv_table_long_cells.nu — a CSVTable keeps a cell's place in its row and its
// length in one word, sixteen bits each: rows a byte below 64 KiB and at it, cells
// of 16 MiB and more, plain, quoted and with a doubled quote, beside short ones; and
// rows of other lengths than the first.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/csv.nu`

@ fill String out i n i c → v {
    : ~ i k 0
    ~ < k n { ( string_push_char out c ) = k + k 1 }
}

@ tell CSVTable t i row i col → v {
    : ( Slice u ) v ( csv_table_view t row col )
    : i n ( slice_len [u] v )
    ( nurl_print_int n )
    ? > n 0 { ( nurl_print ` ` ) ( nurl_print_int ( slice_byte v 0 ) ) ( nurl_print ` ` ) ( nurl_print_int ( slice_byte v - n 1 ) ) } {}
    ( nurl_print `\n` )
}

@ main → i {
    // (A row of 65,535 bytes from its first cell on, the most that stands in words,
    // and one of a byte more.)
    : ~ i more 0
    ~ < more 2 {
        : String near ( string_from `a,b,c\n"p""q",` )
        ( fill near + 65526 more 120 )
        ( string_push_str near `,z\n1,2,3\n` )
        : CSVTable t ( csv_table_from_string near )
        ( tell t 0 0 ) ( tell t 0 1 ) ( tell t 0 2 ) ( tell t 1 2 ) ( tell t 0 3 )
        = more + more 1
    }
    : i most 16777215
    : String text ( string_from `a,b,c\n` )
    ( fill text - most 1 120 )
    ( string_push_str text `,` )
    ( fill text most 121 )
    ( string_push_str text `,z\n1,"` )
    ( fill text + most 1 118 )
    ( string_push_str text `","` )
    ( fill text most 119 )
    ( string_push_str text `""q"\n7\n1,2,3,4\n` )
    : CSVTable t ( csv_table_from_string text )
    : ~ i r 0
    ~ < r ( csv_table_n_rows t ) {
        : i n ( csv_table_n_cells_in_row t r )
        ( nurl_print `row of ` ) ( nurl_println_int n )
        : ~ i c 0
        ~ < c n { ( tell t r c ) = c + c 1 }
        = r + r 1
    }
    ( csv_table_filter t \ CSVTable x i row → b { ^ != row 2 } )
    ( nurl_println_int ( csv_table_n_cells_in_row t 2 ) )
    ( tell t 2 3 )
    ( tell t 1 1 )
    ^ 0
}
