// diag_sync_pool_closure_changes_capture.nu
// Every thread that finds no idle resource makes one, so a pool's `make`,
// `check` and `probe` run on several threads at once: one that grows a Vec
// it captured is refused. An Atomic, or a Locked, is what they may share.

$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/pool.nu`

@ counted Atomic made → ( Pool i PoolErr ) {
    ^ ( pool_new [i PoolErr]
    \ → !i PoolErr { ^ @ !i PoolErr { T ( atomic_add made 1 ) } }
    \ i x → b { ^ T }
    @ PoolCfg { 0 4 -1 0 } # PoolErr PoolTimeout # PoolErr PoolClosed )
}

@ main → i {
    : ( Vec i ) made ( vec_new [i] )
    : ( Pool i PoolErr ) p ( pool_new [i PoolErr]
    \ → !i PoolErr { ( vec_push [i] made 1 ) ^ @ !i PoolErr { T 1 } }
    \ i x → b { ^ T }
    @ PoolCfg { 0 4 -1 0 } # PoolErr PoolTimeout # PoolErr PoolClosed )
    ^ ( pool_live [i PoolErr] p )
}
