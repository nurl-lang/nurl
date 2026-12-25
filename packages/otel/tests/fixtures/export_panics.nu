// export_panics.nu — an export that panics is over, and the ones after it go on.

$ `deps/otel/src/worker.nu`
$ `stdlib/std/atomic.nu`

@ main → i {
    : OtelWorker w ( otel_worker_new ( otel_bell_new ) 60000 )
    : Atomic calls ( atomic_new 0 )
    : b _started ( otel_worker_start ( mem_dup w ) \ → b { ^ F } \ → ( @ v ) {
        ^ \ → v { ? == 0 ( atomic_add calls 1 ) { ( nurl_panic `no such day` ) } {} }
    } )
    : b first ( otel_worker_flush w 5000 )
    : b last ( otel_worker_stop w 5000 )
    ( nurl_println ? & first last `both exports came to an end` `one hangs` )
    ( nurl_println_int ( atomic_load calls ) )
    ^ 0
}
