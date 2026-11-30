// rc_chain_destructor_panicking_in_its_release_under_recover_runs_clean: a chain of six `Rc` links whose third destructor panics, dropped under `recover`; then a resource-holding cycle is made and left.
// Guard for AGORA-1064: the runtime's release of a value that holds handles (`nurl_rc_drop_value`) is a journaled frame inside a recover extent: the panic's drain frees the block whose value's drop panicked and puts the release depth back. Before, the panic jumped past it: the block was never freed (the links after it leaked with it), and the depth stayed raised, so a cycle holding a resource was never again released at once and the context's collector state leaked at its end.
// main 55ee3d5: accepted, LeakSanitizer: three blocks.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: a destructor that panics inside the runtime's release of a chain of Rc links, under recover: every link is dropped once and freed, and a resource-holding cycle made after it is still released at once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/core/marker.nu`

: Link { String name i id i boom ( Rc ( Vec i ) ) log ? ( Rc Link ) next }

% Drop Link {
    @ drop Link l → v {
        : ( Vec i ) lg ( rc_get [( Vec i )] . l log )
        ( vec_push [i] lg . l id )
        ? == . l boom 1 { ( panic `panic in the destructor of a link` ) } {}
    }
}

: Res { i id ( Rc ( Vec i ) ) log }

% Drop Res {
    @ drop Res r → v {
        : ( Vec i ) lg ( rc_get [( Vec i )] . r log )
        ( vec_push [i] lg . r id )
    }
}

% Resource Res {}

: RNode { Res r ? ( Rc RNode ) next }

@ chain i n i boom_at ( Rc ( Vec i ) ) log → ( Rc Link ) {
    : ~ ( Rc Link ) head ( rc_new [Link] @ Link { ( string_from `the last link, a name long enough for the heap` ) 0 0 ( rc_clone [( Vec i )] log ) @ ?( Rc Link ) { F } } )
    : ~ i k 1
    ~ < k n {
        = head ( rc_new [Link] @ Link { ( string_from `a link, with a name long enough for the heap` ) k ? == k boom_at 1 0 ( rc_clone [( Vec i )] log ) @ ?( Rc Link ) { T head } } )
        = k + k 1
    }
    ^ head
}

@ resource_pair ( Rc ( Vec i ) ) log → v {
    : ( Rc RNode ) a ( rc_new [RNode] @ RNode { @ Res { 1 ( rc_clone [( Vec i )] log ) } @ ?( Rc RNode ) { F } } )
    : ( Rc RNode ) b ( rc_new [RNode] @ RNode { @ Res { 2 ( rc_clone [( Vec i )] log ) } @ ?( Rc RNode ) { T ( rc_clone [RNode] a ) } } )
    ( rc_set [RNode] a @ RNode { @ Res { 3 ( rc_clone [( Vec i )] log ) } @ ?( Rc RNode ) { T ( rc_clone [RNode] b ) } } )
}

@ ran ( Rc ( Vec i ) ) log → i {
    : ( Vec i ) lg ( rc_get [( Vec i )] log )
    : i n ( vec_len [i] lg )
    ( vec_clear [i] lg )
    ^ n
}

@ main → i {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : !v PanicInfo r ( recover \ → v {
        : ( Rc Link ) c ( chain 6 3 log )
    } )
    ?? r { T _ → { ^ 1 } F _ → {} }
    ? != ( ran log ) 6 { ^ 2 } {}
    ( resource_pair log )
    // Closed where the pair became garbage (the Res of the value rc_set
    // replaced, and the two of the cycle).
    ? != ( ran log ) 3 { ^ 3 } {}
    ^ 0
}
