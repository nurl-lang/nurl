// (AGORA-1187) A join of views: raw text an option's arms give, a view of
// the String in one arm (`string_data`) and a literal in the other. nurlc
// stores the address each arm gives: a view, of static text or of the
// String the option holds, copied by the join (__view_join).

$ `stdlib/core/string.nu`

@ maybe i n → ?String {
    ? > n 0 { ^ @ ?String { T ( string_from `abc` ) } } {}
    ^ @ ?String { F }
}

@ main → i {
    : ?String key ( maybe 1 )
    : s k ?? key {
        T s → ( string_data s )
        F → ``
    }
    ( puts k )
    ^ - ( nurl_str_len k ) 3
}
