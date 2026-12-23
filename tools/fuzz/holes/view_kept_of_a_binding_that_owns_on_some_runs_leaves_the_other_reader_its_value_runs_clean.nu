// view_kept_of_a_binding_that_owns_on_some_runs_leaves_the_other_reader_its_value_runs_clean:
// `later` reads what `first` took of the replaced field, and owns another value on
// some runs. A callee that keeps a view of `later` takes no value over: `first` is
// read after the call.
// map: §7.6 | A3 | runs-clean | - | a callee that keeps a view of an argument, not its value, moves no owner the argument may read
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Box { String held i n }

@ expose ( Vec s ) out String x → v { ( vec_push [s] out ( string_data x ) ) }

@ want s got s is → v {
    ? == 0 ( nurl_str_eq got is ) { ( nurl_eprint `probe check failed: read ` ) ( nurl_eprintln got ) } {}
}

@ each b given s is → v {
    : ~ Box b @ Box { ( string_from `the text of the field` ) 1 }
    : ~ String first . b held
    : ~ String later . b held
    ? given { = later ( string_from `one of its own` ) } {}
    = . b held ( string_from `a new text` )
    : ~ ( Vec s ) out ( vec_new [s] )
    ( expose out later )
    ( want ( string_data first ) `the text of the field` )
    ( want ( vec_at [s] out 0 ) is )
    ( want ( string_data . b held ) `a new text` )
}

@ main → i {
    ( each T `one of its own` )
    ( each F `the text of the field` )
    ^ 0
}
