// diag_raw_field_given_a_temporary_handed_back.nu — `( same ( nurl_str_int n ) )`
// hands back the string made for the call. In a raw string field, an option's
// payload or an enum's nobody owns it, though `same` hands over none of its own:
// it leaked (AGORA-2082).
$ `stdlib/core/string.nu`

: R { s t i n }

: | E { Text s None }

@ same s x → s { ^ x }

@ second s a s b → s { ^ ? == 0 ( nurl_str_len a ) a b }

@ in_a_literal i n → i {
    : R r @ R { ( same ( nurl_str_int n ) ) 1 }
    ^ ( nurl_str_len . r t )
}

@ in_a_field i n → i {
    : ~ R r @ R { `` 1 }
    = . r t ( second `x` ( nurl_str_int n ) )
    ^ ( nurl_str_len . r t )
}

@ in_an_option i n → b {
    : ?s o @ ?s { T ( same ( nurl_str_int n ) ) }
    ^ ?? o { T x → != 0 ( nurl_str_len x ) F → F }
}

@ in_an_enum i n → b {
    : E e @ E { Text ( same ( nurl_str_int n ) ) }
    ^ ?? e { Text x → != 0 ( nurl_str_len x ) None → F }
}

@ of_a_binding i n → i {
    : s t ( nurl_str_int n )
    : R r @ R { ( same t ) 1 }
    ^ ( nurl_str_len . r t )
}

@ main → i { ^ 0 }
