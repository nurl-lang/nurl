// joins_binding_or_second_name_given_to_an_outer_binding_runs_clean: 'z' outlives
// what it is given: a value a ': ~' binding of a join borrows is copied in, and so
// is one an arm in braces names; a cursor's owner gives its value up.
// map: §2.2 | A2 | runs-clean | - | an outer binding given a borrow owns what it holds (AGORA-1488)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: W { ( Vec String ) a i n }

@ text s x → ( Vec String ) {
    : ~ ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from ( nurl_str_cat x ` and more text that is on the heap` ) ) )
    ^ v
}

@ first ( Vec String ) v → i { ^ ( nurl_str_get ( string_data ( vec_at [String] v 0 ) ) 0 ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ eat sink ( Vec String ) v → v {}

@ mutable_join b c b d → v {
    : ~ ( Vec String ) z ( text `z` )
    {
        : ~ ( Vec String ) m ( text `m` )
        : ~ ( Vec String ) e ? c m ( text `e` )
        ? d { = z e } { = z ? T e ( text `n` ) }
    }
    ( check == ( first z ) ? c 109 101 `a join's mutable binding` )
}

@ arm_in_braces b c → v {
    : ~ ( Vec String ) z ( text `z` )
    {
        : W w @ W { ( text `w` ) 1 }
        : ( Vec String ) e . w a
        = z ? c { e } { ( text `n` ) }
    }
    ( check == ( first z ) ? c 119 110 `an arm in braces` )
}

@ field_reader → v {
    : ~ ( Vec String ) z ( text `z` )
    {
        : W w @ W { ( text `w` ) 1 }
        : ( Vec String ) e . w a
        = z e
        ( eat e )
    }
    ( check == ( first z ) 119 `a field's reader` )
}

@ cursor → v {
    : ~ ( Vec String ) z ( text `z` )
    {
        : ~ ( Vec String ) m ( text `m` )
        : ~ ( Vec String ) e m
        = z e
        = m ( text `n` )
        ( check == ( first m ) 110 `the owner's new value` )
    }
    ( check == ( first z ) 109 `a cursor` )
}

@ back b c → v {
    : ~ ( Vec String ) m ( text `m` )
    : ~ ( Vec String ) e ? c m ( text `e` )
    = m e
    ( check == ( first m ) ? c 109 101 `given back` )
}

@ main → i {
    ( mutable_join T T ) ( mutable_join T F ) ( mutable_join F T ) ( mutable_join F F )
    ( arm_in_braces T ) ( arm_in_braces F )
    ( field_reader ) ( cursor ) ( back T ) ( back F )
    ^ 0
}
