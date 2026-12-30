// diag_sync_pool_error_not_sync.nu
// A pool hands the errors it was made with to every caller that waits in
// vain, on whichever thread: copies of a PNCounter in one are one state,
// which those threads would change together. So a pool's E must be Sync.

$ `stdlib/dist/crdt.nu`
$ `stdlib/std/pool.nu`

: Refused { PNCounter times }

@ main → i {
    : PNCounter times ( pncounter_new )
    : ( Pool i Refused ) p ( pool_new [i Refused]
    \ → !i Refused { ^ @ !i Refused { T 1 } }
    \ i x → b { ^ T }
    @ PoolCfg { 0 1 0 0 } @ Refused { times } @ Refused { times } )
    ^ ( pool_live [i Refused] p )
}
