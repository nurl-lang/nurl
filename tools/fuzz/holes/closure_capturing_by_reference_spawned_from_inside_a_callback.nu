// closure_capturing_by_reference_spawned_from_inside_a_callback: agora #1220 — as closure_capturing_by_reference_handed_to_a_parameter_a_fiber_runs, the spawn inside a closure the function hands to another.
// Closed: the crossing is followed through the callback's capture of the parameter (resolve_send_checks), and a capture by reference is not Send.
// main e033f4df9: accepted; the fiber wrote into go's ended frame (ASan stack-use-after-return).
// map: §6.5 | A3 | rejected | - | agora #1220: a by-reference capture spawned from inside a callback
$ `stdlib/std/async.nu`
$ `stdlib/std/time.nu`

@ each ( @ v ) f → v { ( f ) }

@ run ( @ v i ) cb → v {
    ( each \ → v {
        ( spawn \ → v {
            ( sleep_ms 50 )
            ( cb 1 )
        } )
    } )
}

@ go → v {
    : ~ i cnt 0
    ( run \ i x → v { = cnt + cnt x } )
    ( nurl_println_int cnt )
}

@ main → i {
    ( runtime_init 1 )
    ( spawn \ → v { ( go ) } )
    ( runtime_run )
    ^ 0
}
