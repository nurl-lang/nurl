// enum_with_no_copy_given_away_by_a_closure_runs_clean: `: ( @ i ) g \ → i { ^ ( eat a ) }`, `a` an enum whose payload has a destructor and no copy: the binding, the parameter or the environment that had `a` released it once more, as nobody told it that the body gives it away.
// map: §2.7, §7.5 | A2 | runs-clean | - | AGORA-1826
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print ( nurl_str_int . h n ) ) } }

: | G { Full H Bare i }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us G x → i { ^ ?? x { Full q → . q n Bare q → q } }

@ eat sink G x → i { ^ ( us x ) }

@ keep b c G x ( Vec G ) v → i { ? c { ( vec_push [G] v x ) } {} ^ 1 }

@ handed ( @ i ) f → i { ^ ( f ) }

@ of_a_local b c → i {
    : G a ( mk 1 )
    : ~ G vv a
    = vv a
    : G z vv
    : ( @ i ) g \ → i { ? c { ^ ( eat z ) } {} ^ 0 }
    ^ ( handed g )
}

@ of_a_parameter sink G a → i {
    : ( @ i ) g \ → i { ^ ( eat a ) }
    ^ ( g )
}

@ of_one_it_may_take G a b c → i {
    ? c { : ( @ i ) g \ → i { ^ ( eat a ) } ^ ( g ) } {}
    ^ 0
}

@ nested → i {
    : G a ( mk 1 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( eat a ) } ^ ( h ) }
    ^ ( g )
}

@ into_a_vec b c → i {
    : G a ( mk 1 )
    : ( Vec G ) v ( vec_new [G] )
    : ( @ i ) g \ → i { ^ ( keep c a v ) }
    ^ ( g )
}

@ main → i {
    : ~ i n + ( of_a_local T ) ( of_a_local F )
    = n + n ( of_a_parameter ( mk 1 ) )
    = n + n + ( of_one_it_may_take ( mk 1 ) T ) ( of_one_it_may_take ( mk 1 ) F )
    = n + n ( nested )
    = n + n + ( into_a_vec T ) ( into_a_vec F )
    ( nurl_print `\n` )
    ? != n 6 { ( nurl_eprintln `probe check failed: a closure read a wrong value` ) } {}
    ^ 0
}
