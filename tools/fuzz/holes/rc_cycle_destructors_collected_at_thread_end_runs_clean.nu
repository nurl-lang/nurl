// rc_cycle_destructors_collected_at_thread_end_runs_clean: cycles whose destructors read a sibling, keep a handle on one and panic, left as garbage by a thread's body under `recover` and by the thread itself: collected by `rc_collect` in the thread, and at the thread's end.
// Guard for AGORA-1064: the collection at a context's end is the same release.
// main 55ee3d5: accepted, heap-use-after-free READ in drop__Node under nurl__cc_run_roots on the thread.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: the three destructor shapes collected on a second thread, and quiet cycles left to the thread's end
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`

// mode 0: the destructor only records its run. 1: it reads each kid's
// name through its handle. 2: it stores a handle on each kid in `grave`.
// 3: it panics.
: Node {
    String name
    i id
    i mode
    ( Rc ( Vec i ) ) log
    ( Rc ( Vec ( Rc Node ) ) ) grave
    ( Vec ( Rc Node ) ) kids
}

% Drop Node {
    @ drop Node n → v {
        : ( Vec i ) lg ( rc_get [( Vec i )] . n log )
        ( vec_push [i] lg . n id )
        ? == . n mode 1 {
            ~ k . n kids {
                : Node kn ( rc_get [Node] k )
                ( nurl_println ( string_data . kn name ) )
            }
        } {}
        ? == . n mode 2 {
            : ( Vec ( Rc Node ) ) g ( rc_get [( Vec ( Rc Node ) )] . n grave )
            ~ k . n kids { ( vec_push [( Rc Node )] g ( rc_clone [Node] k ) ) }
        } {}
        ? == . n mode 3 { ( panic ( nurl_str_cat `panic in the destructor of ` ( string_data . n name ) ) ) } {}
    }
}

@ mk s t i id i mode ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → ( Rc Node ) {
    ^ ( rc_new [Node] @ Node { ( string_from t ) id mode ( rc_clone [( Vec i )] log ) ( rc_clone [( Vec ( Rc Node ) )] grave ) ( vec_new [( Rc Node )] ) } )
}

@ link ( Rc Node ) from ( Rc Node ) to → v {
    : Node nf ( rc_get [Node] from )
    ( vec_push [( Rc Node )] . nf kids ( rc_clone [Node] to ) )
}

// Three nodes in a ring, each with destructor mode `mode`.
@ ring i base i mode ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    : ( Rc Node ) a ( mk `node a, with a name long enough for the heap` + base 1 mode log grave )
    : ( Rc Node ) b ( mk `node b, with a name long enough for the heap` + base 2 mode log grave )
    : ( Rc Node ) c ( mk `node c, with a name long enough for the heap` + base 3 mode log grave )
    ( link a b )
    ( link b c )
    ( link c a )
}

// How many destructors ran since the last call; the log is emptied.
@ ran ( Rc ( Vec i ) ) log → i {
    : ( Vec i ) lg ( rc_get [( Vec i )] log )
    : i n ( vec_len [i] lg )
    ( vec_clear [i] lg )
    ^ n
}

// The destructors kept `want` handles, and each names an empty block:
// reading it panics. They are dropped here.
@ kept_are_empty ( Rc ( Vec ( Rc Node ) ) ) grave i want → i {
    : ( Vec ( Rc Node ) ) g ( rc_get [( Vec ( Rc Node ) )] grave )
    ? != ( vec_len [( Rc Node )] g ) want { ^ 100 } {}
    : ~ i bad 0
    : ~ i k 0
    ~ < k ( vec_len [( Rc Node )] g ) {
        : ( Rc Node ) h ( rc_clone [Node] ( vec_at [( Rc Node )] g k ) )
        : !v PanicInfo r ( recover \ → v {
            : Node hn ( rc_get [Node] h )
            ( nurl_println ( string_data . hn name ) )
        } )
        ?? r { T _ → { = bad + bad 1 } F _ → {} }
        = k + k 1
    }
    ( vec_clear [( Rc Node )] g )
    ^ bad
}

// The three shapes, each left as garbage: destructors that read a
// sibling, that keep a handle on one, that panic.
@ leave_garbage ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    ( ring 0 1 log grave )
    ( ring 10 2 log grave )
    ( ring 20 3 log grave )
}

@ work → i {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec ( Rc Node ) ) ) grave ( rc_new [( Vec ( Rc Node ) )] ( vec_new [( Rc Node )] ) )
    ( leave_garbage log grave )
    : !v PanicInfo r ( recover \ → v { ( rc_collect ) } )
    ?? r { T _ → { ^ 1 } F _ → {} }
    ? != ( ran log ) 9 { ^ 2 } {}
    ? != ( kept_are_empty grave 3 ) 0 { ^ 3 } {}
    // Left for the end of the thread: a cycle that keeps handles (the
    // registry is garbage with it by then), and a quiet one.
    ( ring 30 2 log grave )
    ( ring 40 0 log grave )
    ^ 0
}

@ main → i {
    : Atomic res ( atomic_new 9 )
    ?? ( thread_spawn \ → v { ( atomic_store res ( work ) ) } ) {
        T t → { ( thread_join t ) }
        F _ → { ^ 8 }
    }
    ^ ( atomic_load res )
}
