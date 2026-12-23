// push_through_a_later_reader_of_a_replaced_field_moves_what_else_it_reads: `later` reads the
// field or `y`; `first` took the field's old value at the store, and a push
// through `later` still grows `y` where it reads that, under a view of it.
// map: §7.6 | A3 | rejected | - | a store to the field changes what a later reader borrows there, not what else it names
$ `stdlib/core/string.nu`

: Box { String held i n }

@ pick b p → i {
    : ~ String y ( string_from `another text, long enough to have a block` )
    : ~ Box b @ Box { ( string_from `the text of the field, long enough too` ) 1 }
    : String first . b held
    : ~ String later ? p . b held y
    : s v ( string_data y )
    = . b held ( string_from `new` )
    ( string_push_str later ` and more text, so that the buffer has to grow and move elsewhere` )
    ( nurl_println v )
    ^ + ( string_len first ) ( string_len later )
}

@ main → i { ^ ? > + ( pick F ) ( pick T ) 0 0 1 }
