// rc_garbage_hanging_off_a_cycle_dropped_after_what_holds_it_runs_clean: a two-node cycle that holds a chain of three more nodes; every destructor of the chain reads its kid's name through its handle; the chain's handles are the last the program drops (so the collector finds the chain first), then `( rc_collect )`.
// Guard for AGORA-1064: the collector drops the values of a garbage set in the order reference counting would have: a value that is in no cycle after every value that holds a handle on it. So a destructor outside a cycle finds what its value holds still whole, as it does when no collector is involved. Before, the values were dropped in the order the collector's walk found them: here the chain's last node first, and the node before it read a dropped value.
// main 55ee3d5: accepted, heap-use-after-free READ in drop__Node under nurl__cc_run_roots.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: garbage that hangs off a cycle is dropped after what holds it, so its destructors read what their values hold; no destructor panics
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

@ make ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    : ( Rc Node ) a ( mk `node a, with a name long enough for the heap` 1 0 log grave )
    : ( Rc Node ) b ( mk `node b, with a name long enough for the heap` 2 0 log grave )
    : ( Rc Node ) t1 ( mk `chain 1, with a name long enough for the heap` 3 1 log grave )
    : ( Rc Node ) t2 ( mk `chain 2, with a name long enough for the heap` 4 1 log grave )
    : ( Rc Node ) t3 ( mk `chain 3, with a name long enough for the heap` 5 1 log grave )
    ( link a b )
    ( link b a )
    ( link a t1 )
    ( link t1 t2 )
    ( link t2 t3 )
    // (t3, t2, t1 go first where this function ends: the collector's
    // roots begin with the end of the chain.)
}

@ main → i {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec ( Rc Node ) ) ) grave ( rc_new [( Vec ( Rc Node ) )] ( vec_new [( Rc Node )] ) )
    ( make log grave )
    : !v PanicInfo r ( recover \ → v { ( rc_collect ) } )
    ?? r { T _ → {} F _ → { ^ 1 } }
    // The chain in order, after the cycle that held it.
    : ( Vec i ) lg ( rc_get [( Vec i )] log )
    ? != ( vec_len [i] lg ) 5 { ^ 2 } {}
    ? | | != ( vec_at [i] lg 2 ) 3 != ( vec_at [i] lg 3 ) 4 != ( vec_at [i] lg 4 ) 5 { ^ 3 } {}
    ^ 0
}
