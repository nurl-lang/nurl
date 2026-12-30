// stdlib/std/par.nu — data-parallel work over an index range, safely.
//
//   ( par_map_index [B] n nt f )   → ( Vec B )   f 0 … f (n-1), on up to
//                                    nt threads; result k is f k
//
// Lane l of nt runs indices l, l+nt, l+2nt, …; each result travels back
// over a channel with its index and lands in its slot, so nothing is
// shared mutably and the answers are the same numbers whatever the
// thread count. `f` runs on several threads at once: what it captures
// must be safe to share (numbers, an Arc of what it reads) — the
// compiler checks that where the closure is built. With nt ≤ 1, or one
// index, it runs in place.
//
// A panic of `f` is the caller's: where the caller has a `recover` around the
// call, it gets the panic when every lane is done, whichever thread it was
// raised on (of several, one). Without one the process ends where it was
// raised, as anywhere.
//
// What a batch of independent evaluations (an optimizer's gradient
// stencil, a model per series) needs, and what callers otherwise did by
// handing worker threads raw addresses of their result slots.

$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/panic.nu`

: ParOut [B] { i idx B val }

// `lane`, and where `guarded` what it panicked with into `why`, once.
@ __par_lane b guarded ( Locked String ) why ( @ v ) lane → v {
    ? ! guarded { ( lane ) ^ } {}
    : !v PanicInfo r ( recover lane )
    ?? r {
        T _ → {}
        F p → { ( locked_update [String] why \ inout String w → v { ? == 0 ( string_len w ) { = w ( string_clone . p msg ) } {} } ) }
    }
}

@ par_map_index [B] i n i nt ( @ B i ) f → ( Vec B ) {
    : ( Vec ? B ) slots ( vec_new [? B] )
    : ~ i k 0
    ~ < k n { ( vec_push [? B] slots @ ?B { F } ) = k + k 1 }
    : ~ i lanes ? < nt 1 1 nt
    ? > lanes n { = lanes n } {}
    ? <= lanes 1 {
        = k 0
        ~ < k n { ( vec_put [? B] slots k @ ?B { T ( f k ) } ) = k + k 1 }
    } {
        // A lane's results, and a None when it has no more.
        : ( Channel ? ( ParOut B ) ) ch ( chan_new [? ( ParOut B )] )
        : b guarded ( recover_active )
        : ( Locked String ) why ( locked_new [String] ( string_new ) )
        : ( Vec Thread ) ts ( vec_new [Thread] )
        : ~ i l 0
        ~ < l lanes {
            : i lane l
            : i stride lanes
            : ( Channel ? ( ParOut B ) ) cl ( Channel_share [? ( ParOut B )] ch )
            : ( Locked String ) lw ( Locked_share [String] why )
            : ( @ v ) body \ → v {
                ( __par_lane guarded lw \ → v {
                    : ~ i j lane
                    ~ < j n {
                        : b _s ( chan_send [? ( ParOut B )] cl @ ?( ParOut B ) { T @ ( ParOut B ) { j ( f j ) } } )
                        = j + j stride
                    }
                } )
                : b _e ( chan_send [? ( ParOut B )] cl @ ?( ParOut B ) { F } )
            }
            ?? ( thread_spawn_owned body ) {
                T t → { ( vec_push [Thread] ts t ) }
                F _ → {
                    // A spawn that fails runs the lane here.
                    ( __par_lane guarded why \ → v {
                        : ~ i j lane
                        ~ < j n { ( vec_put [? B] slots j @ ?B { T ( f j ) } ) = j + j stride }
                    } )
                }
            }
            = l + l 1
        }
        // Every index the spawned lanes own comes back exactly once, but for
        // those a panic kept back.
        : ~ i left ( vec_len [Thread] ts )
        ~ > left 0 {
            ?? ( chan_recv [? ( ParOut B )] ch ) {
                T m → {
                    ?? m {
                        T o → { ( vec_put [? B] slots . o idx @ ?B { T . o val } ) }
                        F → { = left - left 1 }
                    }
                }
                F → { = left 0 }
            }
        }
        = l 0
        ~ < l ( vec_len [Thread] ts ) { ?? ( vec_get [Thread] ts l ) { T t → { : i _j ( thread_join t ) } F _ → {} } = l + l 1 }
        : String w ( locked_take [String] why )
        ? > ( string_len w ) 0 { ( panic_with w ) } {}
    }
    // Collect the results in index order. vec_replace at k takes each
    // slot's value out in O(1), replacing it with None; vec_remove at 0
    // would shift every remaining element down, O(n²) for n results
    // (AGORA-1345 class: the same trap as a set copied per closure).
    : ( Vec B ) out ( vec_with_cap [B] n )
    = k 0
    ~ < k n {
        ?? ( vec_replace [? B] slots k @ ?B { F } ) { T s → { ?? s { T x → { ( vec_push [B] out x ) } F → {} } } F → {} }
        = k + k 1
    }
    ^ out
}
