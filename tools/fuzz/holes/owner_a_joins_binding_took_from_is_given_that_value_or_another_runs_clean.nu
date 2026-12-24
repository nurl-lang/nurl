// owner_a_joins_binding_took_from_is_given_that_value_or_another_runs_clean: 'e' holds
// 'm''s value for its own lifetime, and 'm' is given it back by a join, a value block or
// an arm of its own, or is given another one. The old value goes once, and only where
// nothing holds it any more.
// map: §2.2 | A3 | runs-clean | - | an owner takes back what a join's binding took from it only where it still holds that value, and an '=' that gives it its own value releases nothing
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ texts → ( Vec String ) {
    : ~ ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( text ) )
    ^ v
}

@ want String m s what → v {
    ? != ( string_len m ) 30 { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ by_a_join b c b d → v {
    : ~ String m ( text )
    ? T {
        : String e ? c m ( text )
        = m ? d e ( text )
    } {}
    ( want m `by a join` )
    ? T {
        : String e ? c m ( text )
        = m ? d { e } { ( text ) }
    } {}
    ( want m `by a join with braces` )
}

@ by_a_block b c b d → v {
    : ~ String m ( text )
    ? T {
        : String e ? c m ( text )
        : String f ? d e ( text )
        = m { ? c f ( text ) }
    } {}
    ( want m `by a block` )
}

@ in_a_loop b c b d → v {
    : ~ String m ( text )
    : ~ i k 0
    ~ < k 3 {
        : String e ? c m ( text )
        = m ? d e ( text )
        = k + k 1
    }
    ( want m `in a loop` )
}

@ another_value b c b d → v {
    : ( Vec String ) v ( texts )
    : ~ String m ( text )
    ? T {
        : String e ? c m ( text )
        ? d { = m ( text ) } { = m ( vec_at [String] v 0 ) }
        ( want e `the binding` )
    } {}
    ( want m `another value` )
}

@ all b c b d → v {
    ( by_a_join c d )
    ( by_a_block c d )
    ( in_a_loop c d )
    ( another_value c d )
}

@ main → i {
    ( all T T )
    ( all T F )
    ( all F T )
    ( all F F )
    ^ 0
}
