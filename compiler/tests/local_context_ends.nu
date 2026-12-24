// local_context_ends.nu — what a context still carries when it ends is
// dropped (stdlib/std/fiber_local.nu): a fiber's, a thread's, and the main
// one's when the program exits. That goes for a value which a refcount cycle's
// destructor sets, and for a cycle which a value's destructor leaves.

$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/thread.nu`

@ said s what String who → v { ( nurl_print what ) ( nurl_println ( string_data who ) ) }

// A value that says when it goes, and may leave a cycle behind.
: Carried { String name b leaves_a_cycle }

% Drop Carried {
    @ drop Carried c → v {
        ( said `dropped: ` . c name )
        ? . c leaves_a_cycle { ( cycle ( string_from `the cycle of a value` ) F ) } {}
    }
}

@ make_local → ( FiberLocal ( Arc Carried ) ) { ^ ( fiber_local_new [( Arc Carried )] ) }

: ( FiberLocal ( Arc Carried ) ) g_carried ( make_local )

@ carry s name b leaves_a_cycle → v {
    : ( Arc Carried ) c ( arc_new [Carried] @ Carried { ( string_from name ) leaves_a_cycle } )
    : ?( Arc Carried ) _was ( fiber_local_set [( Arc Carried )] g_carried @ ?( Arc Carried ) { T c } )
}

// One that holds itself. What drops it may set a value.
: Knot { String name b sets_a_value ( Vec ( Rc Knot ) ) itself }

% Drop Knot {
    @ drop Knot k → v {
        ( said `collected: ` . k name )
        ? . k sets_a_value { ( carry `the value of a cycle` F ) } {}
    }
}

@ cycle String name b sets_a_value → v {
    : ( Rc Knot ) k ( rc_new [Knot] @ Knot { ( string_clone name ) sets_a_value ( vec_new [( Rc Knot )] ) } )
    : Knot inside ( rc_get [Knot] k )
    ( vec_push [( Rc Knot )] . inside itself ( rc_clone [Knot] k ) )
}

@ main → i {
    ( fiber_join ( spawn_joinable \ → v { ( carry `a fiber's` F ) } ) )
    ( fiber_join ( spawn_joinable \ → v { ( cycle ( string_from `a fiber's cycle` ) T ) } ) )
    ( fiber_join ( spawn_joinable \ → v { ( carry `a fiber's, with a cycle` T ) } ) )
    ?? ( thread_spawn \ → v { ( cycle ( string_from `a thread's cycle` ) T ) } ) { T t → { ( thread_join t ) } F _ → {} }
    ( carry `the main one's` T )
    ( nurl_println `main returns` )
    ^ 0
}
