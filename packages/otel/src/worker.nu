// otel/worker.nu — the thread that exports what a queue holds: every so
// often, when a batch is full, when somebody waits for a flush, and once
// more as the program ends.
//
// It is a thread of the operating system and not a fiber, so it works in a
// program without fibers, and a backend that hangs holds up no fiber of the
// program's. What it does leaves no telemetry of its own.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`
$ `queue.nu`

// `asked` and `done` count flushes: one asked for is done when `done` has
// reached its number. `stop_at`: 0 while the program runs, then the time, on
// the monotonic clock in ms, by which the last export must be over.
: OtelWorker {
    OtelQueue queue
    i delay_ms
    Atomic asked
    Atomic done
    Atomic stop_at
    Atomic gone
    OtelBell progress
    ( Locked Thread ) thread
}

@ otel_worker_new OtelQueue queue i delay_ms → OtelWorker {
    ^ @ OtelWorker {
        queue delay_ms ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( otel_bell_new )
        ( locked_new [Thread] ( thread_null ) )
    }
}

// `export` is handed what the queue held.
@ otel_worker_start OtelWorker w ( @ v OtelTaken ) export → b {
    : ( Locked Thread ) thread ( mem_dup . w thread )
    ^ ?? ( thread_spawn \ → v { ( __worker_run w export ) } ) {
        T t → { ( locked_set [Thread] thread t ) T }
        F _ → F
    }
}

// A panic in here is records lost, and no trouble of the program's.
@ __export_safely OtelWorker w OtelTaken t ( @ v OtelTaken ) export → v {
    ?? ( recover \ → v { ( export t ) } ) {
        T _ → {}
        F e → {
            ( otel_queue_count_dropped . w queue . t count )
            ( log_warnf1 `otel: an export stopped: {}` ( string_data . e msg ) )
        }
    }
}

@ __worker_run OtelWorker w ( @ v OtelTaken ) export → v {
    : TraceScope _quiet ( trace_suppress )
    : ~ OtelTaken t ( otel_taken_new )
    : ~ i due + ( monotonic_ms ) . w delay_ms
    : ~ b running T
    ~ running {
        : i heard ( otel_bell_rings . . w queue bell )
        ( trace_clock_sync )
        : i asked ( atomic_load . w asked )
        : b stopping != 0 ( atomic_load . w stop_at )
        ? | | | stopping > asked ( atomic_load . w done ) >= ( monotonic_ms ) due >= ( otel_queue_count . w queue ) . . w queue batch {
            ( otel_queue_take . w queue t )
            ( __export_safely w t export )
            = due + ( monotonic_ms ) . w delay_ms
            ( atomic_store . w done asked )
            ( otel_bell_ring . w progress )
        } { ( otel_bell_wait . . w queue bell heard - due ( monotonic_ms ) ) }
        = running ! stopping
    }
    ( atomic_store . w gone 1 )
    ( otel_bell_ring . w progress )
}

// The latest an export that began in time may go on until.
@ otel_worker_deadline OtelWorker w i until → i {
    : i stop ( atomic_load . w stop_at )
    ^ ? & != stop 0 < stop until stop until
}

// A wait of `ms`. F: cut short, for the program ends before it would be over.
@ otel_worker_wait OtelWorker w i ms → b {
    : i end + ( monotonic_ms ) ms
    ~ T {
        : i heard ( otel_bell_rings . . w queue bell )
        : i stop ( atomic_load . w stop_at )
        ? & != stop 0 < stop end { ^ F } {}
        ? >= ( monotonic_ms ) end { ^ T } {}
        ( otel_bell_wait . . w queue bell heard - end ( monotonic_ms ) )
    }
    ^ T
}

@ __worker_await OtelWorker w i until ( @ b ) over → b {
    ~ T {
        : i heard ( otel_bell_rings . w progress )
        ? ( over ) { ^ T } {}
        : i left - until ( monotonic_ms )
        ? <= left 0 { ^ F } {}
        ( otel_bell_wait . w progress heard left )
    }
    ^ F
}

// Export what has ended so far. T: done within `ms`.
@ otel_worker_flush OtelWorker w i ms → b {
    : i until + ( monotonic_ms ) ms
    : i mine + 1 ( atomic_add . w asked 1 )
    ( otel_bell_ring . . w queue bell )
    ^ ( __worker_await w until \ → b { ^ | >= ( atomic_load . w done ) mine != 0 ( atomic_load . w gone ) } )
}

// Export what has ended so far within `ms`, take nothing more in, and end. T:
// it has, and the thread is no more. (One that hangs past that is left to
// itself.)
@ otel_worker_stop OtelWorker w i ms → b {
    : i until + ( monotonic_ms ) ? > ms 0 ms 1
    ( otel_queue_close . w queue )
    : b _first ( atomic_cas . w stop_at 0 until )
    ( otel_bell_ring . . w queue bell )
    ? ! ( __worker_await w until \ → b { ^ != 0 ( atomic_load . w gone ) } ) { ^ F } {}
    : i _joined ( thread_join ( locked_get [Thread] . w thread ) )
    ^ T
}
