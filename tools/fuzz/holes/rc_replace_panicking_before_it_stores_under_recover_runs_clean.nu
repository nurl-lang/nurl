// rc_replace_panicking_before_it_stores_under_recover_runs_clean: `rc_replace` on an Rc whose value is checked out panics before it stores its argument; under `recover`.
// Guard for AGORA-1094, as for `rc_set`.
// main 6694baf: accepted, LeakSanitizer: the new value's String.
// map: §7.2 | A2 | runs-clean | - | AGORA-1094 guard: rc_replace's argument is dropped by a panic before the store
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: M { String name }

@ main → i {
    : ( Rc M ) r ( rc_new [M] @ M { ( string_from `the old value, a name long enough for the heap` ) } )
    : M t ( rc_take [M] r )
    : !v PanicInfo p ( recover \ → v {
        : M old ( rc_replace [M] r @ M { ( string_from `the new value, a name long enough for the heap` ) } )
    } )
    ( rc_restore [M] r t )
    ?? p { T _ → { ^ 1 } F _ → {} }
    ^ 0
}
