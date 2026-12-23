// name_given_a_field_on_one_path_handed_back: `: ~ String m ( mk )  ? c { = m . p s } {}  ^ m`, p a parameter or a local
// On the other run m holds a value of its own, which goes to the caller. m was taken for the field on both, and its own value was released on the way out.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: heap-use-after-free
$ `stdlib/core/string.nu`

: B { String s ? String o }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( txt ) @ ?String { T ( txt ) } } }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ of_a_parameter b c B p → String { : ~ String m ( txt ) ? c { = m . p s } {} ^ m }

@ in_a_block b c B p → String { : ~ String m ( txt ) ? c { = m { . p s } } {} ^ m }

@ an_option b c B p → ?String { : ~ ? String m @ ?String { T ( txt ) } ? c { = m . p o } {} ^ m }

@ of_a_local b c → String { : B w ( mkb ) : ~ String m ( txt ) ? c { = m . w s } {} ^ m }

@ both b c → i {
    : B p ( mkb )
    : ~ i n + ( string_len ( of_a_parameter c p ) ) ( string_len ( in_a_block c p ) )
    = n + n + ( len ( an_option c p ) ) ( string_len ( of_a_local c ) )
    ^ + n + ( string_len . p s ) ( len . p o )
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
