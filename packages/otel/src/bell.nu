// otel/bell.nu — wakes a thread that waits for something to change.
//
// Whoever waits reads `otel_bell_rings` first, then looks at what it waits
// for, then waits for a ring after those: one that comes in between is not
// missed.

$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`

: OtelBell { Mutex m Cond c Atomic rings }

@ otel_bell_new → OtelBell { ^ @ OtelBell { ( mutex_new ) ( cond_new ) ( atomic_new 0 ) } }

@ otel_bell_rings OtelBell b → i { ^ ( atomic_load . b rings ) }

@ otel_bell_ring OtelBell b → v {
    ( mutex_with . b m \ → v {
        : i _n ( atomic_add . b rings 1 )
        ( cond_broadcast . b c )
    } )
}

// Until it has rung more than `heard` times, `ms` milliseconds at most.
@ otel_bell_wait OtelBell b i heard i ms → v {
    ? <= ms 0 { ^ } {}
    ( mutex_with . b m \ → v {
        ? == heard ( atomic_load . b rings ) { : b _rung ( cond_wait_ms . b c . b m ms ) } {}
    } )
}
