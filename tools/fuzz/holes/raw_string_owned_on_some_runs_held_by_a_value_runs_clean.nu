// raw_string_owned_on_some_runs_held_by_a_value_runs_clean: `: s w ( mix x )  : P p @ P { w 1 }`, mix's result its argument on some runs and a new string on others; w or a second name of it in a field, an option, a slice, a Vec, a closure that reads it, hands it back, falls off with it, gives it to a `sink`
// Closed (AGORA-1756): w releases its string at the end of its scope on the runs it owns it; what holds a view of it ends before.
// main 1d04febad: LeakSanitizer; a closure that hands w back did not build.
// map: §2.13 | A2 | runs-clean | - | AGORA-1756: views of an owner on some runs, held by values
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { s a i n }

@ mix s x i k → s { ? > k 0 { ^ x } {} ^ ( nurl_str_cat x ` and a long string on the heap` ) }

@ in_a_field s x i k → i { : s w ( mix x k ) : P p @ P { w 1 } ^ + . p n ( nurl_str_len . p a ) }

@ in_an_option s x i k → i { : s w ( mix x k ) : s u w : ?s o @ ?s { T u } ^ ?? o { T q → ( nurl_str_len q ) F → 0 } }

@ in_a_vec s x i k → i {
    : s w ( mix x k )
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v w )
    : [s l [s | w x]
    ^ + ( nurl_str_len ( vec_at [s] v 0 ) ) ( nurl_str_len . l 0 )
}

@ eats sink s x → i { ^ ( nurl_str_len x ) }

@ run ( @ i ) f → i { ^ ( f ) }

@ text ( @ s ) f → i { ^ ( nurl_str_len ( f ) ) }

@ in_a_closure s x i k → i {
    : s w ( mix x k )
    : ( @ i ) f \ → i { ^ ( nurl_str_len w ) }
    : ~ i n ( run f )
    = n + n ( text \ → s { ^ w } )
    = n + n ( text \ → s { ? > k 5 `1` w } )
    = n + n ( text \ → s { : s u w ^ ( nurl_str_cat u `x` ) } )
    ^ + n ( run \ → i { ^ ( eats w ) } )
}

@ total i k → i { ^ + + + ( in_a_field `a` k ) ( in_an_option `a` k ) ( in_a_vec `a` k ) ( in_a_closure `a` k ) }

@ main → i {
    ? | != ( total 0 ) 281 != ( total 1 ) 11 { ( nurl_eprintln `probe check failed: another string than the one held` ) ^ 1 } {}
    ^ 0
}
