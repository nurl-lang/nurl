// owner_a_joins_binding_took_from_is_handed_on_or_changed_runs_clean: 'e' holds 'm''s
// value on some runs, and 'm' is given away or changed while 'e' lives, and given
// another value or not. Each value is released once.
// map: §2.2 | A3 | runs-clean | - | an owner and the binding of a '?' that selected it answer for one value: whichever is handed on, changed or given another value answers for it from there (AGORA-1504)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: W { String a i n }

: X { W w }

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ mk → W { ^ @ W { ( text ) 1 } }

@ want W m s what → v {
    ? != ( string_len . m a ) 30 { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ eat sink W x → v {}

@ eat_text sink String x → v {}

@ renew inout W x → v { = x ( mk ) }

@ renew_text inout String x → v { = x ( text ) }

@ a_sink b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_sink` )
        ( eat m )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_sink` )
        } {}
    } {}
}

@ a_forward_sink b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_forward_sink` )
        ( late m )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_forward_sink` )
        } {}
    } {}
}

@ a_push b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_push` )
        ( vec_push [W] v m )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_push` )
        } {}
    } {}
}

@ itself b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before itself` )
        = m m
        ? r {
            = m ( mk )
            ( want m `the owner, after itself` )
        } {}
    } {}
}

@ a_literal b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_literal` )
        : X q @ X { m }
        ? r {
            = m ( mk )
            ( want m `the owner, after a_literal` )
        } {}
    } {}
}

@ a_field b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_field` )
        = . x w m
        ? r {
            = m ( mk )
            ( want m `the owner, after a_field` )
        } {}
    } {}
}

@ an_inout b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before an_inout` )
        ( renew m )
        ? r {
            = m ( mk )
            ( want m `the owner, after an_inout` )
        } {}
    } {}
}

@ a_field_inout b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_field_inout` )
        ( renew_text . m a )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_field_inout` )
        } {}
    } {}
}

@ a_field_store b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_field_store` )
        = . m a ( text )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_field_store` )
        } {}
    } {}
}

@ a_field_sink b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_field_sink` )
        ( eat_text . m a )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_field_sink` )
        } {}
    } {}
}

@ a_capture b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before a_capture` )
        : ( @ v ) g \ → v { = m ( mk ) }
        ( g )
        ? r {
            = m ( mk )
            ( want m `the owner, after a_capture` )
        } {}
    } {}
}

@ another_join b c b d b r → v {
    : ~ ( Vec W ) v ( vec_new [W] )
    : ~ X x @ X { ( mk ) }
    : ~ W m ( mk )
    ? d {
        : W e ? c m ( mk )
        ( want e `the binding, before another_join` )
        : W q ? d m ( mk )
        ? r {
            = m ( mk )
            ( want m `the owner, after another_join` )
        } {}
    } {}
}

@ late W x → v { ( eat x ) }

// …and of a type with no copy, which a closure gives away: 'e' answers when it runs.
: D { String a i n }

% Drop D { @ drop sink D x → v {} }

@ mkd → D { ^ @ D { ( text ) 1 } }

@ eat_d sink D x → v {}

: Pd { String a i n }

: P { Pd x Pd y }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

// …to a trait's method: which one is known once its receiver's type is.
% Taker [T] { @ take_in sink T x → v }

% Taker Pd { @ take_in sink Pd x → v {} }

@ field_given_to_a_method b c b d → v {
    : ~ P m @ P { @ Pd { ( text ) 1 } @ Pd { ( text ) 2 } }
    ? d {
        : P e ? c m @ P { @ Pd { ( text ) 1 } @ Pd { ( text ) 2 } }
        ( check == ( string_len . . e x a ) ( string_len . . m x a ) `e` )
        ( take_in . m x )
        ( check != ( string_len . . e y a ) 0 `the part that stays` )
    } {}
}

@ given_by_a_closure b c b d b r → v {
    : ~ D m ( mkd )
    ? d {
        : D e ? c m ( mkd )
        : ( @ v ) g \ → v { ( eat_d e ) }
        ( g )
        ? r { = m ( mkd ) } {}
    } {}
}

@ all b c b d b r → v {
    ( given_by_a_closure c d r )
    ( field_given_to_a_method c d )
    ( a_sink c d r )
    ( a_forward_sink c d r )
    ( a_push c d r )
    ( itself c d r )
    ( a_literal c d r )
    ( a_field c d r )
    ( an_inout c d r )
    ( a_field_inout c d r )
    ( a_field_store c d r )
    ( a_field_sink c d r )
    ( a_capture c d r )
    ( another_join c d r )
}

@ main → i {
    ( all T T T )
    ( all T T F )
    ( all F T T )
    ( all F T F )
    ( all T F F )
    ^ 0
}
