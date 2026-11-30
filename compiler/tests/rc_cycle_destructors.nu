// rc_cycle_destructors.nu — what a destructor run by the cycle collector
// may rely on (docs/MEMORY.md §7.7, AGORA-1064).
//
// The collector releases garbage the way reference counting would have,
// had the cycles not been there: a value that is in no cycle is dropped
// after every value that holds a handle on it, so its destructor finds
// what its value holds still whole. A cycle has no such order: there the
// collector takes one member's value after the other, each once, and a
// destructor that reads a member taken before it panics (it does not read
// a dropped value). A handle a destructor stores elsewhere names an empty
// block that panics on access and is freed when that handle goes; a
// `Weak` on a block the collector emptied upgrades to nothing. A
// destructor that panics leaves the rest of the garbage released and the
// collector usable.
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

// mode 0: the destructor only records its run. 1: it reads each kid's
// name. 2: it stores a handle on each kid in `grave`. 3: it panics.
// 4: it upgrades `back`.
: Node {
    String name
    i id
    i mode
    ( Rc ( Vec i ) ) log
    ( Rc ( Vec ( Rc Node ) ) ) grave
    ? ( Weak Node ) back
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
        ? == . n mode 4 {
            ?? . n back {
                T w → {
                    ?? ( weak_upgrade [Node] w ) {
                        T up → { ( nurl_println `upgrade: a handle` ) }
                        F → { ( nurl_println `upgrade: gone` ) }
                    }
                }
                F → {}
            }
        } {}
    }
}

@ mk s t i id i mode ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → ( Rc Node ) {
    ^ ( rc_new [Node] @ Node { ( string_from t ) id mode ( rc_clone [( Vec i )] log ) ( rc_clone [( Vec ( Rc Node ) )] grave ) @ ?( Weak Node ) { F } ( vec_new [( Rc Node )] ) } )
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

// A ring of two that holds a chain of three more nodes; the chain's
// destructors read their kids. The chain's handles are the last dropped
// here: the collector finds the end of the chain first.
@ ring_with_chain i base ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    : ( Rc Node ) a ( mk `node a, with a name long enough for the heap` + base 1 0 log grave )
    : ( Rc Node ) b ( mk `node b, with a name long enough for the heap` + base 2 0 log grave )
    : ( Rc Node ) t1 ( mk `chain 1, with a name long enough for the heap` + base 3 1 log grave )
    : ( Rc Node ) t2 ( mk `chain 2, with a name long enough for the heap` + base 4 1 log grave )
    : ( Rc Node ) t3 ( mk `chain 3, with a name long enough for the heap` + base 5 1 log grave )
    ( link a b )
    ( link b a )
    ( link a t1 )
    ( link t1 t2 )
    ( link t2 t3 )
}

// A ring of two whose first node holds a Weak on the second.
@ weak_ring i base ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
    : ( Rc Node ) b ( mk `node b, with a name long enough for the heap` + base 2 0 log grave )
    : ( Rc Node ) a ( rc_new [Node] @ Node { ( string_from `node a, with a name long enough for the heap` ) + base 1 4 ( rc_clone [( Vec i )] log ) ( rc_clone [( Vec ( Rc Node ) )] grave ) @ ?( Weak Node ) { T ( rc_downgrade [Node] b ) } ( vec_new [( Rc Node )] ) } )
    ( link a b )
    ( link b a )
}

@ show_log s label ( Rc ( Vec i ) ) log → v {
    : ( Vec i ) lg ( rc_get [( Vec i )] log )
    ( nurl_print label )
    ( nurl_print `: dropped` )
    ~ x lg { ( nurl_print ` ` ) ( nurl_print_int x ) }
    ( nurl_print `\n` )
    ( vec_clear [i] lg )
}

@ collect_under_recover s label → v {
    : !v PanicInfo r ( recover \ → v { ( rc_collect ) } )
    ?? r {
        T _ → { ( nurl_println ( nurl_str_cat label `: no panic` ) ) }
        F e → { ( nurl_println ( nurl_str_cat3 label `: recovered: ` ( string_data . e msg ) ) ) }
    }
}

@ body → v {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec ( Rc Node ) ) ) grave ( rc_new [( Vec ( Rc Node ) )] ( vec_new [( Rc Node )] ) )

    // Destructors that touch nothing of the cycle.
    ( ring 0 0 log grave )
    ( collect_under_recover `quiet` )
    ( show_log `quiet` log )

    // What hangs off a cycle is dropped after what holds it: its
    // destructors read their kids, and none panics.
    ( ring_with_chain 100 log grave )
    ( collect_under_recover `chain` )
    ( show_log `chain` log )

    // Destructors that read a member of their own cycle: the one that
    // reads the member taken first panics; each ran once, the cycle is
    // released.
    ( ring 10 1 log grave )
    ( collect_under_recover `read` )
    ( show_log `read` log )

    // The collector works after it.
    ( ring 20 0 log grave )
    ( collect_under_recover `after read` )
    ( show_log `after read` log )

    // Destructors that keep a handle on a sibling: the handles are left
    // on empty blocks.
    ( ring 30 2 log grave )
    ( collect_under_recover `keep` )
    ( show_log `keep` log )
    : ( Vec ( Rc Node ) ) g ( rc_get [( Vec ( Rc Node ) )] grave )
    ( nurl_print `kept handles: ` ) ( nurl_print_int ( vec_len [( Rc Node )] g ) ) ( nurl_print `\n` )
    : !v PanicInfo r ( recover \ → v {
        : ( Rc Node ) first ( rc_clone [Node] ( vec_at [( Rc Node )] g 0 ) )
        : Node fn ( rc_get [Node] first )
        ( nurl_println ( string_data . fn name ) )
    } )
    ?? r {
        T _ → { ( nurl_println `kept handle: read` ) }
        F e → { ( nurl_println ( nurl_str_cat `kept handle: ` ( string_data . e msg ) ) ) }
    }
    ( vec_clear [( Rc Node )] g )
    ( show_log `kept handles dropped` log )

    // A destructor that panics: the rest of the cycle is released, the
    // collector is usable.
    ( ring 40 3 log grave )
    ( collect_under_recover `panic` )
    ( show_log `panic` log )
    ( ring 50 0 log grave )
    ( collect_under_recover `after panic` )
    ( show_log `after panic` log )

    // A Weak on a member of the cycle, upgraded in a destructor: a handle
    // while that member's value is still there.
    ( weak_ring 60 log grave )
    ( collect_under_recover `weak` )
    ( show_log `weak` log )
}

@ main → i {
    ( body )
    ( rc_collect )
    ^ 0
}
