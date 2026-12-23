// join_of_fields_bound_to_a_name_handed_back: `: String x ? c . w s . u s  ^ x`, w and u locals, under one name, two, or given by `=` in an arm
// x holds a part of a value this frame releases on the runs it owns none, and is copied there, as the join handed back directly is.
// map: §7.6 | A2 | runs-clean | - | AGORA-1456: heap-use-after-free
$ `stdlib/core/string.nu`

: B { String s ? String o }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( txt ) @ ?String { T ( txt ) } } }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ one_name b c → String { : B w ( mkb ) : B u ( mkb ) : String x ? c . w s . u s ^ x }

@ two_names b c → String { : B w ( mkb ) : B u ( mkb ) : String x ? c . w s . u s : String y x ^ y }

@ an_option b c → ?String { : B w ( mkb ) : B u ( mkb ) : ?String x ? c . w o . u o ^ x }

@ given b c → String {
    : B w ( mkb )
    : ~ String x ( txt )
    ? c { = x ? c . w s . w s } {}
    ^ x
}

@ replaced b c → String {
    : B w ( mkb )
    : ~ String x ? c . w s . w s
    ? c { = x ( txt ) } {}
    ^ x
}

@ both b c → i {
    : ~ i n + ( string_len ( one_name c ) ) ( string_len ( two_names c ) )
    = n + n ( len ( an_option c ) )
    ^ + n + ( string_len ( given c ) ) ( string_len ( replaced c ) )
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
