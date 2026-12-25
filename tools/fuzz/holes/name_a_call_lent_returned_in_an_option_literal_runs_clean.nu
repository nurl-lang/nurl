// name_a_call_lent_returned_in_an_option_literal_runs_clean: `: String v ( id a )  ^ @ ?String { T v }`: the option takes the value over from the local that owns it
// main a089adc5d: the local gave it up and the option was given a copy: the value leaked.
// map: §7.6 | B | runs-clean | - | AGORA-1837: a local a call lent back, handed back in an option literal
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk 5 ) }

@ len ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }

@ g1 b c → ?String {
    : ~ String a ( mk 1 )
    : String b ( pick c a )
    : String v ( id b )
    ^ @ ?String { T v }
}

@ g2 → ?String {
    : ~ ? String q @ ?String { T ( mk 1 ) }
    ?? q { T a → { : String v ( id a ) ^ @ ?String { T v } } F → { ^ @ ?String { F } } }
}

@ both b c → i { : ?String r ( g1 c ) : ?String s ( g2 ) ^ + ( len r ) ( len s ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( both T ) ( both F ) 124 `the values read` )
    ^ 0
}
