// field_replaced_in_a_second_name_of_a_value_with_no_copy_runs_clean: `: ~ Job j
// from` borrows, and a field of `j` goes to mem_replace, which takes out what it
// holds and leaves another. `j` owns the value from that call on, whichever way the
// field gets there.
// map: §2.4, §7.6 | A2 | runs-clean | - | `from` released what had been taken out, and nobody what was left (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: Job { H w String s i k }

@ mkj i n → Job { ^ @ Job { ( mk n ) ( string_from `a name that is long enough` ) 0 } }

@ num Job j → i { ^ + ( see . j w ) - ( string_len . j s ) 26 }

@ taken_out sink Job from → H {
    : ~ Job j from
    ^ ( mem_replace [H] . j w ( mk 9 ) )
}

@ of_a_local b c → i {
    : Job a ( mkj 1 )
    : ~ Job j a
    ? c { : H old ( mem_replace [H] . j w ( mk 9 ) ) } {}
    ^ ( num j )
}

@ in_a_loop → i {
    : Job a ( mkj 1 )
    : ~ Job j a
    : ~ i r 0
    : ~ i k 0
    ~ < k 3 {
        = k + k 1
        : H old ( mem_replace [H] . j w ( mk + k 1 ) )
        = r + * 10 r ( see old )
    }
    ^ + * 10 r ( num j )
}

@ change inout H h i n → H { ^ ( mem_replace [H] h ( mk n ) ) }

@ by_a_function → i { : Job a ( mkj 1 ) : ~ Job j a : H old ( change . j w 9 ) ^ + * 10 ( see old ) ( num j ) }

@ by_a_closure → i {
    : Job a ( mkj 1 )
    : ~ Job j a
    : ( @ v ) g \ → v { : H old ( mem_replace [H] . j w ( mk 9 ) ) }
    ( g )
    ^ ( num j )
}

@ given_another inout H h → v { = h ( mk 9 ) }

@ a_new_value b c → i { : Job a ( mkj 1 ) : ~ Job j a ? c { ( given_another . j w ) } {} ^ ( num j ) }

@ main → i {
    { : H h ( taken_out ( mkj 1 ) ) ( check == ( see h ) 1 `taken out of a sink parameter` ) }
    ( check == ( of_a_local T ) 9 `of a local, on some runs` )
    ( check == ( of_a_local F ) 1 `of a local, not on the others` )
    ( check == ( in_a_loop ) 1234 `in every round` )
    ( check == ( by_a_function ) 19 `by a function` )
    ( check == ( by_a_closure ) 9 `by a closure` )
    ( check == ( a_new_value T ) 9 `a new value` )
    ( check == ( a_new_value F ) 1 `no new value` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
