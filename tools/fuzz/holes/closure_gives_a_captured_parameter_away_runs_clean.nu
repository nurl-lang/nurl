// closure_gives_a_captured_parameter_away_runs_clean: `@ go String x → i { : ( @ i ) k \ → i { ^ ( eat x ) }  ^ ( k ) }`: the closure gives the parameter to a `sink`, so the function takes it over, and released it again on its way out.
// Run at once, by another function, on some paths and never; a String, a struct, an option and a Vec; handed to a function that gives it on, pushed and put into a literal.
// map: §7.5, §7.6 | A2 | runs-clean | - | AGORA-1826
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String s i id }

@ tx → String { ^ ( string_from `a text long enough for the heap` ) }

@ mv → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( tx ) ) ^ v }

@ run ( @ i ) g → i { ^ ( g ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ give String x → i { ^ ( eat x ) }

@ eate sink E x → i { ^ ( string_len . x s ) }

@ eato sink ? String x → i { ^ ?? x { T s → ( string_len s ) F → 0 } }

@ eatv sink ( Vec String ) x → i { ^ ( vec_len [String] x ) }

@ once String x → i { : ( @ i ) k \ → i { ^ ( eat x ) } ^ ( k ) }

@ given String x → i { ^ ( run \ → i { ^ ( give x ) } ) }

@ on_a_path String x b c → i {
    : ( @ i ) k \ → i { ? c { ^ ( eat x ) } {} ^ ( string_len x ) }
    ^ ( k )
}

@ never String x → i { : ( @ i ) k \ → i { ^ ( eat x ) } ^ 31 }

@ pushed String x → i {
    : ( @ i ) k \ → i {
        : ~ ( Vec String ) w ( vec_new [String] )
        ( vec_push [String] w x )
        ^ ( string_len ( vec_at [String] w 0 ) )
    }
    ^ ( k )
}

@ in_a_struct E x → i { : ( @ i ) k \ → i { ^ ( eate x ) } ^ ( run k ) }

@ in_an_option ? String x → i { : ( @ i ) k \ → i { ^ ( eato x ) } ^ ( k ) }

@ a_vec ( Vec String ) x → i { : ( @ i ) k \ → i { ^ ( eatv x ) } ^ ( k ) }

@ main → i {
    : i n + + + + + + + ( once ( tx ) ) ( given ( tx ) ) ( on_a_path ( tx ) T ) ( on_a_path ( tx ) F ) ( never ( tx ) ) ( pushed ( tx ) ) ( in_a_struct @ E { ( tx ) 1 } ) ( in_an_option @ ?String { T ( tx ) } )
    ? != n 248 { ( nurl_eprintln `probe check failed: a text is not what it was` ) } {}
    ? != ( a_vec ( mv ) ) 1 { ( nurl_eprintln `probe check failed: the Vec lost its text` ) } {}
    ^ 0
}
