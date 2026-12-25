// diag_closure_run_again.nu — a closure that gives away a value it took over
// where it was made has it once. A second run that the function shows is an
// error that names the first (AGORA-1650); it stopped the program.
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_int n ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ run ( @ i ) f → i { ^ ( f ) }

@ twice → i {
    : String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i n ( g )
    ^ + n ( g )
}

@ in_a_loop i n → i {
    : String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : ~ i t 0
    ~ < t n {
        = t + t ( g )
    }
    ^ t
}

@ by_a_callee → i {
    : String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i n ( run g )
    ^ + n ( run g )
}

// Once on each path; a copy given away; a new value given.
@ allowed b c → i {
    : String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i n ? c ( g ) ( run g )
    : String y ( mk 22 )
    : ( @ i ) h \ → i { ^ ( eat ( mem_dup y ) ) }
    : ~ String x ( mk 333 )
    : ( @ i ) k \ → i {
        : i l ( eat x )
        = x ( mk 4444 )
        ^ l
    }
    ^ + + + + n ( h ) ( h ) ( k ) ( k )
}

@ main → i { ^ ( allowed T ) }
