// closure_that_gives_away_a_captured_borrow_gets_a_copy_runs_clean: closures give away `: ~ P z` that only borrows its value - an element, a field, a parameter, a lend `=` gave it on one path, before or after the closure was made - and one that gives z a new value afterwards runs again
// Closed (AGORA-1507): where such a closure is made, and where `=` gives the binding another's value after that, the binding gets a copy.
// main 3986f4e: the closure handed on the value its owner still held, which was released twice.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: a closure that gives away a binding it holds by pointer which borrows its value
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String s i n }
: H { P d i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ element ( Vec P ) xs → i {
    : ~ P z ( vec_at [P] xs 0 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ field H h → i {
    : ~ P z . h d
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ parameter P b → i {
    : ~ P z b
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ + ( g ) . b n
}

@ sometimes b c H h → i {
    : ~ P z ( mk 1 )
    ? c { = z . h d } {}
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ later ( Vec P ) xs → i {
    : ~ P z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    = z ( vec_at [P] xs 0 )
    ^ ( g )
}

@ again → i {
    : ~ P z ( mk 1 )
    : ( @ i ) g \ → i { : i n ( eat z ) = z ( mk + n 1 ) ^ n }
    : i a ( g )
    ^ + + a ( g ) . z n
}

@ main → i {
    : ( Vec P ) xs ( vec_new [P] )
    ( vec_push [P] xs ( mk 4 ) )
    : H h @ H { ( mk 5 ) 6 }
    : P v ( mk 3 )
    ( nurl_println_int ( element xs ) )
    ( nurl_println_int ( field h ) )
    ( nurl_println_int ( parameter v ) )
    ( nurl_println_int + ( sometimes T h ) ( sometimes F h ) )
    ( nurl_println_int ( later xs ) )
    ( nurl_println_int ( again ) )
    ( nurl_println_int + ( string_len . . h d s ) + . v n ( vec_len [P] xs ) )
    ^ 0
}
