// later_reader_of_a_replaced_field_handed_to_a_sink: `first` and `later` each read the field or
// another one; the store hands the old value to `first` where it reads it, and
// `later` is a second name of it there, not its own to hand to a `sink`.
// map: §7.6 | A3 | rejected | - | a later reader that takes the old value on some runs only borrows it on the others
$ `stdlib/core/string.nu`

: Box { String held String other i n }

@ eat sink String x → i { ^ ( string_len x ) }

@ pick b p b q → i {
    : ~ Box b @ Box { ( string_from `the text of the field` ) ( string_from `the other field` ) 1 }
    : ~ String first ? p . b held . b other
    : ~ String later ? q . b held . b other
    = . b held ( string_from `new` )
    : i n ( eat later )
    ^ + n ( string_len first )
}

@ main → i { ^ ? > + ( pick T T ) ( pick F T ) 0 0 1 }
