// A fiber belongs to the run of the runtime it was spawned in
// (AGORA-1515). runtime_shutdown abandons those that have not ended, and
// nothing brings one back: a value sent, a signal or a deadline that would
// have woken it goes to the next waiter, a join of it returns, and a runtime
// started later neither runs it nor counts it. (An abandoned receiver woken
// by a send ran in the next runtime, whose runtime_run then returned with
// fibers still running; one woken out of a timed wait was reached through
// freed memory; its join waited for good.)
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

// Says how a check went and counts the failures: the exit status, which a
// sanitized run is judged by.
@ check Atomic bad b ok s what → v {
    ? ok {} { ( atomic_add bad 1 ) }
    ( nurl_println ( nurl_str_cat what ? ok `: ok` `: FAILED` ) )
}

@ wait_for Atomic a i n → v { ~ < ( atomic_load a ) n { ( sleep_ms 1 ) } }

// Three rounds, each of which must see its own fiber end.
@ rounds_wait → b {
    : Atomic n ( atomic_new 0 )
    : ~ b ok T
    : ~ i k 0
    ~ < k 3 {
        ( spawn_owned \ → v { ( sleep_ms 20 ) ( atomic_add n 1 ) } )
        ( runtime_run )
        = k + k 1
        ? != ( atomic_load n ) k { = ok F } {}
    }
    ^ ok
}

@ receivers Atomic bad → v {
    : ( Channel i ) ch ( chan_new [i] )
    : Atomic up ( atomic_new 0 )
    : Atomic got ( atomic_new 0 )
    ( spawn_owned \ → v {
        ( atomic_add up 1 )
        ?? ( chan_recv [i] ch ) { T x → { ( atomic_add got 1000 ) } F → { ( atomic_add got 1000 ) } }
    } )
    ( wait_for up 1 )
    ( sleep_ms 10 )
    ( runtime_shutdown )
    // One that lives, behind the abandoned one in the channel's queue.
    ( spawn_owned \ → v {
        ( atomic_add up 1 )
        ?? ( chan_recv [i] ch ) { T x → { ( atomic_add got x ) } F → {} }
    } )
    ( wait_for up 2 )
    ( sleep_ms 10 )
    ( chan_send [i] ch 7 )
    ( runtime_run )
    ( check bad == ( atomic_load got ) 7 `a value goes to the receiver that lives` )
    ( chan_close [i] ch )
    ( check bad ( rounds_wait ) `runtime_run waits for its own fibers` )
    ( check bad == ( atomic_load got ) 7 `an abandoned fiber runs no more` )
}

@ timed_waits Atomic bad → v {
    : Mutex m ( mutex_new )
    : Cond c ( cond_new )
    : Atomic up ( atomic_new 0 )
    : Atomic woken ( atomic_new 0 )
    : ~ i k 0
    ~ < k 8 {
        ( spawn_owned \ → v {
            ( mutex_lock m )
            ( atomic_add up 1 )
            ( cond_wait_ms c m 60000 )
            ( mutex_unlock m )
            ( atomic_add woken 1000 )
        } )
        = k + k 1
    }
    ( wait_for up 8 )
    ( sleep_ms 10 )
    ( runtime_shutdown )
    ( spawn_owned \ → v {
        ( mutex_lock m )
        ( atomic_add up 1 )
        ? ( cond_wait_ms c m 60000 ) { ( atomic_add woken 1 ) } {}
        ( mutex_unlock m )
    } )
    ( wait_for up 9 )
    ( sleep_ms 10 )
    ( mutex_lock m )
    ( cond_signal c )
    ( mutex_unlock m )
    ( runtime_run )
    ( check bad == ( atomic_load woken ) 1 `a signal goes to the waiter that lives` )
}

@ parked ( Channel i ) ch Atomic up → Fiber {
    ^ ( spawn_joinable \ → v {
        ( atomic_add up 1 )
        ?? ( chan_recv [i] ch ) { T x → {} F → {} }
    } )
}

@ joins Atomic bad → v {
    : ( Channel i ) ch ( chan_new [i] )
    : Atomic up ( atomic_new 0 )
    : Atomic done ( atomic_new 0 )
    : Fiber late ( parked ch up )
    : Fiber early ( parked ch up )
    ( wait_for up 2 )
    ?? ( thread_spawn \ → v { ( atomic_add up 1 ) ( fiber_join early ) ( atomic_add done 1 ) } ) {
        T t → {
            ( wait_for up 3 )
            ( sleep_ms 10 )
            ( runtime_shutdown )
            ( thread_join t )
            ( check bad == ( atomic_load done ) 1 `a join ends with the stop` )
        }
        F e → { ( check bad F ( thread_err_name e ) ) }
    }
    ( fiber_join late )
    ( check bad T `a join after the stop returns` )

    // A stop a fiber asks for: the thread that joins finishes it.
    : Fiber last ( parked ch up )
    ( wait_for up 4 )
    ( spawn_owned \ → v { ( sleep_ms 10 ) ( runtime_shutdown ) } )
    ( fiber_join last )
    ( check bad T `a join ends with the stop a fiber asked for` )
    ( runtime_run )
}

// One worker, and a fiber on it that waits for two more.
@ fiber_joins_fiber Atomic bad → v {
    ( runtime_shutdown )
    ( runtime_init 1 )
    : Atomic n ( atomic_new 0 )
    ( spawn_owned \ → v {
        : Atomic na ( Atomic_share n )
        : Atomic nb ( Atomic_share n )
        : Fiber a ( spawn_joinable \ → v { ( sleep_ms 5 ) ( atomic_add na 1 ) } )
        : Fiber b ( spawn_joinable \ → v { ( atomic_add nb 1 ) } )
        ( fiber_join a )
        ( fiber_join b )
        ? == ( atomic_load n ) 2 { ( atomic_add n 10 ) } {}
    } )
    ( runtime_run )
    ( check bad == ( atomic_load n ) 12 `a fiber joins two on the one worker` )
    ( runtime_shutdown )
}

// A thread that waits in runtime_run is through when that runtime stops,
// whatever the next one runs by then.
@ run_across_restart Atomic bad → v {
    : ( Channel i ) ch ( chan_new [i] )
    : Atomic up ( atomic_new 0 )
    : Atomic back ( atomic_new 0 )
    : ~ i k 0
    ~ < k 20 {
        ( spawn_owned \ → v { ( atomic_add up 1 ) ?? ( chan_recv [i] ch ) { T x → {} F → {} } } )
        ?? ( thread_spawn \ → v { ( atomic_add up 1 ) ( runtime_run ) ( atomic_add back 1 ) } ) {
            T t → {
                ( wait_for up + * k 3 2 )
                ( sleep_ms 2 )
                ( runtime_shutdown )
                ( spawn_owned \ → v { ( atomic_add up 1 ) ?? ( chan_recv [i] ch ) { T x → {} F → {} } } )
                ( thread_join t )
                ( wait_for up * + k 1 3 )
            }
            F e → { ( check bad F ( thread_err_name e ) ) }
        }
        ( runtime_shutdown )
        = k + k 1
    }
    ( check bad == ( atomic_load back ) 20 `runtime_run ends with the runtime it waited for` )
}

@ main → i {
    : Atomic bad ( atomic_new 0 )
    ( receivers bad )
    ( timed_waits bad )
    ( joins bad )
    ( fiber_joins_fiber bad )
    ( run_across_restart bad )
    ( check bad ( rounds_wait ) `and the next runtime works` )
    ( runtime_shutdown )
    ^ ( atomic_load bad )
}
