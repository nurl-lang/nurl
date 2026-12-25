// name_given_a_parameters_value_stored_in_a_literal_runs_clean: `: ~ !String i v ( mk )  = v a  : B y @ B { v 1 }`, a a parameter: the literal took a copy, and the function still told its caller that it keeps a. A temporary given for a was released by nobody.
// A result and an option, by a literal and by a field store, for a temporary and for a name read afterwards. And an option in a returned option that a call lent on out of another's answer: it was handed over and copied as well, and so was a struct that no single pointer tells from another.
// map: §7.6 | A2 | runs-clean | - | AGORA-1843: a store that copies keeps nothing of the parameter
$ `stdlib/core/string.nu`

: BR { ! String i f i k }

: BO { ? String f i k }

: Two { String a String b }

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mr i n → !String i { ^ @ !String i { T ( ms n ) } }

@ mo i n → ?String { ^ @ ?String { T ( ms n ) } }

@ len_result ! String i x → i { ^ ?? x { T t → ( string_len t ) F e → e } }

@ len_option ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ len_nested ? ? String x → i { ^ ?? x { T t → ( len_option t ) F → 0 } }

@ id ? String x → ?String { ^ x }

@ pick b c ? String x → ?String {
    ? c { ^ x } {}
    ^ ( mo 5 )
}

@ result_in_a_literal ! String i a → i {
    : ~ ! String i v ( mr 9 )
    = v a
    : BR y @ BR { v 1 }
    ^ ( len_result . y f )
}

@ option_in_a_literal ? String a → i {
    : ~ ? String v ( mo 9 )
    = v a
    : BO y @ BO { v 1 }
    ^ ( len_option . y f )
}

@ option_in_a_field ? String a → i {
    : ~ ? String v ( mo 9 )
    = v a
    : ~ BO y @ BO { ( mo 7 ) 1 }
    = . y f v
    ^ ( len_option . y f )
}

@ option_in_a_returned_option b c → ?? String {
    : ?String a ( mo 1 )
    : ?String u ( pick c a )
    : ?String v ( id u )
    ^ @ ?? String { T v }
}

@ id_two Two x → Two { ^ x }

@ struct_in_a_returned_option → ?Two {
    : Two a @ Two { ( ms 1 ) ( ms 22 ) }
    : Two b ( id_two a )
    : Two v b
    ^ @ ?Two { T v }
}

@ main → i {
    ( nurl_println_int + ( result_in_a_literal ( mr 1 ) ) ( option_in_a_literal ( mo 1 ) ) )
    ( nurl_println_int ( option_in_a_field ( mo 1 ) ) )
    : !String i r ( mr 1 )
    : ?String o ( mo 1 )
    ( nurl_println_int + ( result_in_a_literal r ) ( option_in_a_literal o ) )
    ( nurl_println_int ( option_in_a_field o ) )
    ( nurl_println_int + ( len_result r ) ( len_option o ) )
    ( nurl_println_int + ( len_nested ( option_in_a_returned_option T ) ) ( len_nested ( option_in_a_returned_option F ) ) )
    ( nurl_println_int ?? ( struct_in_a_returned_option ) { T t → + ( string_len . t a ) ( string_len . t b ) F → 0 } )
    ^ 0
}
