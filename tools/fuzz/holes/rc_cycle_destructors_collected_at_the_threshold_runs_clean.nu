// rc_cycle_destructors_collected_at_the_threshold_runs_clean: cycles whose destructors read a sibling, keep a handle on one and panic, collected when the buffer of possible roots fills: here inside the release of a `Vec` of handles, under `recover`.
// Guard for AGORA-1064: the threshold run is the same release as `rc_collect`'s, and it does not start inside a release (a value's drop by the runtime, a container's elements: the handle just dropped lies in a value whose drop has begun); it runs where that release ends.
// main 55ee3d5: accepted, heap-use-after-free READ in drop__Node under nurl__cc_run_roots under nurl_cc_possible_root.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: the three destructor shapes collected by the threshold run, which is reached inside a Vec's release and waits for its end
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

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

// `p` gets a kid, which then points back at it. No handle is dropped on
// the way (each node moves to where it is kept): no possible root is filed.
@ push_kid ( Rc Node ) p i base ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    : Node np ( rc_get [Node] p )
    ( vec_push [( Rc Node )] . np kids ( mk `node b, with a name long enough for the heap` + base 2 0 log grave ) )
}

@ link_back ( Rc Node ) p → v {
    : Node np ( rc_get [Node] p )
    ( link ( vec_at [( Rc Node )] . np kids 0 ) p )
}

// A two-node cycle with quiet destructors, kept by the one handle pushed
// to `held`.
@ add_pair ( Vec ( Rc Node ) ) held i base ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    ( vec_push [( Rc Node )] held ( mk `node a, with a name long enough for the heap` + base 1 0 log grave ) )
    : i at - ( vec_len [( Rc Node )] held ) 1
    ( push_kid ( vec_at [( Rc Node )] held at ) base log grave )
    ( link_back ( vec_at [( Rc Node )] held at ) )
}

@ fill ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    // 5000 cycles, each kept by one handle in `held`: dropping `held`
    // (where this function ends) files 5000 possible roots, past the
    // threshold of 4096, from inside the Vec's release.
    : ~ ( Vec ( Rc Node ) ) held ( vec_new [( Rc Node )] )
    : ~ i k 0
    ~ < k 5000 {
        ( add_pair held * 100 + k 1 log grave )
        = k + k 1
    }
    // Nine roots, no collection yet.
    ( leave_garbage log grave )
}

@ main → i {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec ( Rc Node ) ) ) grave ( rc_new [( Vec ( Rc Node ) )] ( vec_new [( Rc Node )] ) )
    : !v PanicInfo r ( recover \ → v { ( fill log grave ) } )
    ?? r { T _ → { ^ 1 } F _ → {} }
    // One collection, where the Vec's release ended: the three rings
    // (9 destructors) and every pair.
    ? != ( ran log ) 10009 { ^ 2 } {}
    ( rc_collect )
    ? != ( ran log ) 0 { ^ 4 } {}
    ? != ( kept_are_empty grave 3 ) 0 { ^ 3 } {}
    ^ 0
}
