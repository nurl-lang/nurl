// The fiber runtime starts with the first `spawn`, and several threads may
// make their first one at the same moment: one of them starts it, once, and
// every fiber runs. It stops with runtime_shutdown and starts again with the
// next spawn, so every round here is such a start (AGORA-1515).
$ `stdlib/core/vec.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`

@ round Atomic n → v {
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i k 0
    ~ < k 8 {
        = k + k 1
        ?? ( thread_spawn \ → v {
            ( spawn_owned \ → v { ( atomic_add n 1 ) } )
        } ) {
            T t → { ( vec_push [Thread] ts t ) }
            F e → { ( nurl_println `no thread` ) }
        }
    }
    ~ t ts { ( thread_join t ) }
    ( runtime_run )
    ( runtime_shutdown )
}

@ main → i {
    : Atomic n ( atomic_new 0 )
    : ~ i r 0
    ~ < r 60 {
        = r + r 1
        ( round n )
    }
    ( nurl_print `fibers run: ` )
    ( nurl_println_int ( atomic_load n ) )
    ^ 0
}
