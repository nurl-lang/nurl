// sink_parameters_a_condition_picks_go_into_a_field: `= . q e ? c x z`, x and z `sink` parameters of a type with no copy: the one picked goes into the field, the other is released at the end.
// Closed: the store takes what the arms name of this function's own (agora #1439).
// map: §7.6 | A2 | runs-clean | - | a join of `sink` parameters stored in a field
$ `stdlib/core/string.nu`

: Entry { String s i id }

% Drop Entry { @ drop Entry x → v { ( nurl_println_int + . x id ( string_len . x s ) ) } }

: Box { Entry e i k }

@ mk i n → Entry { ^ @ Entry { ( string_from `a text long enough for the heap` ) n } }

@ may i n → ?Entry { ^ ? > n 1 @ ?Entry { T ( mk n ) } @ ?Entry { F } }

@ picked sink Entry x sink Entry z i n → i {
    : ~ Box q @ Box { ( mk 5 ) 1 }
    = . q e ? > n 2 x z
    ^ . . q e id
}

@ nested sink Entry x sink Entry z inout Box d i n → i {
    = . d e ? > n 2 x ? > n 1 z x
    ^ . . d e id
}

@ matched sink Entry x sink Entry z sink ? Entry w i n → i {
    : ~ Box q @ Box { ( mk 5 ) 1 }
    ? > n 0 { = . q e ?? w { T e → ? > n 2 e z F → { ( nurl_println_int n ) x } } } {}
    ^ . . q e id
}

@ main → i {
    : ~ Box d @ Box { ( mk 50 ) 1 }
    : ~ i n 0
    ~ < n 4 {
        ( nurl_println_int ( picked ( mk + 10 n ) ( mk + 20 n ) n ) )
        ( nurl_println_int ( nested ( mk + 30 n ) ( mk + 40 n ) d n ) )
        ( nurl_println_int ( matched ( mk + 60 n ) ( mk + 70 n ) ( may + 80 n ) n ) )
        = n + n 1
    }
    ^ 0
}
