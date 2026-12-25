// closure_sinks_a_bound_result_lent_out_of_its_capture: a value with no copy
// that a call lends out of a capture, bound and given to a `sink` in the
// closure's body: the environment still holds it. The callee stands below, so
// its summary is known only at the module's end. (A result the call makes is
// the body's to give away: fiber_joins_a_fiber_over_its_capture.nu.)
// map: §2.11 | A2 | rejected | - | AGORA-1542: in a closure, what a call lends out of a capture may not go to a `sink` under a name
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String a i n }

% Drop D { @ drop sink D x → v { ( nurl_print `d` ) } }

@ eat sink D x → v { ( nurl_print `e` ) }

@ main → i {
    : ( Vec D ) v ( vec_new [D] )
    ( vec_push [D] v @ D { ( string_from `a text of its own, long enough` ) 1 } )
    : ( @ v ) g \ → v { : D x ( head v 1 ) ( eat x ) }
    ( g )
    ( g )
    ^ 0
}

@ head ( Vec D ) v i n → D { ^ ( vec_at [D] v 0 ) }
