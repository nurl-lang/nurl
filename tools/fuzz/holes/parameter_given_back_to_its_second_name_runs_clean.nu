// parameter_given_back_to_its_second_name_runs_clean: `: ~ H v p  = v p`, `p` a
// parameter that the function takes over by pushing `v`: `v` borrows `p`'s value at its
// binding, so the assignment releases nothing.
// map: §2.4 | A2 | runs-clean | - | the assignment released the value it stored, in v0.105.0 too; a new value left `p`'s to nobody (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ given_back H p → i {
    : ~ H v p
    = v p
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y v )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ on_some_runs b c H p → i {
    : ~ H v p
    ? c { = v p } {}
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y v )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ another_first H p → i {
    : ~ H v p
    = v ( mk 5 )
    : i r ( see v )
    = v p
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y v )
    ^ + * 10 r ( see ( vec_at [H] y 0 ) )
}

@ another H p → i {
    : ~ H v p
    = v ( mk 5 )
    : i r ( see p )
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y v )
    ^ + * 10 r ( see ( vec_at [H] y 0 ) )
}

@ declared sink H p → i {
    : ~ H v p
    = v p
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y v )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ main → i {
    ( check == ( given_back ( mk 1 ) ) 1 `given back` )
    ( check == ( on_some_runs T ( mk 2 ) ) 2 `given back on this run` )
    ( check == ( on_some_runs F ( mk 2 ) ) 2 `not on this one` )
    ( check == ( another_first ( mk 1 ) ) 51 `another value first` )
    ( check == ( another ( mk 1 ) ) 15 `another value, and the parameter read` )
    ( check == ( declared ( mk 1 ) ) 1 `a sink parameter` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
