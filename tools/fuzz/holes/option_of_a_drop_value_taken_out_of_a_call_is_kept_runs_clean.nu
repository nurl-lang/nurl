// option_of_a_drop_value_taken_out_of_a_call_is_kept_runs_clean: a field read out of a call's
// result is a value of its own where the call handed the result over: a
// literal and a field take it in, one that cannot be copied too, and what they
// replace and what they hold are each released once.
// map: §2.2 | A3 | runs-clean | - | a field taken out of a fresh call result moves into its keeper
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0
: Res { i n }

% Drop Res { @ drop Res r → v { = g_gone + g_gone . r n } }

@ res i n → Res { = g_made + g_made n ^ @ Res { n } }

: Held { ? Res f i k }
: Named { ? String f i k }

@ open i n → ?? Res { ? > n 0 { ^ @ ?? Res { T @ ?Res { T ( res n ) } } } {} ^ @ ?? Res { F } }

@ named → ?? String { ^ @ ?? String { T @ ?String { T ( string_from `a text of its own, long enough` ) } } }

@ size Held h → i { ?? . h f { T r → { ^ . r n } F → { ^ 0 } } }

@ in_a_literal i n → i { : Held h @ Held { . ( open n ) 1 1 } ^ ( size h ) }

@ in_a_field i n → i {
    : ~ Held h @ Held { @ ?Res { T ( res 100 ) } 1 }
    = . h f . ( open n ) 1
    ^ ( size h )
}

@ copyable → i {
    : ~ Named h @ Named { @ ?String { F } 1 }
    = . h f . ( named ) 1
    ?? . h f { T s → { ^ ( string_len s ) } F → { ^ 0 } }
}

@ check i got i want s what → v {
    ? == got want {} { ( nurl_eprint `probe check failed: ` ) ( nurl_eprint what ) ( nurl_eprint `\n` ) }
}

@ main → i {
    ( check ( in_a_literal 7 ) 7 `a literal's field` )
    ( check ( in_a_literal 0 ) 0 `a literal's field, nothing there` )
    ( check ( in_a_field 9 ) 9 `a field` )
    ( check ( in_a_field 0 ) 0 `a field, nothing there` )
    ( check ( copyable ) 30 `a String` )
    ( check g_gone g_made `each value released once` )
    ^ 0
}
