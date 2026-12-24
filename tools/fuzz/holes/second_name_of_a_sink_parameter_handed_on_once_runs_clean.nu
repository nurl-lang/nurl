// second_name_of_a_sink_parameter_handed_on_once_runs_clean: a `: ~` second name of a `sink` parameter is pushed into a Vec, put into an option, or given a value of its own and used again; the parameter is not used after. Each String has one owner.
// map: §7.6 | A1 | runs-clean | - | AGORA-1609: a cursor hands a `sink` parameter on once, and goes on as a name of its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ pushed sink String e → i {
    : ( Vec String ) d ( vec_new [String] )
    : ~ String a e
    ( vec_push [String] d a )
    = a ( string_from `a value of its own, on the heap as well` )
    ( vec_push [String] d a )
    ^ ( vec_len [String] d )
}

@ put sink String e → i {
    : ~ String a e
    : ?String o @ ?String { T a }
    ^ ?? o { T q → ( string_len q ) F → 0 }
}

@ main → i {
    ( nurl_println_int ( pushed ( string_from `a text long enough to be on the heap, surely` ) ) )
    ( nurl_println_int ( put ( string_from `a text long enough to be on the heap, surely` ) ) )
    ^ 0
}
