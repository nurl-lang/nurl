// closures_that_hand_over_an_inout_parameter_get_a_copy_runs_clean: closures that hand an `inout` String, Vec, option, result, enum or struct of the function that made them to a `sink`, a callee that takes it on, a Vec, a literal and a second closure: run twice, on one path only, and the parameter used and replaced afterwards
// Closed (AGORA-1526): the value is the caller's, so what a closure hands on of it is a copy (capture flag 32768).
// main 949df9abd refused this program for its later reads of the parameter; without them the closure emptied its own copy of the handle and the store that followed released the caller's value again; a struct's value was released by nobody where the closure did not take it.
// map: §7.5 | A1 | runs-clean | - | AGORA-1526: a closure hands over an `inout` parameter of the function that made it
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String s i n }
: | E { One String Two }
: W { String f i n }

@ st i n → String { ^ ( string_from ( nurl_str_cat `a string of its own, number ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ via String a → i { ^ ( eat a ) }

@ eatp sink P a → i { ^ + ( string_len . a s ) . a n }

@ eato sink ? String a → i { ^ ?? a { T s → ( string_len s ) F → 0 } }

@ eatr sink ! i String a → i { ^ ?? a { T n → n F e → ( string_len e ) } }

@ eate sink E a → i { ^ ?? a { One s → ( string_len s ) Two → 0 } }

@ eatv sink ( Vec String ) a → i { ^ ( vec_len [String] a ) }

@ twice ( @ i ) f → i { ^ + ( f ) ( f ) }

@ string inout String z b c → i {
    : ( @ i ) g \ → i { : ~ i r 0 ? c { = r + ( eat z ) ( via z ) } {} ^ r }
    : i n + ( twice g ) ( string_len z )
    = z ( st 2 )
    ^ n
}

@ kept inout String z → i {
    : ( @ i ) push \ → i { : ( Vec String ) w ( vec_new [String] ) ( vec_push [String] w z ) ^ ( vec_len [String] w ) }
    : ( @ i ) lit \ → i { : W w @ W { z 1 } ^ ( string_len . w f ) }
    : ( @ i ) nest \ → i { : ( @ i ) h \ → i { ^ ( eat z ) } ^ ( h ) }
    ^ + ( twice push ) + ( twice lit ) ( twice nest )
}

@ struct inout P z → i {
    : ( @ i ) g \ → i { ^ ( eatp z ) }
    : i n ( twice g )
    = z @ P { ( st 3 ) 3 }
    ^ + n . z n
}

@ wraps inout ? String o inout ! i String r inout E e inout ( Vec String ) v → i {
    : ( @ i ) g \ → i { ^ + ( eato o ) + ( eatr r ) + ( eate e ) ( eatv v ) }
    : i n ( twice g )
    = o @ ?String { F }
    = r @ !i String { T 1 }
    = e @ E { Two }
    ( vec_push [String] v ( st 4 ) )
    ^ n
}

@ main → i {
    : ~ String a ( st 1 )
    ( nurl_println_int + ( string a T ) ( string a F ) )
    ( nurl_println_int ( kept a ) )
    : ~ P p @ P { ( st 5 ) 5 }
    ( nurl_println_int + ( struct p ) ( eatp p ) )
    : ~ ? String o @ ?String { T ( st 6 ) }
    : ~ ! i String r @ !i String { F ( st 7 ) }
    : ~ E e @ E { One ( st 8 ) }
    : ~ ( Vec String ) v ( vec_new [String] )
    ( nurl_println_int + ( wraps o r e v ) ( vec_len [String] v ) )
    ^ 0
}
