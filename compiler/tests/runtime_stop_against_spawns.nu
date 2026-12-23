// Threads that spawn and join while another stops the runtime over and over
// (AGORA-1515). A spawn starts the runtime when it is down, but the stop may
// come between the start and the queue: the fiber went into a run that was
// over, no thread started another, and the join of it never returned (1 run
// in 5 of 12 000 joins). A fiber now enters only a runtime that runs.
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

@ main → i {
    : Atomic left ( atomic_new 4 )
    : Atomic joins ( atomic_new 0 )
    : Atomic stops ( atomic_new 0 )
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i k 0
    ~ < k 4 {
        : !Thread ThreadErr r ( thread_spawn_owned \ → v {
            : ~ i n 0
            // …and until ten stops have come, however late the first is
            ~ | < n 400 < ( atomic_load stops ) 10 {
                ( fiber_join ( spawn_joinable \ → v { ( yield ) } ) )
                ( atomic_add joins 1 )
                = n + n 1
            }
            ( atomic_add left - 0 1 )
        } )
        ?? r { T t → { ( vec_push [Thread] ts t ) } F e → { ( nurl_println `no thread` ) } }
        = k + k 1
    }
    ~ > ( atomic_load left ) 0 { ( runtime_shutdown ) ( atomic_add stops 1 ) }
    ~ > ( vec_len [Thread] ts ) 0 { ?? ( vec_pop [Thread] ts ) { T t → { ( thread_join t ) } F → {} } }
    ( nurl_println ? >= ( atomic_load joins ) 1600 `every join returned` `joins missing` )
    ( runtime_shutdown )
    ^ 0
}
