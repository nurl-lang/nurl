// rc_cycle_destructor_panicking_under_the_collector_runs_clean: a cycle whose destructors panic, collected under `recover`; then two more cycles and `( rc_collect )`.
// Guard for AGORA-1064: the collector's release is a journaled frame: the panic's drain drops the values after the one that panicked, each once, frees the blocks and the collector's own lists, and leaves the collector usable. Before, the panic jumped out of the collector with `collecting` set (no cycle was collected on the thread again) and its work lists and the rest of the garbage leaked.
// main 55ee3d5: accepted, LeakSanitizer: the collector's vectors (nurl__cc_push) and the nodes.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: a destructor that panics inside the collector, under recover: the rest of the cycle is released, nothing leaks, and later cycles are collected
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

@ main → i {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec ( Rc Node ) ) ) grave ( rc_new [( Vec ( Rc Node ) )] ( vec_new [( Rc Node )] ) )
    ( ring 0 3 log grave )
    : !v PanicInfo r ( recover \ → v { ( rc_collect ) } )
    ?? r { T _ → { ^ 1 } F _ → {} }
    ? != ( ran log ) 3 { ^ 2 } {}
    ( ring 10 0 log grave )
    ( ring 20 0 log grave )
    ( rc_collect )
    ? != ( ran log ) 6 { ^ 3 } {}
    ^ 0
}
