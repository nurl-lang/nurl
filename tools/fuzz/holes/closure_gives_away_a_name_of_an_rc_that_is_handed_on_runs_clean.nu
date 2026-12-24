// closure_gives_away_a_name_of_an_rc_that_is_handed_on_runs_clean: `: ~ ( Rc i ) z o  : g \ → i { … ( eat z ) … }`, then `z` is handed on
// `z` takes a share of its own where `g` is made, and a share has the identity of what it was taken from: told by that alone, `o` gave its value up as well and nobody released it.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: the flag of a binding that a closure gives away says whose its value is
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/std/rc.nu`

: B { ( Rc i ) t i n }

@ eat sink ( Rc i ) a → i { ^ ( rc_get [i] a ) }

@ to_a_sink b c → i {
    : ( Rc i ) o ( rc_new [i] 1 )
    : ~ ( Rc i ) z o
    : ( @ i ) g \ → i { : i n ( eat z ) = z ( rc_new [i] 3 ) ^ n }
    : ~ i r 0
    ? c { = r ( g ) } {}
    ^ + r ( eat z )
}

@ into_a_literal b c → i {
    : ( Rc i ) o ( rc_new [i] 1 )
    : ~ ( Rc i ) z o
    ? c {
        : ( @ i ) g \ → i { : i n ( eat z ) = z ( rc_new [i] 3 ) ^ n }
        ( nurl_println_int ( g ) )
    } {}
    : B b @ B { z 1 }
    ^ ( rc_get [i] . b t )
}

@ handed_back b c → ( Rc i ) {
    : ( Rc i ) o ( rc_new [i] 1 )
    : ~ ( Rc i ) z o
    ? c {
        : ( @ i ) g \ → i { : i n ( eat z ) = z ( rc_new [i] 3 ) ^ n }
        ( nurl_println `made` )
    } {}
    ^ z
}

@ main → i {
    ( nurl_println_int ( to_a_sink T ) )
    ( nurl_println_int ( to_a_sink F ) )
    ( nurl_println_int ( into_a_literal T ) )
    ( nurl_println_int ( into_a_literal F ) )
    ( nurl_println_int ( rc_get [i] ( handed_back T ) ) )
    ( nurl_println_int ( rc_get [i] ( handed_back F ) ) )
    ^ 0
}
