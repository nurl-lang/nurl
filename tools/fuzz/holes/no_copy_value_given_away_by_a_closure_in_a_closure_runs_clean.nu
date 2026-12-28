// no_copy_value_given_away_by_a_closure_in_a_closure_runs_clean: a closure made in a closure's body gives away a value with no copy that the outer one captured: where the inner one never ran the value was released by nobody, and one closure deeper it was released twice.
// map: §2.7, §7.5 | A2 | runs-clean | - | AGORA-1935
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print ( nurl_str_int . h n ) ) ( nurl_print `d ` ) } }

: | G { Full H Bare i }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us G x → i { ^ ?? x { Full q → . q n Bare q → q } }

@ eat sink G x → i { ^ ( us x ) }

@ never b c → i {
    : G a ( mk 1 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( eat a ) } ? c { ^ ( h ) } {} ^ 0 }
    ^ ( g )
}

@ param sink G a b c → i {
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( eat a ) } ? c { ^ ( h ) } {} ^ 0 }
    ^ ( g )
}

@ outer_never b c → i {
    : G a ( mk 2 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( eat a ) } ^ ( h ) }
    ? c { ^ ( g ) } {}
    ^ 0
}

@ three b c b d → i {
    : G a ( mk 3 )
    : ( @ i ) g \ → i {
        : ( @ i ) h \ → i { : ( @ i ) k \ → i { ^ ( eat a ) } ? d { ^ ( k ) } {} ^ 0 }
        ? c { ^ ( h ) } {}
        ^ 0
    }
    ^ ( g )
}

@ inner_arm b c → i {
    : G a ( mk 4 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ? c { ^ ( eat a ) } {} ^ 0 } ^ ( h ) }
    ^ ( g )
}

@ inner_reads b c → i {
    : G a ( mk 5 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( us a ) } ? c { ^ + ( h ) ( h ) } {} ^ 0 }
    ^ + ( g ) ( g )
}

@ call ( @ i ) f → i { ^ ( f ) }

@ handed b c → i {
    : G a ( mk 6 )
    : ( @ i ) g \ → i { ? c { ^ ( call \ → i { ^ ( eat a ) } ) } {} ^ 0 }
    ^ ( g )
}

@ panics b c → i {
    : G a ( mk 7 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( eat a ) } ? c { ( nurl_panic `stop` ) } {} ^ ( h ) }
    ^ ( g )
}

@ main → i {
    : ~ i n + ( never T ) ( never F )
    = n + n + ( param ( mk 8 ) T ) ( param ( mk 8 ) F )
    = n + n + ( outer_never T ) ( outer_never F )
    = n + n + ( three T T ) + ( three T F ) ( three F F )
    = n + n + ( inner_arm T ) ( inner_arm F )
    = n + n + ( inner_reads T ) ( inner_reads F )
    = n + n + ( handed T ) ( handed F )
    = n + n ( panics F )
    ?? ( recover \ → v { : i _x ( panics T ) } ) { T u → { ( nurl_eprintln `probe check failed: the closure ran on past its panic` ) } F e → {} }
    ( nurl_print `\n` )
    ? != n 51 { ( nurl_eprintln `probe check failed: a closure read a wrong value` ) } {}
    ^ 0
}
