// pool_tended.nu — std/pool.nu looks after what lies in it: a resource that
// was idle for long is probed before it is lent, one too old is dropped, and
// pool_drain waits for the lent ones. A resource carries its number; `log`
// says in order what was made, probed and dropped.
// requires: live fibers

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

: Res { i id Atomic drops }

% Drop Res {
    @ drop Res r → v { : i _d ( atomic_add . r drops 1 ) }
}

@ say s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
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

@ probing → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 0 2 0 0 } @ PoolCare { 20 0 } )
    ( two p )
    ( say `used a moment ago: not probed` & == ( take p ) 1 == ( atomic_load probes ) 0 )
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
    ( two p )
    ( say `…keeps no place` & == ( pool_live [Res PoolErr] p ) 2 == ( pool_idle [Res PoolErr] p ) 2 )
    = g_dead 0
}

@ ageing → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 2 4 0 0 } @ PoolCare { -1 80 } )
    ( say `filled` ?? ( pool_fill [Res PoolErr] p ) { T _ → == ( pool_idle [Res PoolErr] p ) 2 F _ → F } )
    ( say `young: lent` > 3 ( take p ) )
    ( sleep_ms 100 )
    ( say `too old in the pool: a new one` & == ( take p ) 3 == ( atomic_load drops ) 2 )
    {
        : !( Pooled Res PoolErr ) PoolErr g ( pool_get [Res PoolErr] p )
        ( sleep_ms 100 )
        ( say `lent for longer than its age` == ( atomic_load drops ) 2 )
    }
    ( say `…and dropped as it comes back` & == ( atomic_load drops ) 3 == ( pool_live [Res PoolErr] p ) 0 )
    ( two p )
    ( sleep_ms 100 )
    ( say `evicted for their age, below min` & == ( pool_evict_idle [Res PoolErr] p ) 2 == ( pool_live [Res PoolErr] p ) 0 )
}

@ draining b fiber → v {
    : Atomic made ( atomic_new 0 )
    : Atomic drops ( atomic_new 0 )
    : Atomic probes ( atomic_new 0 )
    : Atomic out ( atomic_new 0 )
    : ( Pool Res PoolErr ) p ( tended made drops probes @ PoolCfg { 0 4 0 0 } @ PoolCare { -1 0 } )
    ( two p )
    : ~ i k 0
    ~ < k 3 {
        ( spawn_or_thread fiber \ → v {
            ?? ( pool_get [Res PoolErr] p ) { T g → { : i _o ( atomic_add out 1 ) ( sleep_ms 60 ) } F _ → {} }
        } )
        = k + k 1
    }
    ~ < ( atomic_load out ) 3 { ( sleep_ms 1 ) }
    ( say `three are out: not in time` ! ( pool_drain [Res PoolErr] p 5 ) )
    ( say `closed meanwhile` == ( take p ) -1 )
    ( say `…and with time, all are back` ( pool_drain [Res PoolErr] p 5000 ) )
    ( say `every one dropped` == ( atomic_load drops ) ( atomic_load made ) )
    ( say `drained again` ( pool_drain [Res PoolErr] p 0 ) )
}

@ spawn_or_thread b fiber ( @ v ) f → v {
    ? fiber { ( spawn f ) } { ?? ( thread_spawn f ) { T t → ( thread_detach t ) F _ → {} } }
}

@ main → i {
    ( probing )
    ( ageing )
    ( draining F )
    ( runtime_init 2 )
    ( spawn \ → v { ( draining T ) } )
    ( runtime_run )
    ( runtime_shutdown )
    ^ 0
}
