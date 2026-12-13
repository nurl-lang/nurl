// borrowed_closure_parameter_copied_and_captured_by_a_spawned_closure_runs_clean: agora #1220 — a borrowed closure parameter, copied into a binding, captured by a spawn_owned closure that runs after the caller returned.
// Closed: an adopted environment adopts the closures it captured too (gen_env_vtable's adopt thunk calls nurl_closure_adopt on each), so the spawn's copy owns the String the caller's closure only viewed.
// main e033f4df9: accepted; the fiber read the caller's freed String (ASan heap-use-after-free).
// map: §7.5 | A3 | runs-clean | - | agora #1220: a borrowed closure parameter copied and captured by a spawned closure
$ `stdlib/std/async.nu`
$ `stdlib/std/time.nu`
$ `stdlib/core/string.nu`

@ run ( @ v i ) cb → v {
    : ( @ v i ) h cb
    ( spawn_owned \ → v {
        ( sleep_ms 50 )
        ( h 1 )
    } )
}

// …and a closure over a closure over it: the whole tree is adopted.
@ run_wrap ( @ v i ) cb → v {
    : ( @ v i ) w \ i x → v { ( cb + x 10 ) }
    ( run w )
}

@ go → v {
    : String s ( string_from `a string that lives on the heap` )
    ( run \ i x → v { ( nurl_println ( string_data s ) ) } )
    ( run_wrap \ i x → v { ( nurl_println ( string_data s ) ) } )
}

@ main → i {
    ( runtime_init 1 )
    ( spawn \ → v { ( go ) } )
    ( runtime_run )
    ^ 0
}
