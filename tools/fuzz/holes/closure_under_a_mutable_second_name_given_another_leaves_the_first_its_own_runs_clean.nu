// closure_under_a_mutable_second_name_given_another_leaves_the_first_its_own_runs_clean: `: ~ ( @ i ) z a  = z ( mk 7 )  ( a )`: the `:` moved a's environment to z, the `=` released it there, and a was called after it.
// map: §2.8, §7.5 | A2 | runs-clean | - | AGORA-1891
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → ( @ i ) {
    : String t ( string_from `a text long enough for the heap` )
    ^ \ → i { ^ + n ( string_len t ) }
}

@ id ( @ i ) x → ( @ i ) { ^ x }

@ eat sink ( @ i ) x → i { ^ ( x ) }

@ on_a_path b c → i {
    : ~ ( @ i ) a ( mk 1 )
    : ~ ( @ i ) z a
    ? c { = z ( mk 7 ) } {}
    ^ + ( a ) ( z )
}

@ by_a_binding → i {
    : ( @ i ) a ( mk 1 )
    : ( @ i ) q ( mk 2 )
    : ~ ( @ i ) z a
    = z q
    ^ + + ( a ) ( q ) ( z )
}

@ by_its_own → i {
    : ( @ i ) a ( mk 1 )
    : ~ ( @ i ) z a
    = z ( id a )
    ^ + ( a ) ( z )
}

@ in_a_loop → i {
    : ( @ i ) a ( mk 1 )
    : ~ ( @ i ) z a
    : ~ i k 0
    ~ < k 3 { = z ( mk k ) = k + k 1 }
    ^ + ( a ) ( z )
}

@ popped → i {
    : ( Vec ( @ i ) ) v ( vec_new [( @ i )] )
    ( vec_push [( @ i )] v ( mk 1 ) )
    ^ ?? ( vec_pop [( @ i )] v ) {
        T a → {
            : ~ ( @ i ) z a
            = z ( mk 7 )
            + ( a ) ( z )
        }
        F → 0
    }
}

@ given_away → i {
    : ( @ i ) a ( mk 1 )
    : ~ ( @ i ) z a
    : i r ( eat z )
    ^ + r ( a )
}

@ main → i {
    : i n + + + ( on_a_path T ) ( on_a_path F ) + ( by_a_binding ) ( by_its_own ) + + ( in_a_loop ) ( popped ) ( given_away )
    ? != n 495 { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` ( nurl_str_int n ) ) ) } {}
    ^ 0
}
