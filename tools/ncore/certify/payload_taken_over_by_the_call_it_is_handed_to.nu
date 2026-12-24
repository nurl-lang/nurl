// (AGORA-1618) A match's payload handed to a call that takes it over: a result's error
// and an option's value, to `string_free`, to a `sink` of the program's own
// and into a Vec, each read or changed first. The call's from there on; the
// option or result it came from releases nothing.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ read b good → !i String {
    ? good { ^ @ !i String { T 1 } } {}
    ^ @ !i String { F ( string_from `no such file` ) }
}

@ name b known → ?String {
    ? known { ^ @ ?String { T ( string_from `ada` ) } } {}
    ^ @ ?String { F }
}

@ report sink String why → i { ^ ( string_len why ) }

@ main → i {
    : ~ i n 0
    : !i String a ( read F )
    ?? a { T _ → {} F e → { ( nurl_println ( string_data e ) ) ( string_free e ) } }
    : !i String b ( read F )
    ?? b { T _ → {} F e → { = n ( report e ) } }
    : ( Vec String ) names ( vec_new [String] )
    : ?String c ( name T )
    ?? c { T s → { ( string_push_str s `!` ) ( vec_push [String] names s ) } F → {} }
    ^ - + n ( vec_len [String] names ) 13
}
