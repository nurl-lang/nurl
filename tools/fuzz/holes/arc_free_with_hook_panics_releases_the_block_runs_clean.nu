// arc_free_with_hook_panics_releases_the_block_runs_clean: `arc_free_with` of the last handle of an `Arc` of a heap String (and of one with a Weak still out) whose `drop` hook panics, under `recover`; the value and the Arc's block are both released, each once.
// Guard for AGORA-1087: the last release handed the value to the hook and released the block after it returned, so a hook that panicked leaked the block. Releasing it first exposed the cause underneath: `__arc_weak_release s ctl` frees `ctl` on one path only, yet its raw parameter was registered with the panic journal at entry (taken over on SOME path), and the registration outlived the call — the next panic's drain freed the block the Weak still held. A raw string parameter is now registered at entry only when the function takes it over on EVERY path (__am_note_site); the block is released before the hook.
// main 8d3baa3: accepted, LeakSanitizer reports the Arc's block (with the early release alone: heap-use-after-free at the Weak's drop).
// map: §7.2 | B | runs-clean | - | AGORA-1087 guard: an arc_free_with hook that panics; the value and the Arc's block are released once each, also with a Weak still out
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

@ release ( Arc String ) a → v {
    ( arc_free_with [String] a \ String s → v { ( panic `hook panics` ) } )
}

@ main → i {
    : ( Arc String ) a ( arc_new [String] ( string_from `a value long enough for the heap` ) )
    : !v PanicInfo r ( recover \ → v { ( release a ) } )
    : ( Arc String ) b ( arc_new [String] ( string_from `another value long enough for the heap` ) )
    : ( ArcWeak String ) w ( arc_downgrade [String] b )
    : !v PanicInfo r2 ( recover \ → v { ( release b ) } )
    ( nurl_println `done` )
    ^ 0
}
