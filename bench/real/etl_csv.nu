// etl_csv — a CSV of orders loaded, filtered, aggregated and written back.
//
// Loads the table (stdlib/ext/csv.nu), keeps the orders of one half of the
// countries, sums revenue per product and per customer in maps, and writes
// the products ordered by revenue as a CSV.
// Usage: etl_csv <orders.csv> <report-out>
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/option.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/csv.nu`

: Row { String key f revenue }

@ add_to ( HashMap String f ) m String key f x → v {
    : ( @ i String ) hash \ String k → i { ^ ( hash_string ( string_data k ) ) }
    : ( @ b String String ) eq \ String a String b → b { ^ ( string_eq a b ) }
    : f old ( opt_unwrap_or [f] ( map_get [String f] m key hash eq ) 0.0 )
    ( map_set [String f] m ( string_clone key ) + old x hash eq )
}

@ cell CSVTable t i row i col → String {
    ^ ( opt_unwrap_or [String] ( csv_table_get t row col ) ( string_new ) )
}

@ main → i {
    : CSVTable t ( csv_table_load ( nurl_argv_get 1 ) )
    ? ! ( csv_table_ok t ) { ( nurl_println `cannot load the table` ) ^ 1 } {}
    : i c_cust ( opt_expect [i] ( csv_table_col_index t `customer` ) `no customer` )
    : i c_prod ( opt_expect [i] ( csv_table_col_index t `product` ) `no product` )
    : i c_qty ( opt_expect [i] ( csv_table_col_index t `qty` ) `no qty` )
    : i c_price ( opt_expect [i] ( csv_table_col_index t `unit_price` ) `no unit_price` )
    : i c_country ( opt_expect [i] ( csv_table_col_index t `country` ) `no country` )
    : ( HashMap String f ) by_product ( map_new [String f] )
    : ( HashMap String f ) by_customer ( map_new [String f] )
    : i n ( csv_table_n_rows t )
    : ~ i kept 0
    : ~ i row 0
    ~ < row n {
        : String country ( cell t row c_country )
        : s cc ( string_data country )
        ? | != 0 ( nurl_str_eq cc `FI` ) | != 0 ( nurl_str_eq cc `SE` ) | != 0 ( nurl_str_eq cc `NO` ) != 0 ( nurl_str_eq cc `DK` ) {
            : i qty ( nurl_str_to_int ( string_data ( cell t row c_qty ) ) )
            : f price ( nurl_str_to_float ( string_data ( cell t row c_price ) ) )
            : f revenue * # f qty price
            ( add_to by_product ( cell t row c_prod ) revenue )
            ( add_to by_customer ( cell t row c_cust ) revenue )
            = kept + kept 1
        } {}
        = row + row 1
    }
    : ( Vec Row ) rows ( vec_new [Row] )
    ( map_each [String f] by_product \ String k f x → v { ( vec_push [Row] rows @ Row { ( string_clone k ) x } ) } )
    ( sort_by [Row] rows \ Row a Row b → i {
        ? > . a revenue . b revenue { ^ -1 } {}
        ? < . a revenue . b revenue { ^ 1 } {}
        ^ ( nurl_str_cmp ( string_data . a key ) ( string_data . b key ) )
    } )
    : String out ( string_from `product,revenue\n` )
    : ~ i k 0
    ~ < k ( vec_len [Row] rows ) {
        : Row r ( vec_at [Row] rows k )
        ( string_append out . r key )
        ( string_push_char out 44 )
        ( string_push_float out . r revenue )
        ( string_push_char out 10 )
        = k + k 1
    }
    ?? ( write_file ( nurl_argv_get 2 ) ( string_data out ) ) { T _ → {} F _ → { ^ 1 } }
    ( nurl_print `rows=` ) ( nurl_print_int n )
    ( nurl_print ` kept=` ) ( nurl_print_int kept )
    ( nurl_print ` products=` ) ( nurl_print_int ( map_len [String f] by_product ) )
    ( nurl_print ` customers=` ) ( nurl_println_int ( map_len [String f] by_customer ) )
    ^ 0
}
