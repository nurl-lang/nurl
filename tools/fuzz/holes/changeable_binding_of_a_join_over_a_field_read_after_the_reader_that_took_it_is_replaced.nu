// changeable_binding_of_a_join_over_a_field_read_after_the_reader_that_took_it_is_replaced: the
// store hands the old value to `first`, a `: ~` binding of a join; `later` may read it too,
// and `first` is given another value under it.
// map: §7.6 | A3 | rejected | - | a changeable binding of a join takes a replaced field's old value too
$ `stdlib/core/string.nu`

: Box { String held String other i n }

@ pick b p b q → i {
    : ~ Box b @ Box { ( string_from `the text of the field` ) ( string_from `the other field` ) 1 }
    : ~ String first ? p . b held ( string_from `one of its own` )
    : ~ String later ? q . b held . b other
    = . b held ( string_from `a new text` )
    = first ( string_from `another text` )
    ^ + ( string_len later ) ( string_len first )
}

@ main → i { ^ ? > + ( pick T T ) ( pick F T ) 0 0 1 }
