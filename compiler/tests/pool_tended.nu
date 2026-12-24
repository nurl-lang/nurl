// pool_tended.nu — std/pool.nu looks after what lies in it: a resource that
// was idle for long is probed before it is lent, one too old is dropped, and
// pool_drain waits for the lent ones. A resource carries its number; `log`
// says in order what was made, probed and dropped.
// requires: live fibers

$ `stdlib/core/cell.nu`
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/pool.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

: ~ i g_made 0
: ~ i g_dead 0  // those of a lower number fail the probe
: ~ i g_panic 0
: ~ i g_failed 0  // checks run one after another, whichever thread is at it

: Res { i id Atomic drops }

% Drop Res {
    @ drop Res r → v { : i _d ( atomic_add . r drops 1 ) }
}

@ say s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
    ? ok {} { = g_failed + g_failed 1 }
}

@ tended Atomic made Atomic drops Atomic probes PoolCfg cfg PoolCare care → ( Pool Res PoolErr ) {
    ^ ( pool_new_tended [Res PoolErr]
    \ → !Res PoolErr { ^ @ !Res PoolErr { T @ Res { + ( atomic_add made 1 ) 1 drops } } }
    \ Res r → b { ^ T }
    \ Res r → b {
        : i _p ( atomic_add probes 1 )
        ? != g_panic 0 { ( panic `the probe` ) } {}
        ^ > . r id g_dead
    }
    cfg
    care
    # PoolErr PoolTimeout
    # PoolErr PoolClosed )
}

@ take ( Pool Res PoolErr ) p → i {
    ^ ?? ( pool_get [Res PoolErr] p ) { T g → . ( pooled_get [Res PoolErr] g ) id F _ → -1 }
}

@ two ( Pool Res PoolErr ) p → v {
    : !( Pooled Res PoolErr ) PoolErr a ( pool_get [Res PoolErr] p )
    : !( Pooled Res PoolErr ) PoolErr b2 ( pool_get [Res PoolErr] p )
}

// (A check that something has not happened yet runs on a limit of a day, one
// that it has on a limit slept past: however slow the machine, both hold.)
@ young → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 2 4 0 0 } @ PoolCare { 86400000 86400000 } )
    ( say `filled` ?? ( pool_fill [Res PoolErr] p ) { T _ → == ( pool_idle [Res PoolErr] p ) 2 F _ → F } )
    : i first ( take p )
    ( say `young: lent` & > first 0 < first 3 )
    : i again ( take p )
    ( say `used a moment ago: not probed` & & > again 0 < again 3 == ( atomic_load probes ) 0 )
    ( say `…and none dropped` == ( atomic_load drops ) 0 )
}

@ probing → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 0 2 0 0 } @ PoolCare { 20 0 } )
    ( two p )
    ( sleep_ms 40 )
    ( say `idle for long: probed, and lent` & > ( take p ) 0 == ( atomic_load probes ) 1 )
    ( sleep_ms 40 )
    = g_dead 2
    ( say `both dead: dropped, and a new one made` & & == ( take p ) 3 == ( atomic_load drops ) 2 == ( pool_live [Res PoolErr] p ) 1 )
    ( sleep_ms 40 )
    = g_panic 1
    : b through ?? ( recover \ → v { : i _r ( take p ) } ) { T _ → T F _ → F }
    = g_panic 0
    ( say `a probe that panics` ! through )
    ( say `…and the resource is dropped, not lent again` & == ( pool_live [Res PoolErr] p ) 0 == ( atomic_load drops ) 3 )
    ( two p )
    ( say `…keeps no place` & == ( pool_live [Res PoolErr] p ) 2 == ( pool_idle [Res PoolErr] p ) 2 )
    = g_dead 0
}

@ ageing → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 2 4 0 0 } @ PoolCare { -1 80 } )
    : b full ?? ( pool_fill [Res PoolErr] p ) { T _ → T F _ → F }
    ( sleep_ms 100 )
    ( say `too old in the pool: a new one` & & full == ( take p ) 3 >= ( atomic_load drops ) 2 )
    : ~ i before 0
    {
        : !( Pooled Res PoolErr ) PoolErr g ( pool_get [Res PoolErr] p )
        = before ( atomic_load drops )
        ( sleep_ms 100 )
        ( say `lent for longer than its age` == ( atomic_load drops ) before )
    }
    ( say `…and dropped as it comes back` & == ( atomic_load drops ) + before 1 == ( pool_live [Res PoolErr] p ) 0 )
    ( two p )
    ( sleep_ms 100 )
    : i _e ( pool_evict_idle [Res PoolErr] p )
    ( say `evicted for their age, below min` & == ( atomic_load drops ) + before 3 == ( pool_live [Res PoolErr] p ) 0 )
}

@ draining b fiber → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : Atomic out ( atomic_new 0 )
    : Atomic gate ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 0 4 0 0 } @ PoolCare { -1 0 } )
    ( two p )
    : ~ i k 0
    ~ < k 3 {
        ( spawn_or_thread fiber \ → v {
            ?? ( pool_get [Res PoolErr] p ) { T g → { : i _o ( atomic_add out 1 ) ~ == ( atomic_load gate ) 0 { ( sleep_ms 1 ) } } F _ → {} }
        } )
        = k + k 1
    }
    : ~ i waited 0
    ~ & < ( atomic_load out ) 3 < waited 10000 { ( sleep_ms 1 ) = waited + waited 1 }
    ( say `three are out: not in time` & == ( atomic_load out ) 3 ! ( pool_drain [Res PoolErr] p 5 ) )
    ( atomic_store gate 1 )
    ( say `closed meanwhile` == ( take p ) -1 )
    ( say `…and with time, all are back` ( pool_drain [Res PoolErr] p 5000 ) )
    ( say `every one dropped` == ( atomic_load drops ) ( atomic_load made ) )
    ( say `drained again` ( pool_drain [Res PoolErr] p 0 ) )
}

@ spawn_or_thread b fiber ( @ v ) f → v {
    ? fiber { ( spawn f ) } { ?? ( thread_spawn f ) { T t → ( thread_detach t ) F _ → {} } }
}

// Slow to make and slow to drop: what the pool answers for in the meantime.
: Slow { Atomic drops }

% Drop Slow {
    @ drop Slow r → v { ( sleep_ms 60 ) : i _d ( atomic_add . r drops 1 ) }
}

// Wait, ten seconds or so at most, until `a` is set.
@ until Atomic a → b {
    : ~ i waited 0
    ~ & == ( atomic_load a ) 0 < waited 10000 { ( sleep_ms 1 ) = waited + waited 1 }
    ^ < waited 10000
}

// A resource whose drop waits for a gate; only one that saw it open counts.
: Held { Atomic entered Atomic gate Atomic drops }

% Drop Held {
    @ drop Held r → v { : i _e ( atomic_add . r entered 1 ) ? ( until . r gate ) { : i _d ( atomic_add . r drops 1 ) } {} }
}

// A second eviction while the first is at its drops: `min` stay all the same.
@ evicting → v {
    : Atomic drops ( atomic_new 0 )
    : Atomic entered ( atomic_new 0 )
    : Atomic gate ( atomic_new 0 )
    : ( Pool Held PoolErr ) p ( pool_new [Held PoolErr]
    \ → !Held PoolErr { ^ @ !Held PoolErr { T @ Held { entered gate drops } } }
    \ Held r → b { ^ T }
    @ PoolCfg { 2 4 0 40 }
    # PoolErr PoolTimeout
    # PoolErr PoolClosed )
    {
        : ( Vec ( Pooled Held PoolErr ) ) out ( vec_new [( Pooled Held PoolErr )] )
        : ~ i n 0
        ~ < n 4 {
            ?? ( pool_get [Held PoolErr] p ) { T g → { ( vec_push [( Pooled Held PoolErr )] out g ) } F _ → {} }
            = n + n 1
        }
    }
    ( sleep_ms 80 )
    : Atomic first ( atomic_new 0 )
    : Thread th ?? ( thread_spawn \ → v { ( atomic_store first ( pool_evict_idle [Held PoolErr] p ) ) } ) { T x → x F _ → { ( say `a thread` F ) ^ } }
    : b seen ( until entered )
    ( say `one eviction at its drops` & & seen == ( atomic_load entered ) 1 == ( atomic_load drops ) 0 )
    : i second ( pool_evict_idle [Held PoolErr] p )
    ( say `…a second finds none to drop` & == second 0 == ( atomic_load drops ) 0 )
    ( atomic_store gate 1 )
    ( thread_join th )
    ( say `…two went in all` == + ( atomic_load first ) second 2 )
    ( say `…and min stay` & == ( atomic_load drops ) 2 == ( pool_live [Held PoolErr] p ) 2 )
}

@ slowly → v {
    : Atomic drops ( atomic_new 0 )
    : Atomic making ( atomic_new 0 )
    : Atomic late ( atomic_new 0 )
    : Atomic gate ( atomic_new 0 )
    : ( Pool Slow PoolErr ) p ( pool_new [Slow PoolErr]
    \ → !Slow PoolErr { : i _m ( atomic_add making 1 ) ? ( until gate ) {} { ( atomic_store late 1 ) } ^ @ !Slow PoolErr { T @ Slow { drops } } }
    \ Slow r → b { ^ T }
    @ PoolCfg { 1 2 0 0 }
    # PoolErr PoolTimeout
    # PoolErr PoolClosed )
    // Closed while pool_fill makes one.
    : Thread th ?? ( thread_spawn \ → v { ?? ( pool_fill [Slow PoolErr] p ) { T _ → {} F _ → {} } } ) { T x → x F _ → { ( say `a thread` F ) ^ } }
    : ~ i waited 0
    ~ & == ( atomic_load making ) 0 < waited 10000 { ( sleep_ms 1 ) = waited + waited 1 }
    ( pool_close [Slow PoolErr] p )
    ( atomic_store gate 1 )
    ( say `closed while one is made: drained` ( pool_drain [Slow PoolErr] p 10000 ) )
    ( say `…and it is dropped by then` == ( atomic_load drops ) 1 )
    ( thread_join th )
    ( say `…while it was being made` == ( atomic_load late ) 0 )
}

// The pool is closed while one is lent; as that one comes back, its drop takes
// its time, and until it is over the pool is not drained.
@ returning → v {
    : Atomic drops ( atomic_new 0 )
    : Atomic entered ( atomic_new 0 )
    : Atomic gate ( atomic_new 0 )
    : Atomic out ( atomic_new 0 )
    : Atomic back ( atomic_new 0 )
    : ( Pool Held PoolErr ) p ( pool_new [Held PoolErr]
    \ → !Held PoolErr { ^ @ !Held PoolErr { T @ Held { entered gate drops } } }
    \ Held r → b { ^ T }
    @ PoolCfg { 0 1 0 0 }
    # PoolErr PoolTimeout
    # PoolErr PoolClosed )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( pool_get [Held PoolErr] p ) { T g → { ( atomic_store out 1 ) : b _b ( until back ) } F _ → {} }
    } ) { T x → x F _ → { ( say `a thread` F ) ^ } }
    : b lent ( until out )
    ( pool_close [Held PoolErr] p )
    ( say `closed with one lent` & lent == ( atomic_load entered ) 0 )
    ( atomic_store back 1 )
    : b dropping ( until entered )
    ( say `it comes back, and is being dropped` & dropping == ( atomic_load drops ) 0 )
    ( say `…so the pool is not drained` & == ( pool_live [Held PoolErr] p ) 1 ! ( pool_drain [Held PoolErr] p 0 ) )
    ( atomic_store gate 1 )
    ( say `…and is when that is over` & ( pool_drain [Held PoolErr] p 10000 ) == ( atomic_load drops ) 1 )
    ( thread_join th )
}

// A check that panics as the resource comes back: its place does too.
@ check_panics → v {
    : ( Pool i PoolErr ) p ( pool_new [i PoolErr]
    \ → !i PoolErr { ^ @ !i PoolErr { T 1 } }
    \ i r → b { ( panic `no check` ) ^ T }
    @ PoolCfg { 0 1 0 0 }
    # PoolErr PoolTimeout
    # PoolErr PoolClosed )
    ( say `a check that panics` ?? ( recover \ → v { ?? ( pool_get [i PoolErr] p ) { T g → {} F _ → {} } } ) { T _ → F F _ → T } )
    ( say `…keeps no place` & == ( pool_live [i PoolErr] p ) 0 ( pool_drain [i PoolErr] p 0 ) )
}

// A resource that cannot go to the pool, as its borrower keeps a copy of a
// cell in it: the panic takes the resource, and its place is free.
: Shelf { Cell c }

@ kept_copy → v {
    : ( Pool Shelf PoolErr ) p ( pool_new [Shelf PoolErr]
    \ → !Shelf PoolErr { ^ @ !Shelf PoolErr { T @ Shelf { ( cell_zero 8 ) } } }
    \ Shelf r → b { ^ T }
    @ PoolCfg { 0 1 0 0 }
    # PoolErr PoolTimeout
    # PoolErr PoolClosed )
    : ( Vec Cell ) mine ( vec_new [Cell] )
    ( say `a resource that a copy was kept of` ?? ( recover \ → v {
        ?? ( pool_get [Shelf PoolErr] p ) {
            T g → { : Shelf r ( pooled_get [Shelf PoolErr] g ) ( vec_push [Cell] mine ( Cell_share . r c ) ) }
            F _ → {}
        }
    } ) { T _ → F F _ → T } )
    ( say `…keeps no place` & == ( pool_live [Shelf PoolErr] p ) 0 ( pool_drain [Shelf PoolErr] p 0 ) )
}

@ main → i {
    ( young )
    ( probing )
    ( ageing )
    ( draining F )
    ( slowly )
    ( returning )
    ( evicting )
    ( check_panics )
    ( kept_copy )
    ( runtime_init 2 )
    ( spawn \ → v { ( draining T ) } )
    ( runtime_run )
    ( runtime_shutdown )
    ^ ? > g_failed 0 1 0
}
