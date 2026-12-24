// fiber_join_panics.nu — the join of a fiber that runtime_shutdown stopped
// before it ran, whose values have a destructor that panics. On the
// cooperative runtime (unikernel/runtime_bare.c) the join releases such a
// fiber, the panic comes out of the join each time, and the handle is spent
// all the same. On the hosted one the fiber may have run before the stop, and
// a join releases none that has not: there the handle is spent, no more.

$ `stdlib/core/mem.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/time.nu`

: Loud { String name Atomic armed }

@ Loud_clone Loud l → Loud { ^ @ Loud { ( string_clone . l name ) ( mem_dup . l armed ) } }

@ Loud_drop sink Loud l → v {
    ? == ( atomic_load . l armed ) 1 { ( panic `in a destructor` ) } {}
}

@ make_loud → ( FiberLocal Loud ) { ^ ( fiber_local_new [Loud] ) }

: ( FiberLocal Loud ) g_loud ( make_loud )

@ main → i {
    : Atomic armed ( atomic_new 0 )
    : ~ i panics 0
    : ~ i round 0
    ~ < round 50 {
        : ?Loud _was ( fiber_local_set [Loud] g_loud @ ?Loud { T @ Loud { ( string_from `a value with a name of its own` ) ( mem_dup armed ) } } )
        : ~ ? Fiber f @ ?Fiber { T ( spawn_joinable \ → v {} ) }
        ( runtime_shutdown )
        ( atomic_store armed 1 )
        : !v PanicInfo joined ( recover \ → v {
            ?? ( mem_replace [? Fiber] f @ ?Fiber { F } ) { T x → { ( fiber_join x ) } F → {} }
        } )
        ( atomic_store armed 0 )
        ?? joined { T _ → {} F e → { ? ( string_eq . e msg ( string_from `in a destructor` ) ) { = panics + panics 1 } {} } }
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
    ? && != 0 ( nurl_runtime_is_cooperative ) != panics 50 { ( nurl_println `a join released its fiber in silence` ) } {}
    ( nurl_println `still here` )
    ^ 0
}
