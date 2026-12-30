// packages/video/src/enc_crew.nu — who does the work.
//
// One thread alone, the caller's, or workers. Work is given out in an order in
// which nothing waits for what comes later, and what it waits for was begun
// before it: so it always goes on. As pictures wait for rows of others now
// and then, there are more workers than threads may run at once; who has to
// sleep hands its turn on.

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`
$ `deps/image/src/core.nu`
$ `enc_source.nu`
$ `enc_look.nu`
$ `enc_picture.nu`

// A picture as it was given, to be made ready.
: E4Make {
    E4Fresh fresh
    ? Image image
    ( Vec u ) planes  // …or its samples
    i width
    i height
    i w
    i h
}

// One of three.
: E4Task {
    ? E4Make make
    ? E4Scan scan
    ? E4Job code
}

@ _e4_task_make sink E4Make x → E4Task { ^ @ E4Task { @ ?E4Make { T x } @ ?E4Scan { F } @ ?E4Job { F } } }

@ _e4_task_scan sink E4Scan x → E4Task { ^ @ E4Task { @ ?E4Make { F } @ ?E4Scan { T x } @ ?E4Job { F } } }

@ _e4_task_code sink E4Job x → E4Task { ^ @ E4Task { @ ?E4Make { F } @ ?E4Scan { F } @ ?E4Job { T x } } }

@ __ew_make sink E4Make from → v {
    : ~ E4Make j from
    ?? . j image {
        T im → { ( _e4_take_image . j fresh im . j w . j h ) }
        F → { ( _e4_take_planes . j fresh . j planes . j width . j height . j w . j h ) }
    }
    ( _e4_ready . j fresh . j w . j h )
}

@ __ew_do inout E4Canvas v sink E4Task from → v {
    : ~ E4Task t from
    ?? ( mem_replace [? E4Make] . t make @ ?E4Make { F } ) { T x → { ( __ew_make x ) } F → {} }
    ?? ( mem_replace [? E4Scan] . t scan @ ?E4Scan { F } ) { T x → { ( _e4_scan x . v turn ) } F → {} }
    ?? ( mem_replace [? E4Job] . t code @ ?E4Job { F } ) { T x → { ( _e4_job v x ) } F → {} }
}

: E4Crew {
    ( Channel E4Task ) tasks
    ( Vec Thread ) workers
    i most  // workers
    Semaphore turn
    E4Canvas own
}

@ _e4_crew i threads → E4Crew {
    : Semaphore turn ( sem_new ? < threads 1 1 threads )
    ^ @ E4Crew { ( chan_new [E4Task] ) ( vec_new [Thread] ) ? < threads 2 0 * 2 threads turn ( _e4_canvas ( mem_dup turn ) ) }
}

@ __ew_work ( Channel E4Task ) tasks Semaphore turn → v {
    : ~ E4Canvas v ( _e4_canvas ( mem_dup turn ) )
    ~ T {
        ?? ( chan_recv [E4Task] tasks ) {
            T t → {
                ( sem_acquire turn )
                ( __ew_do v t )
                ( sem_release turn )
            }
            F → { ^ }
        }
    }
}

@ _e4_crew_do inout E4Crew c sink E4Task t → v {
    ~ > . c most ( vec_len [Thread] . c workers ) {
        : ( Channel E4Task ) tasks . c tasks
        : Semaphore turn . c turn
        ?? ( thread_spawn \ → v { ( __ew_work tasks turn ) } ) {
            T one → { ( vec_push [Thread] . c workers one ) }
            // make do with those there are
            F _ → { = . c most ( vec_len [Thread] . c workers ) }
        }
    }
    ? > ( vec_len [Thread] . c workers ) 0 { : b _sent ( chan_send [E4Task] . c tasks t ) } { ( __ew_do . c own t ) }
}

% Drop E4Crew {
    @ drop sink E4Crew c → v {
        ( chan_close [E4Task] . c tasks )
        ~ t . c workers { : i _j ( thread_join t ) }
    }
}
