// fiber_join_panics.nu — a fiber that runtime_shutdown stopped before it ran
// is released by its join, with the values it was to begin with. Where the
// destructor of one of those panics, the panic comes out of the join, and
// the handle is spent all the same.
//
// (Whether the fiber ran before the stop is the scheduler's business, so this
// says only what holds either way.)

$ `stdlib/core/mem.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/panic.nu`

: Loud { String name Atomic armed Atomic dropped }

@ Loud_clone Loud l → Loud { ^ @ Loud { ( string_clone . l name ) ( mem_dup . l armed ) ( mem_dup . l dropped ) } }

@ Loud_drop sink Loud l → v {
    : i _n ( atomic_add . l dropped 1 )
    ? == ( atomic_load . l armed ) 1 { ( panic `in a destructor` ) } {}
}

@ make_loud → ( FiberLocal Loud ) { ^ ( fiber_local_new [Loud] ) }

: ( FiberLocal Loud ) g_loud ( make_loud )

@ main → i {
    : Atomic armed ( atomic_new 0 )
    : Atomic dropped ( atomic_new 0 )
    : ~ i round 0
    ~ < round 50 {
        : ?Loud _was ( fiber_local_set [Loud] g_loud @ ?Loud { T @ Loud { ( string_from `a value with a name of its own` ) ( mem_dup armed ) ( mem_dup dropped ) } } )
        : ~ ? Fiber f @ ?Fiber { T ( spawn_joinable \ → v {} ) }
        ( runtime_shutdown )
        ( atomic_store armed 1 )
        : !v PanicInfo _r ( recover \ → v {
            ?? ( mem_replace [? Fiber] f @ ?Fiber { F } ) { T x → { ( fiber_join x ) } F → {} }
        } )
        ( atomic_store armed 0 )
        : ?Loud _ours ( fiber_local_set [Loud] g_loud @ ?Loud { F } )
        // (A fiber's memory given back twice would be that of both of these.)
        : Atomic ran ( atomic_new 0 )
        : Fiber one ( spawn_joinable \ → v { : i _a ( atomic_add ran 1 ) ( yield ) : i _b ( atomic_add ran 10 ) } )
        : Fiber two ( spawn_joinable \ → v { : i _a ( atomic_add ran 100 ) ( yield ) : i _b ( atomic_add ran 1000 ) } )
        ( fiber_join one )
        ( fiber_join two )
        ? != 1111 ( atomic_load ran ) { ( nurl_println `one fiber stood for two` ) } {}
        = round + round 1
    }
    ( nurl_println ? >= ( atomic_load dropped ) 50 `still here` `nothing was dropped` )
    ^ 0
}
