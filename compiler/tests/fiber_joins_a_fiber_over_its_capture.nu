// In a closure's body, what a call makes is the body's own, whatever the call
// was handed: a Fiber spawned over a capture is no part of that capture, and is
// joined there (AGORA-1542). What a call lends out of a capture is refused:
// tools/fuzz/holes/closure_sinks_a_bound_result_lent_out_of_its_capture.nu.
$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`

: Job { String name i id }

% Drop Job { @ drop sink Job j → v { ( nurl_print `-` ) ( nurl_println ( string_data . j name ) ) } }

@ add_on_a_fiber Atomic n → Fiber { ^ ( spawn_joinable \ → v { ( atomic_add n 10 ) } ) }

@ job_for Atomic n → Job { ^ @ Job { ( string_from ( nurl_str_int ( atomic_load n ) ) ) 1 } }

@ finish sink Job j → v { ( nurl_print `finish ` ) ( nurl_println ( string_data . j name ) ) }

@ main → i {
    : Atomic n ( atomic_new 0 )
    ( spawn \ → v {
        : Fiber a ( spawn_joinable \ → v { ( atomic_add n 1 ) } )
        ( fiber_join a )
        : Fiber b ( add_on_a_fiber n )
        ( fiber_join b )
        : Fiber c ? > ( atomic_load n ) 5 ( add_on_a_fiber n ) ( add_on_a_fiber n )
        ( fiber_join c )
        : Job j ( job_for n )
        ( finish j )
    } )
    ( runtime_run )
    : ( @ Job ) make \ → Job { : Job j ( job_for n ) ^ j }
    ( finish ( make ) )
    ( nurl_println_int ( atomic_load n ) )
    ^ 0
}
