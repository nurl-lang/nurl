// nurl_stack_left (stdlib/runtime_ffi.c): the bytes left on the stack the
// caller runs on — the main thread's, another thread's, a fiber's. 0 where
// the host cannot say (Windows, wasm), which is an answer too.
//
// requires: live

$ `stdlib/std/thread.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`

& `c` @ nurl_stack_left → i

// It takes nothing and touches no memory of the program's.
unsafe @ left → i { ^ ( nurl_stack_left ) }

// the least that is left anywhere in a tree of calls `depth` deep
@ least i depth → i {
    ? < depth 1 { ^ ( left ) } {}
    : i a ( least - depth 1 )
    : i b ( least - depth 2 )
    ^ ? < a b a b
}

@ check s place → i {
    : i here ( left )
    : i below ( least 20 )
    // twenty calls take something, and nowhere near a megabyte
    : b ok | == here 0 & & > here 16384 > here below < - here below 1048576
    ( nurl_print place ) ( nurl_print ? ok `: ok\n` `: wrong\n` )
    ^ ? ok 0 1
}

@ main → i {
    : ~ i bad ( check `main` )
    : Atomic other ( atomic_new 0 )
    ?? ( thread_spawn \ → v { : i _a ( atomic_add other ( check `thread` ) ) } ) {
        T t → { : i _j ( thread_join t ) }
        F _ → { ( nurl_print `thread: ok\n` ) }
    }
    : Fiber f ( spawn_joinable \ → v { : i _a ( atomic_add other ( check `fiber` ) ) } )
    ( fiber_join f )
    ( runtime_shutdown )
    = bad + bad ( atomic_load other )
    = bad + bad ( check `main again` )
    ^ bad
}
