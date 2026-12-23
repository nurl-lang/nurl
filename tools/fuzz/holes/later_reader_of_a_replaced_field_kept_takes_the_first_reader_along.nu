// later_reader_of_a_replaced_field_kept_takes_the_first_reader_along: `later` is pushed into a
// Vec: where it reads the value `first` took at the store, that value goes with
// it, and `first` may not be read after.
// map: §7.6 | A3 | rejected | - | a later reader handed to what keeps it moves the binding that took the old value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Box { String held String other i n }

@ pick b p b q → i {
    : ~ Box b @ Box { ( string_from `the text of the field` ) ( string_from `the other field` ) 1 }
    : ~ String first ? p . b held . b other
    : ~ String later ? q . b held . b other
    = . b held ( string_from `new` )
    {
        : ~ ( Vec String ) kept ( vec_new [String] )
        ( vec_push [String] kept later )
    }
    ( nurl_println ( string_data first ) )
    ^ ( string_len first )
}

@ main → i { ^ ? > + ( pick T T ) ( pick F T ) 0 0 1 }
