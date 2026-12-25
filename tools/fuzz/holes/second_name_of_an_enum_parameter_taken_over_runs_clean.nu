// second_name_of_an_enum_parameter_taken_over_runs_clean: an enum that cannot be
// copied, in a `sink` parameter, is handed on under another name as a struct is.
// map: §2.2 | A2 | runs-clean | - | its parameter had an owner slot of its own, which a second name did not find (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | E { Has H None }

: P { E e i k }

@ mk i n → E { ^ @ E { Has @ H { n ( string_from `a text that is long enough for the heap` ) } } }

@ see E e → i { ^ ?? e { Has h → + . h n ( string_len . h t ) None → 0 } }

@ eat sink E e → i { ^ ( see e ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ to_a_sink sink E p → i { : E k p ^ ( eat k ) }

@ to_a_sink_on_some_runs sink E p b c → i {
    : ~ E k p
    ? c { ^ ( eat k ) } {}
    ^ ( see k )
}

@ pushed sink E p → i {
    : E k p
    : ( Vec E ) v ( vec_new [E] )
    ( vec_push [E] v k )
    ^ ( see ( vec_at [E] v 0 ) )
}

@ in_a_literal sink E p → P { : ~ E k p ^ @ P { k 1 } }

@ handed_back sink E p → E { : E k p ^ k }

@ joined sink E p b c → i { : ~ E k ? c p ( mk 9 ) ^ ( eat k ) }

@ lent E p → i { : E k p ^ ( see k ) }

@ main → i {
    ( check == ( to_a_sink ( mk 1 ) ) 40 `a sink` )
    ( check == ( to_a_sink_on_some_runs ( mk 2 ) T ) 41 `a sink on some runs` )
    ( check == ( to_a_sink_on_some_runs ( mk 3 ) F ) 42 `no sink on the others` )
    ( check == ( pushed ( mk 4 ) ) 43 `a push` )
    : P w ( in_a_literal ( mk 5 ) )
    ( check == ( see . w e ) 44 `a literal` )
    : E r ( handed_back ( mk 6 ) )
    ( check == ( see r ) 45 `a return` )
    ( check == ( joined ( mk 7 ) T ) 46 `a join` )
    ( check == ( joined ( mk 8 ) F ) 48 `a join's other arm` )
    ( check == ( lent r ) 45 `a parameter that is only read` )
    ^ 0
}
