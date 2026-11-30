// arc_free_with_hook_panics_under_recover_runs_clean: `arc_free_with` of the last handle, the hook panicking under `recover`; and `rc_free_with` the same.
// Guard for AGORA-1063 (the audit of every stdlib routine that calls a caller's closure over raw storage): the value is taken out and the Arc's storage released before the hook runs, so a panic in it leaves the value to the unwind and nothing behind. Before, the storage was released after the hook, and a panic leaked it.
// main 8d3baa3: accepted; LeakSanitizer: the Arc's 24-byte block.
// map: §6.4 | B | runs-clean | - | AGORA-1063 guard: an arc_free_with hook that panics leaks nothing
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/rc.nu`

@ body → v {
    : ( Arc String ) a ( arc_new [String] ( string_from `a payload long enough for the heap` ) )
    ( arc_free_with [String] a \ String s → v { ( panic `hook panics` ) } )
}

@ body2 → v {
    : ( Rc String ) a ( rc_new [String] ( string_from `a payload long enough for the heap` ) )
    ( rc_free_with [String] a \ String s → v { ( panic `hook panics` ) } )
}

@ main → i {
    : !v PanicInfo r ( recover \ → v { ( body ) } )
    : !v PanicInfo r2 ( recover \ → v { ( body2 ) } )
    ( nurl_println `done` )
    ^ 0
}
