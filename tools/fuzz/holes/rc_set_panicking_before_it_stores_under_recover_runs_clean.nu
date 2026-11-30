// rc_set_panicking_before_it_stores_under_recover_runs_clean: `rc_set` on an Rc whose value is checked out (`rc_take`) panics before it stores its argument; under `recover`.
// Guard for AGORA-1094: the argument is the call's from entry (it takes it over), journaled with its drop flag, and the panic drops it. Before, neither the caller nor `rc_set` owned it on that path and it leaked.
// main 6694baf: accepted, LeakSanitizer: the new value's String.
// map: §7.2 | A2 | runs-clean | - | AGORA-1094 guard: rc_set's argument is dropped by a panic before the store
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: M { String name }

@ main → i {
    : ( Rc M ) r ( rc_new [M] @ M { ( string_from `the old value, a name long enough for the heap` ) } )
    : M t ( rc_take [M] r )
    : !v PanicInfo p ( recover \ → v {
        ( rc_set [M] r @ M { ( string_from `the new value, a name long enough for the heap` ) } )
    } )
    ( rc_restore [M] r t )
    ?? p { T _ → { ^ 1 } F _ → {} }
    ^ 0
}
