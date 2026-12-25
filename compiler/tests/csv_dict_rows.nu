// csv_dict_rows.nu — csv_dict_reader_next gives a row as a ( Dict String ):
// the cells under their columns' names, in the header's order. The row owns the
// names: it outlives the reader. csv_dict_writer_writerow takes one.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/csv.nu`

@ show ( Dict String ) row → v {
    : ~ i k 0
    ~ < k ( dict_len [String] row ) {
        ( nurl_print ( string_data ( dict_key_at [String] row k ) ) )
        ( nurl_print `=` )
        ( nurl_print ( string_data ( dict_val_at [String] row k ) ) )
        ( nurl_print ` | ` )
        = k + k 1
    }
    ( nurl_print `\n` )
}

@ rows s text → ( Vec ( Dict String ) ) {
    : ( Vec ( Dict String ) ) out ( vec_new [( Dict String )] )
    : CSVDictReader r ( csv_dict_reader_new ( csv_reader_new ( string_from text ) ) )
    ~ T { ?? ( csv_dict_reader_next r ) { T row → { ( vec_push [( Dict String )] out row ) } F _ → { break } } }
    ^ out
}

@ main → i {
    // The reader and its header are gone when the rows are read.
    : ( Vec ( Dict String ) ) all ( rows `name,age,city\nAda,36,London\n"B, C",41\nD,1,Oslo,extra\n` )
    ~ row all { ( show row ) }
    // Of two columns with one name the later cell counts.
    : ( Vec ( Dict String ) ) twice ( rows `x,y,x\n1,2,3\n` )
    ~ row twice { ( show row ) }
    ( nurl_print ?? ( dict_get [String] ( vec_at [( Dict String )] all 0 ) `city` ) { T c → ( string_data c ) F → `none` } )
    ( nurl_print `\n` )

    ?? ( fs_tempdir `.` `.nurl-csv-` ) {
        T dir → {
            : String path ( path_join ( string_data dir ) `out.csv` )
            : ( Vec String ) names ( vec_new [String] )
            ( vec_push [String] names ( string_from `city` ) )
            ( vec_push [String] names ( string_from `name` ) )
            ( vec_push [String] names ( string_from `none` ) )
            : CSVDictWriter w ( csv_dict_writer_new ( csv_writer_new ( string_data path ) ) names )
            ( csv_dict_writer_writeheader w )
            ~ row all { ( csv_dict_writer_writerow w row ) }
            ( nurl_print ? ( csv_dict_writer_close w ) `written\n` `NOT written\n` )
            ?? ( read_file ( string_data path ) ) { T t → { ( nurl_print ( string_data t ) ) } F _ → { ( nurl_print `cannot read\n` ) } }
            : !v IoErr _gone ( dir_remove_all ( string_data dir ) )
        }
        F _ → { ( nurl_print `no directory\n` ) }
    }
    ^ 0
}
