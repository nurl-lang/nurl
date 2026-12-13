// closure_capturing_by_reference_handed_to_a_parameter_a_fiber_runs: agora #1220 — a closure that assigns a binding of its maker (a capture by reference) handed to a function that spawns it under another name.
// Closed: a capture by reference is not Send (`!name@line@name byref`, __clo_cs_caps), decided where the closure crosses — through the parameter, its copy `h` and the spawned closure that captured it (resolve_send_checks).
// main e033f4df9: accepted; the fiber wrote into go's ended frame (ASan stack-use-after-return).
// map: §6.5 | A3 | rejected | - | agora #1220: a by-reference capture handed to a parameter a fiber runs
$ `stdlib/std/async.nu`
$ `stdlib/std/time.nu`

@ run ( @ v i ) cb → v {
    : ( @ v i ) h cb
    ( spawn \ → v {
        ( sleep_ms 50 )
        ( h 1 )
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
