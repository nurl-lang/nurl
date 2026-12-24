// AGORA-1569: the empty cells of a CSV text: a row that is one empty quoted
// cell is a row, a delimiter at the end of the text has a cell after it, and
// blank lines, however many, are none.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/csv.nu`

@ cell s t → v { ( nurl_print `<` ) ( nurl_print t ) ( nurl_print `>` ) }

@ show s text → v {
    : CSVReader r ( csv_reader_new ( string_from text ) )
    : ~ b more T
    ~ more {
        ?? ( csv_reader_next r ) {
            T row → { ~ c row { ( cell ( string_data c ) ) } ( nurl_print ` ` ) }
            F → { = more F }
        }
    }
    ( nurl_print `| ` )
    : CSVTable t ( csv_table_from_string ( string_from text ) )
    : ( Vec String ) hs ( csv_table_headers t )
    ~ h hs { ( cell ( string_data h ) ) }
    ( nurl_print ` ` )
    : ~ i r 0
    ~ < r ( csv_table_n_rows t ) {
        : ~ i c 0
        ~ < c ( csv_table_n_cells_in_row t r ) {
            ?? ( csv_table_get t r c ) { T x → { ( cell ( string_data x ) ) } F → { ( nurl_print `?` ) } }
            = c + c 1
        }
        ( nurl_print ` ` )
        = r + r 1
    }
    ( nurl_println `` )
}

@ main → i {
    ( show `a\n""\nb\n` )
    ( show `a,b\nc,` )
    ( show `a,b\n"",` )
    ( show `a,b\n,` )
    ( show `a\n""` )
    ( show `\n\na,b\n\n1,2\n\n\n` )
    : String blank ( string_new )
    : ~ i k 0
    ~ < k 200000 { ( string_push_char blank 10 ) = k + k 1 }
    ( string_push_str blank `x,y\n` )
    : CSVReader r ( csv_reader_new blank )
    ?? ( csv_reader_next r ) { T row → { ( nurl_println_int ( vec_len [String] row ) ) } F → { ( nurl_println `none` ) } }
    // a table of one column keeps its empty cells on the way to disk and back
    : s path `csv_empty_cells.tmp`
    : CSVWriter w ( csv_writer_new path )
    : ( Vec String ) row ( vec_new [String] )
    ( vec_push [String] row ( string_new ) )
    ( csv_writer_writerow w row )
    ( csv_writer_writerow w row )
    ( vec_clear [String] row )
    ( vec_push [String] row ( string_from `b` ) )
    ( csv_writer_writerow w row )
    ( nurl_println ? ( csv_writer_close w ) `written` `not written` )
    ?? ( read_file path ) { T t → { ( show ( string_data t ) ) } F _ → { ( nurl_println `no file` ) } }
    // …and so does a table, whole or one column of it, a header without a name too
    : CSVTable t ( csv_table_from_string ( string_from `,b\n"",1\nx,2\n` ) )
    ( vec_clear [String] row )
    ( vec_push [String] row ( string_new ) )
    : CSVTable one ( csv_table_select_cols t row )
    ( nurl_println_int ( csv_table_n_rows one ) )
    ( nurl_println ? ( csv_table_write one path ( csv_dialect_default ) ) `written` `not written` )
    ?? ( read_file path ) { T t → { ( show ( string_data t ) ) } F _ → { ( nurl_println `no file` ) } }
    // (none of the columns asked for: no table, not one of no rows)
    ( vec_clear [String] row )
    : CSVTable none ( csv_table_select_cols t row )
    ( nurl_println ? ( csv_table_ok none ) `a table` `no table` )
    // (…and it is not written over what the file holds)
    ( nurl_println ? ( csv_table_write none path ( csv_dialect_default ) ) `written` `not written` )
    ?? ( read_file path ) { T t → { ( show ( string_data t ) ) } F _ → { ( nurl_println `no file` ) } }
    // …and so do rows written into a text
    ?? ( csv_parse ( string_from `a\n""\nb\n"x,1",\n` ) ) { T rows → { ( nurl_print ( string_data ( csv_write rows ) ) ) } F _ → {} }
    // a zero byte is a byte of its cell, for the reader and the table alike
    : String zero ( string_from `h,k\na` )
    ( string_push_char zero 0 )
    ( string_push_str zero `b,1\n` )
    : CSVReader zr ( csv_reader_new ( string_clone zero ) )
    : ~ b more T
    ~ more {
        ?? ( csv_reader_next zr ) {
            T cells → { ( nurl_println_int ( string_len ( vec_at [String] cells 0 ) ) ) }
            F _ → { = more F }
        }
    }
    // a dialect without a quote says what it cannot hold
    ( nurl_println ? ( csv_table_write one path ( csv_dialect_unquoted ) ) `written` `not written` )
    ( nurl_println ? ( csv_table_write t path ( csv_dialect_unquoted ) ) `written` `not written` )
    : CSVWriter u ( csv_writer_new_with path ( csv_dialect_unquoted ) )
    ( vec_push [String] row ( string_from `a` ) )
    ( csv_writer_writerow u row )
    ( nurl_println ? ( csv_writer_ok u ) `held` `not held` )
    ( vec_push [String] row ( string_from `b,c` ) )
    ( csv_writer_writerow u row )
    ( nurl_println ? ( csv_writer_ok u ) `held` `not held` )
    ( nurl_println ? ( csv_writer_close u ) `written` `not written` )
    ?? ( file_delete path ) { T _ → {} F _ → {} }
    ^ 0
}
