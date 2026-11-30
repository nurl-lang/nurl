// arc_dropped_by_one_thread_while_another_makes_a_weak_and_drops_runs_clean: AGORA-1065 guard — two threads own one `Arc`; one drops its handle while the other makes an `ArcWeak`, drops its strong handle and upgrades the Weak, 50,000 times with the drop swept across the other thread's three operations. `nurl_arc_release` decided "only owner, no Weak" on two separate loads, and the first thread freed the block under the second's Weak (ASan: heap-use-after-free or double free within a few thousand rounds; 50,000 rounds keep the probe short when every core runs another probe, as the gate has them: a round is a handshake between the two threads). The weak word now carries "a Weak was made, ever", and the two loads decide.
// map: §6.5 | B | runs-clean | - | AGORA-1065 guard: an Arc dropped by one thread while another owner makes a Weak of it, drops and upgrades
$ `stdlib/std/arc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/atomic.nu`

: Pay { i a i b }

@ spin Atomic w i n → i {
    : ~ i k 0
    : ~ i acc 0
    ~ < k n {
        = acc + acc ( atomic_load w )
        = k + k 1
    }
    ^ acc
}

@ main → i {
    : i rounds 50000
    : ( Channel ( Arc Pay ) ) ch ( chan_new [( Arc Pay )] )
    : Atomic ready ( atomic_new 0 )
    : Atomic go ( atomic_new 0 )
    : Atomic fin ( atomic_new 0 )
    : Atomic bad ( atomic_new 0 )
    ?? ( thread_spawn \ → v {
        : ~ i k 1
        : ~ b more T
        ~ more {
            ?? ( chan_recv [( Arc Pay )] ch ) {
                T mine → {
                    ( atomic_store ready k )
                    ~ != ( atomic_load go ) k {}
                    : ( ArcWeak Pay ) w ( arc_downgrade [Pay] mine )
                    ( arc_free [Pay] mine )
                    ?? ( arc_weak_upgrade [Pay] w ) {
                        T again → { ? != . ( arc_get [Pay] again ) a 11 { ( atomic_add bad 1 ) } {} }
                        F → {}
                    }
                    ( atomic_store fin k )
                    = k + k 1
                }
                F → { = more F }
            }
        }
    } ) {
        T t → {
            : ~ i k 1
            ~ <= k rounds {
                : ( Arc Pay ) a ( arc_new [Pay] @ Pay { 11 22 } )
                : b sent ( chan_send [( Arc Pay )] ch ( arc_clone [Pay] a ) )
                ~ != ( atomic_load ready ) k {}
                ( atomic_store go k )
                : i z ( spin ready % k 48 )
                ( arc_free [Pay] a )
                ~ != ( atomic_load fin ) k {}
                = k + k 1
            }
            ( chan_close [( Arc Pay )] ch )
            ( thread_join t )
        }
        // (no worker, no race run: not a clean result)
        F _ → { ( atomic_store bad 1 ) }
    }
    ^ ( atomic_load bad )
}
