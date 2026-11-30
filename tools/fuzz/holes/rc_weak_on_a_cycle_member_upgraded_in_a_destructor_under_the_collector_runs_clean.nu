// rc_weak_on_a_cycle_member_upgraded_in_a_destructor_under_the_collector_runs_clean: a two-node cycle whose first node holds a `Weak` on the second and upgrades it in its `% Drop`, collected; the handle it would get is stored in a registry.
// Guard for AGORA-1064: `weak_upgrade` answers `F` for a block the collector is releasing: its value is gone, whatever handles the cycle's own values still hold on it.
// main 55ee3d5: accepted, runs clean (the count of a garbage block was zero during the release: the upgrade answered `F`). The count is the handles now, so the answer is the dead mark's.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: a Weak on a member of a collected cycle upgrades to nothing inside a destructor the collector runs
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: UNode { i id ( Rc ( Vec ( Rc UNode ) ) ) grave ? ( Weak UNode ) back ( Vec ( Rc UNode ) ) kids }

% Drop UNode {
    @ drop UNode n → v {
        ?? . n back {
            T w → {
                ?? ( weak_upgrade [UNode] w ) {
                    T up → {
                        : ( Vec ( Rc UNode ) ) g ( rc_get [( Vec ( Rc UNode ) )] . n grave )
                        ( vec_push [( Rc UNode )] g up )
                    }
                    F → {}
                }
            }
            F → {}
        }
    }
}

@ make ( Rc ( Vec ( Rc UNode ) ) ) grave → v {
    : ( Rc UNode ) b ( rc_new [UNode] @ UNode { 2 ( rc_clone [( Vec ( Rc UNode ) )] grave ) @ ?( Weak UNode ) { F } ( vec_new [( Rc UNode )] ) } )
    : ~ ( Vec ( Rc UNode ) ) ak ( vec_new [( Rc UNode )] )
    ( vec_push [( Rc UNode )] ak ( rc_clone [UNode] b ) )
    : ( Rc UNode ) a ( rc_new [UNode] @ UNode { 1 ( rc_clone [( Vec ( Rc UNode ) )] grave ) @ ?( Weak UNode ) { T ( rc_downgrade [UNode] b ) } ak } )
    : UNode nb ( rc_get [UNode] b )
    ( vec_push [( Rc UNode )] . nb kids ( rc_clone [UNode] a ) )
}

@ main → i {
    : ( Rc ( Vec ( Rc UNode ) ) ) grave ( rc_new [( Vec ( Rc UNode ) )] ( vec_new [( Rc UNode )] ) )
    ( make grave )
    ( rc_collect )
    // What the destructor kept names an empty block now: reading it
    // panics, and a Weak on it upgrades to nothing.
    : ( Vec ( Rc UNode ) ) g ( rc_replace [( Vec ( Rc UNode ) )] grave ( vec_new [( Rc UNode )] ) )
    : ~ i bad 0
    : ~ i k 0
    ~ < k ( vec_len [( Rc UNode )] g ) {
        : ( Rc UNode ) h ( rc_clone [UNode] ( vec_at [( Rc UNode )] g k ) )
        : ( Weak UNode ) w ( rc_downgrade [UNode] h )
        ?? ( weak_upgrade [UNode] w ) { T up → { = bad + bad 1 } F → {} }
        : !v PanicInfo r ( recover \ → v {
            : UNode hn ( rc_get [UNode] h )
            ( nurl_println_int . hn id )
        } )
        ?? r { T _ → { = bad + bad 1 } F _ → {} }
        = k + k 1
    }
    ^ bad
}
