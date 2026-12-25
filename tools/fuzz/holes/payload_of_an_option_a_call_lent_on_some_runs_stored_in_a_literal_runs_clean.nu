// payload_of_an_option_a_call_lent_on_some_runs_stored_in_a_literal_runs_clean: `: ?String q ( picko c p )`, and the payload of `q` stored in an option literal or a field, by its name or another: on the runs the call made a new option, `p` keeps its own
// main a089adc5d: `p` gave its value up on every run, and it leaked where the call had made a new one.
// map: §7.6 | B | runs-clean | - | AGORA-1837: the payload of an option a call may have lent, stored: only the owner whose value it is gives it up
$ `stdlib/core/string.nu`

: B { String f i k }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ picko b c ? String x → ?String { ? c { ^ x } {} ^ @ ?String { T ( mk 5 ) } }

@ len ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }

@ f1 b c → i {
    : ?String p @ ?String { T ( mk 1 ) }
    : ?String q ( picko c p )
    ^ ?? q { T a → { : String v a : ?String y @ ?String { T v } ^ ( len y ) } F → 0 }
}

@ f2 b c → i {
    : ?String p @ ?String { T ( mk 1 ) }
    : ?String q ( picko c p )
    ^ ?? q { T a → { : ?String y @ ?String { T a } ^ ( len y ) } F → 0 }
}

@ f3 b c → i {
    : ?String p @ ?String { T ( mk 1 ) }
    : ?String q ( picko c p )
    ^ ?? q { T a → { : String v a : ~ B y @ B { ( mk 7 ) 1 } = . y f v ^ ( string_len . y f ) } F → 0 }
}

@ both b c → i { ^ + ( f1 c ) + ( f2 c ) ( f3 c ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( both T ) ( both F ) 186 `the values read` )
    ^ 0
}
