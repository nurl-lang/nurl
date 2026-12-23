// option_of_a_drop_value_named_out_of_a_parameter_is_lent_in_a_returned_literal_runs_clean: a name
// for a field of a parameter shows what the caller's struct holds. Put in the
// literal a function returns, it is lent back, as the field named directly
// is: the caller's struct still releases it, once.
// map: §2.2 | A3 | runs-clean | - | `: ?Res x . h f  ^ @ Held { x 1 }` lends the field, as `^ @ Held { . h f 1 }` does
$ `stdlib/core/string.nu`

: ~ i g_gone 0
: Res { String s i n }

% Drop Res { @ drop Res r → v { = g_gone + g_gone + . r n ( string_len . r s ) } }

: Held { ? Res f i k }

@ again Held h → Held { : ?Res x . h f ^ @ Held { x 2 } }

@ wrap Held h → ?? Res { : ~ ? Res x . h f ^ @ ?? Res { T x } }

@ size ? Res o → i { ?? o { T r → { ^ + . r n ( string_len . r s ) } F → { ^ 0 } } }

@ use → i {
    : Held h @ Held { @ ?Res { T @ Res { ( string_from `a text of its own` ) 5 } } 1 }
    : Held a ( again h )
    : ?? Res w ( wrap h )
    ^ + ( size . a f ) ?? w { T o → ( size o ) F → 0 }
}

@ main → i {
    ? != ( use ) 44 { ( nurl_eprintln `probe check failed: the lent field reads another value` ) } {}
    ? != g_gone 22 { ( nurl_eprintln `probe check failed: the value was not released exactly once` ) } {}
    ^ 0
}
