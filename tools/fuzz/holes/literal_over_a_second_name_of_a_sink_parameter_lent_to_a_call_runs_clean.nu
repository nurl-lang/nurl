// literal_over_a_second_name_of_a_sink_parameter_lent_to_a_call_runs_clean: a second name of a `sink` parameter is put into a struct, an option or a variant literal that is a call's argument, and the callee only reads it. The parameter keeps its value and releases it on the way out.
// The parameter gave the value up to the literal, which nothing releases after such a call: every run leaked it. A local's second name, and the parameter's own, left it where it was.
// main b9286bdd8: accepted (LSan: leaked).
// map: §7.6 | A1 | runs-clean | - | AGORA-1681: a literal lent to a call leaves the value of a second name of a `sink` parameter with the parameter
$ `stdlib/core/string.nu`

: W { String s }

: | V { VA String VB }

@ show W x → v { ( nurl_println ( string_data . x s ) ) }

@ showo ? String x → v { ?? x { T q → { ( nurl_println ( string_data q ) ) } F → {} } }

@ showv V x → v { ?? x { VA q → { ( nurl_println ( string_data q ) ) } VB → {} } }

@ text → String { ^ ( string_from `a text long enough to be on the heap, surely` ) }

@ struct_of sink String e → v {
    : String a e
    ( show @ W { a } )
}

@ option_of sink String e → v {
    : ~ String a e
    ( showo @ ?String { T a } )
}

@ variant_of sink String e b c → v {
    : ~ String a e
    ? c { = a ( text ) } {}
    ( showv @ V { VA a } )
}

@ main → i {
    ( struct_of ( text ) )
    ( option_of ( text ) )
    ( variant_of ( text ) T )
    ( variant_of ( text ) F )
    ^ 0
}
