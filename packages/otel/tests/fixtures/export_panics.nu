// export_panics.nu — an exporter that panics loses its records; the program
// and the exports after it go on.

$ `deps/otel/src/worker.nu`
$ `stdlib/std/atomic.nu`

@ main → i {
    : OtelWorker w ( otel_worker_new ( otel_queue_new 10 10 ) 60000 )
    : Atomic calls ( atomic_new 0 )
    : Atomic bytes ( atomic_new 0 )
    : b _started ( otel_worker_start ( mem_dup w ) \ OtelTaken t → v {
        ? == 0 ( atomic_add calls 1 ) { ( nurl_panic `no such day` ) } {}
        ~ shard . t shards { ~ run shard { : i _n ( atomic_add bytes ( vec_len [u] . run bytes ) ) } }
    } )
    : ~ i k 0
    ~ < k 3 {
        : b _put ( otel_queue_put . w queue 0 1 \ ( Vec u ) out → v { ( vec_push [u] out # u 7 ) } )
        = k + k 1
    }
    : b first ( otel_worker_flush w 5000 )
    : b _put ( otel_queue_put . w queue 0 1 \ ( Vec u ) out → v { ( vec_push [u] out # u 7 ) } )
    : b last ( otel_worker_stop w 5000 )
    ( nurl_println ? & first last `both exports came to an end` `one hangs` )
    ( nurl_println_int ( otel_queue_dropped . w queue ) )
    ( nurl_println_int ( atomic_load bytes ) )
    ^ 0
}
