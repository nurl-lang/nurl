// cond_wait_ms.nu — a wait on a condition variable that ends by itself: on
// the main context, in a thread and in a fiber. One that is signalled in time
// says so, and one that gave up is no longer among the waiters.

$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

@ told s who b woken i took i least → v {
    ( nurl_print who )
    ( nurl_print ? woken ` woken` ` gave up` )
    ( nurl_println ? >= took least ` in time` ` too early` )
}

// Nobody signals.
@ alone s who → v {
    : Mutex m ( mutex_new )
    : Cond c ( cond_new )
    ( mutex_with m \ → v {
        : i began ( monotonic_ms )
        : b woken ( cond_wait_ms c m 30 )
        ( told who woken - ( monotonic_ms ) began 25 )
    } )
}

@ in_thread ( @ v ) body → v {
    ?? ( thread_spawn body ) { T t → { ( thread_join t ) } F _ → { ( nurl_println `no thread` ) } }
}

// Three wait, for 20 ms, for ever and for 20 s; the signal that comes after
// the first gave up goes to one of the others, and the next to the last.
@ together → v {
    : Mutex m ( mutex_new )
    : Cond c ( cond_new )
    : Atomic gave_up ( atomic_new 0 )
    : Atomic woken ( atomic_new 0 )
    : ( @ v i ) wait \ i ms → v {
        ( mutex_with m \ → v {
            : i _n ? ( cond_wait_ms c m ms ) ( atomic_add woken 1 ) ( atomic_add gave_up 1 )
        } )
    }
    : Fiber a ( spawn_joinable \ → v { ( wait 20 ) } )
    : Fiber b ( spawn_joinable \ → v { ( wait -1 ) } )
    : Fiber d ( spawn_joinable \ → v { ( wait 20000 ) } )
    ( fiber_join a )
    ( nurl_println ? && == ( atomic_load gave_up ) 1 == ( atomic_load woken ) 0 `one gave up` `not one` )
    // (A signal that finds nobody waiting is lost, so: until both have gone.)
    ~ < ( atomic_load woken ) 2 {
        ( mutex_with m \ → v { ( cond_signal c ) } )
        ( sleep_ms 1 )
    }
    ( fiber_join b )
    ( fiber_join d )
    ( nurl_println ? == ( atomic_load gave_up ) 1 `two were woken` `another` )
}

// Signals and deadlines that fall on each other, over and over.
@ contended → v {
    : Mutex m ( mutex_new )
    : Cond c ( cond_new )
    : Atomic over ( atomic_new 0 )
    : ( Vec Fiber ) all ( vec_new [Fiber] )
    : ~ i k 0
    ~ < k 8 {
        : i mine % k 3
        ( vec_push [Fiber] all ( spawn_joinable \ → v {
            : ~ i n 0
            ~ < n 200 {
                ( mutex_with m \ → v { : b _w ( cond_wait_ms c m mine ) } )
                = n + n 1
            }
            : i _o ( atomic_add over 1 )
        } ) )
        = k + k 1
    }
    ~ < ( atomic_load over ) 8 {
        ( mutex_with m \ → v { ( cond_signal c ) } )
        ( yield )
    }
    ~ > ( vec_len [Fiber] all ) 0 { ?? ( vec_pop [Fiber] all ) { T f → { ( fiber_join f ) } F → {} } }
    ( nurl_println `1600 waits are over` )
}

@ main → i {
    ( alone `main` )
    ( in_thread \ → v { ( alone `a thread` ) } )
    ( fiber_join ( spawn_joinable \ → v { ( alone `a fiber` ) } ) )
    ( together )
    ( contended )
    ^ 0
}
