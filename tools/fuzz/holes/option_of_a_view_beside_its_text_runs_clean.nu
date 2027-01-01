// option_of_a_view_beside_its_text_runs_clean: AGORA-2231 — `: ?s o @ ?s { T ( string_data t ) }  ^ @ Q { o t }`: the option owns nothing, but the literal was copied for the caller as if it lent it: `t`, moved into the literal, leaked, and the copy's option viewed it on.
// map: §7.6 | A2 | runs-clean | - | AGORA-2231: a name for an option of a view is no lend in a literal handed back
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: Q { ? s o String text }

@ named i n → Q { : String t ( mks n ) : ?s o @ ?s { T ( string_data t ) } ^ @ Q { o t } }

@ given ? s o i n → Q { : ?s mine ?? o { T x → @ ?s { T x } F → @ ?s { F } } ^ @ Q { mine ( mks n ) } }

@ show Q q → v { ?? . q o { T x → ( nurl_println x ) F → ( nurl_println `none` ) } ( nurl_println ( string_data . q text ) ) }

@ main → i {
    ( show ( named 1 ) )
    ( show ( given @ ?s { T `a literal` } 2 ) )
    ( show ( given @ ?s { F } 3 ) )
    ^ 0
}
