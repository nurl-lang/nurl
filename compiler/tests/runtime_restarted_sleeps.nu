// runtime_shutdown and what comes after it (AGORA-1515): a fiber of the
// runtime started again sleeps as one of the first did (its poller had been
// opened once per process, and every wait after a restart returned at once);
// a fiber may ask for the stop, which runtime_run then finishes; and
// runtime_run inside a fiber, which would wait for its own caller, is an
// error and no hang.
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/time.nu`

@ slept Atomic n → b {
    : i t0 ( monotonic_ms )
    ( spawn_owned \ → v { ( sleep_ms 40 ) ( atomic_add n 1 ) } )
    ( runtime_run )
    ^ >= - ( monotonic_ms ) t0 40
}

@ main → i {
    : Atomic n ( atomic_new 0 )
    : ~ i r 0
    ~ < r 3 {
        = r + r 1
        ( nurl_println ? ( slept n ) `slept` `did not sleep` )
        ( runtime_shutdown )
    }
    // Stopped from inside.
    ( spawn_owned \ → v { ( runtime_shutdown ) ( atomic_add n 10 ) } )
    ( runtime_run )
    ( nurl_println ? ( slept n ) `slept after a fiber's stop` `did not sleep` )
    ( spawn_owned \ → v {
        ?? ( recover \ → v { ( runtime_run ) } ) {
            T u → { ( nurl_println `runtime_run returned` ) }
            F e → { ( nurl_println ( string_data . e msg ) ) }
        }
        ( atomic_add n 100 )
    } )
    ( runtime_run )
    ( nurl_println_int ( atomic_load n ) )
    // Asked for before anybody waits: runtime_run finishes that stop and
    // starts nothing in its place. The next spawn does. (No workers are left
    // then; a runtime of one thread, where "threads" take turns, always
    // counts one.)
    ( spawn_owned \ → v { ( runtime_shutdown ) ( atomic_add n 1000 ) } )
    ~ < ( atomic_load n ) 1000 { ( sleep_ms 1 ) }
    ( runtime_run )
    ( nurl_println ? == ( runtime_worker_count ) ? != 0 ( nurl_runtime_is_cooperative ) 1 0 `stopped` `running again` )
    ( nurl_println ? ( slept n ) `slept` `did not sleep` )
    ^ 0
}
