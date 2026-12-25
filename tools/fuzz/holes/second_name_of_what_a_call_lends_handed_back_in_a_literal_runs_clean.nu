// second_name_of_what_a_call_lends_handed_back_in_a_literal_runs_clean: `: String b a  : String v ( id b )  ^ @ B { v 1 }`, a a parameter: b counted as a local that is released on the way out, v was copied into the literal, and the caller, told that the literal only lends, released nothing. A second name owns nothing.
// A struct and an option, out of a parameter, a `sink` one and a local: where the function owns the value it goes with the literal, copied nowhere.
// map: §7.6 | A2 | runs-clean | - | AGORA-1843: a returned literal copies what a local lends, and a second name is none
$ `stdlib/core/string.nu`

: B { String f i k }

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ id String x → String { ^ x }

@ len ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ struct_of_a_parameter String a → B {
    : String b a
    : String v ( id b )
    ^ @ B { v 1 }
}

@ option_of_a_parameter String a → ?String {
    : String b a
    : String v ( id b )
    ^ @ ?String { T v }
}

@ struct_of_a_local → B {
    : String a ( ms 1 )
    : String b ( id a )
    : String v b
    ^ @ B { v 1 }
}

@ option_of_a_local → ?String {
    : String a ( ms 1 )
    : String b ( id a )
    : String v b
    ^ @ ?String { T v }
}

@ option_of_an_assigned_name → ?String {
    : String a ( ms 1 )
    : String b ( id a )
    : ~ String v ( ms 9 )
    = v b
    ^ @ ?String { T v }
}

@ option_of_a_sink sink String a → ?String {
    : String b ( id a )
    ^ @ ?String { T b }
}

@ main → i {
    : String p ( ms 1 )
    : B x ( struct_of_a_parameter p )
    : ?String y ( option_of_a_parameter p )
    ( nurl_println_int + ( string_len . x f ) ( len y ) )
    ( nurl_println_int ( string_len . ( struct_of_a_parameter p ) f ) )
    ( nurl_println_int ( string_len p ) )
    : B u ( struct_of_a_local )
    ( nurl_println_int + ( string_len . u f ) ( len ( option_of_a_local ) ) )
    ( nurl_println_int + ( len ( option_of_an_assigned_name ) ) ( len ( option_of_a_sink ( ms 1 ) ) ) )
    ^ 0
}
