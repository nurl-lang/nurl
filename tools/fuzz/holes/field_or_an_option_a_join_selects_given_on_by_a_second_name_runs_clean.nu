// field_or_an_option_a_join_selects_given_on_by_a_second_name_runs_clean: the
// same for a field that is an option, beside a value of its own, under a second
// name (AGORA-1547).
// map: §2.2, §7.6 | A2 | runs-clean | - | …an option's field, by a second name
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { ? String o i k }

@ eat sink ? String x → i { ^ ?? x { T s → ( string_len s ) F → 0 } }

@ f b c → i {
    : W w @ W { @ ?String { T ( txt ) } 1 }
    : ~ ? String j ? c . w o @ ?String { T ( txt ) }
    : ?String k j
    ^ + ( eat k ) ?? . w o { T s → ( string_len s ) F → 0 }
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
