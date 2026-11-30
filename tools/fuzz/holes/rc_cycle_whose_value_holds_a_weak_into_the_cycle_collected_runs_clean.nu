// rc_cycle_whose_value_holds_a_weak_into_the_cycle_collected_runs_clean: a two-node cycle `a → b → a` where `a` also holds a `Weak` on `b`, then `( rc_collect )`; and the same with the `Weak` kept by `main` past the collection.
// Guard for AGORA-1064: the collector gives each garbage block's strong share of `weak` up after every value of the set is dropped. Before, dropping `a`'s value dropped the `Weak` on `b`, whose count was zero: it freed `b`'s block, which the collector then read (`weak`) and freed again.
// main 55ee3d5: accepted, heap-use-after-free READ in nurl__cc_free_block under nurl__cc_run_roots.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: a collected cycle one of whose values holds a Weak on another member; the blocks are freed once, after every value, and a Weak kept outside upgrades to nothing and frees the block when it goes
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: WNode { i id ? ( Weak WNode ) back ( Vec ( Rc WNode ) ) kids }

@ make → i {
    : ( Rc WNode ) b ( rc_new [WNode] @ WNode { 2 @ ?( Weak WNode ) { F } ( vec_new [( Rc WNode )] ) } )
    : ~ ( Vec ( Rc WNode ) ) ak ( vec_new [( Rc WNode )] )
    ( vec_push [( Rc WNode )] ak ( rc_clone [WNode] b ) )
    : ( Rc WNode ) a ( rc_new [WNode] @ WNode { 1 @ ?( Weak WNode ) { T ( rc_downgrade [WNode] b ) } ak } )
    : WNode nb ( rc_get [WNode] b )
    ( vec_push [( Rc WNode )] . nb kids ( rc_clone [WNode] a ) )
    ^ 1
}

// The same cycle; a Weak on `a` is handed out.
@ make_keeping → ( Weak WNode ) {
    : ( Rc WNode ) b ( rc_new [WNode] @ WNode { 2 @ ?( Weak WNode ) { F } ( vec_new [( Rc WNode )] ) } )
    : ~ ( Vec ( Rc WNode ) ) ak ( vec_new [( Rc WNode )] )
    ( vec_push [( Rc WNode )] ak ( rc_clone [WNode] b ) )
    : ( Rc WNode ) a ( rc_new [WNode] @ WNode { 1 @ ?( Weak WNode ) { T ( rc_downgrade [WNode] b ) } ak } )
    : WNode nb ( rc_get [WNode] b )
    ( vec_push [( Rc WNode )] . nb kids ( rc_clone [WNode] a ) )
    ^ ( rc_downgrade [WNode] a )
}

@ main → i {
    : i t ( make )
    ( rc_collect )
    : ( Weak WNode ) w ( make_keeping )
    ( rc_collect )
    ?? ( weak_upgrade [WNode] w ) {
        T up → { ^ 1 }
        F → {}
    }
    ^ 0
}
