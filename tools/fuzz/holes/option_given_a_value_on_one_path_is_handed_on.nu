// option_given_a_value_on_one_path_is_handed_on: `: ~ ?String a o` given a
// value of its own on one path, or another binding's by a call, then given to a
// `sink`: it hands on what it owns, and a copy on the other runs. `o` keeps its
// value.
// map: §7.6 | A2 | runs-clean | - | AGORA-1521: the binding's flag was not asked, and the value `o` still owned was released

$ `stdlib/core/string.nu`

@ text → ?String { ^ @ ?String { T ( string_from `a text long enough for the heap` ) } }

@ id ? String x → ?String { ^ x }

@ size ? String x → i { ^ ?? x { T q → ( string_len q ) F → 0 } }

@ eat sink ? String x → i { ^ ( size x ) }

@ fresh b c → i {
    : ~ ? String o ( text )
    : ~ ? String a o
    ? c { = a ( text ) } {}
    ^ + ( eat a ) ( size o )
}

@ anothers b c → i {
    : ?String o ( text )
    : ~ ? String a ( text )
    ? c { = a ( id o ) } {}
    ^ + ( eat a ) ( size o )
}

@ main → i {
    ( nurl_println_int + + ( fresh T ) ( fresh F ) + ( anothers T ) ( anothers F ) )
    ^ 0
}
