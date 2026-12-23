// name_given_a_field_on_one_path_handed_back: `: ~ String m ( mk )  ? c { = m . p s } {}  ^ m`, p a parameter or a local
// On the other run m holds a value of its own, which goes to the caller. m was taken for the field on both, and its own value was released on the way out. Where the function takes the parameter over (a `sink`, a value kept on another path), the field goes back as a copy, under a second name and through a join too.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: heap-use-after-free
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: R { String s i n }

% Drop R { @ drop R b → v { ( nurl_print `drop ` ) } }

: B { String s ? String o }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( txt ) @ ?String { T ( txt ) } } }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ of_a_parameter b c B p → String { : ~ String m ( txt ) ? c { = m . p s } {} ^ m }

@ in_a_block b c B p → String { : ~ String m ( txt ) ? c { = m { . p s } } {} ^ m }

@ an_option b c B p → ?String { : ~ ? String m @ ?String { T ( txt ) } ? c { = m . p o } {} ^ m }

@ of_a_local b c → String { : B w ( mkb ) : ~ String m ( txt ) ? c { = m . w s } {} ^ m }

@ of_a_sink b c sink B p → String { : ~ String m ( txt ) ? c { = m . p s } {} ^ m }

@ named_twice b c sink B p → String { : String a . p s : ~ String m ( txt ) = m a : String w m ^ w }

@ joined b c sink B p → String { : ~ String m ( txt ) ? c { = m . p s } {} : String w ? c m ( txt ) ^ w }

@ by_a_block_arm b c sink B p → String { : ~ String m ( txt ) ? c { = m . p s } {} : String w ? c { m } { ( txt ) } ^ w }

@ joined_straight b c sink B p → String { : String m ? c . p s ( txt ) ^ m }

@ under_its_own_name b c sink B p → String { : ~ String m ( txt ) ? c { = m . p s } {} { : String m m ^ m } }

@ in_an_option b c sink B p → ?String { : ~ String m ( txt ) = m . p s ^ @ ?String { T m } }

@ taken sink String x → i { ^ ( string_len x ) }

@ to_a_sink b c sink B p → i { : ~ String m ( txt ) = m . p s ^ ( taken m ) }

@ kept_elsewhere ( Vec R ) l b keep R p → String {
    ? keep { ( vec_push [R] l p ) ^ ( txt ) } {}
    : String a . p s
    : ~ String t ( txt )
    = t a
    : String w t
    ^ w
}

@ both b c → i {
    : B p ( mkb )
    : ~ i n + ( string_len ( of_a_parameter c p ) ) ( string_len ( in_a_block c p ) )
    = n + n + ( len ( an_option c p ) ) ( string_len ( of_a_local c ) )
    = n + n ( string_len ( of_a_sink c ( mkb ) ) )
    = n + n + ( string_len ( named_twice c ( mkb ) ) ) ( string_len ( joined c ( mkb ) ) )
    = n + n + ( string_len ( by_a_block_arm c ( mkb ) ) ) ( string_len ( joined_straight c ( mkb ) ) )
    = n + n + ( string_len ( under_its_own_name c ( mkb ) ) ) ( len ( in_an_option c ( mkb ) ) )
    = n + n ( to_a_sink c ( mkb ) )
    : ~ ( Vec R ) l ( vec_new [R] )
    : R r @ R { ( txt ) 1 }
    = n + n ( string_len ( kept_elsewhere l c r ) )
    ^ + n + ( string_len . p s ) ( len . p o )
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
