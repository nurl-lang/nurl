// rc_restore_panicking_before_it_stores_under_recover_runs_clean: `rc_restore` on an Rc whose value was not taken panics before it stores its argument; under `recover`.
// Guard for AGORA-1094: its `sink` argument is the call's from entry and the panic drops it.
// map: §7.2 | A2 | runs-clean | - | AGORA-1094 guard: rc_restore's argument is dropped by a panic before the store
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: M { String name }

@ main → i {
    : ( Rc M ) r ( rc_new [M] @ M { ( string_from `the old value, a name long enough for the heap` ) } )
    : !v PanicInfo p ( recover \ → v {
        ( rc_restore [M] r @ M { ( string_from `the new value, a name long enough for the heap` ) } )
    } )
    ?? p { T _ → { ^ 1 } F _ → {} }
    ^ 0
}
