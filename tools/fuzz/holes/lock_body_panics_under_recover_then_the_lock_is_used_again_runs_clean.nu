// lock_body_panics_under_recover_then_the_lock_is_used_again_runs_clean: the code a Locked / Mutex / RwLocked / Pool runs under its lock or its reservation — locked_with, locked_update, locked_apply, locked_await, locked_set's destructor, mutex_with, rw_update, a pool's make — panics under `recover`; then the same value is used again on this thread and from a second thread.
// Guard for AGORA-1085: the lock a locked_* operation or mutex_with holds is a journaled record (LkHold, MutexHold) whose drop lets it go on the unwind as at the end — for a value that can hold no handle whose copies are one state, as every value here (for one that can, a panic before the operation's crossing check keeps the lock held: a share left outside would race the next thread); a pool's place reserved for make is one too (PoolSlot). Before, the unwind left the lock held — the next locked_* on this thread aborted ("already holds the Locked"), another thread waited for ever — and a make that panicked kept its place, the pool's capacity one smaller for good.
// main c3c4505: accepted; `probe check failed:` (a panic on the next use, caught) for locked_*; a second thread waiting for ever (UNCHECKED: still running) for mutex_with; pool_get_ms answering timeout.
// map: §6.5 | A3 | runs-clean | - | AGORA-1085 guard: a lock's body that panics under recover lets the lock go; a pool's make that panics gives its place back
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/pool.nu`
$ `stdlib/core/box.nu`

: Bomb { i armed }

@ Bomb_drop sink Bomb b → v { ? == . b armed 1 { ( panic `destructor panics` ) } {} }

@ fail s what → v { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) }

// After a panic under the lock: this thread can take it again, and so can another.
@ locked_again ( Locked i ) l s what i want → v {
    : !v PanicInfo r ( recover \ → v {
        ? != ( locked_get [i] l ) want { ( fail what ) } {}
    } )
    ?? r { T _ → {} F _ → { ( fail what ) } }
    : ( Locked i ) l2 ( Locked_share [i] l )
    : !Thread ThreadErr th ( thread_spawn_owned \ → v { ( locked_update [i] l2 \ inout i x → v { = x + x 100 } ) } )
    ?? th { T t → { ( thread_join t ) } F _ → { ( fail what ) } }
    ? != ( locked_get [i] l ) + want 100 { ( fail what ) } {}
}

@ main → i {
    : ( Locked i ) a ( locked_new [i] 1 )
    : !v PanicInfo r1 ( recover \ → v { ( locked_with [i] a \ i x → v { ( panic `with` ) } ) } )
    ( locked_again a `locked_with` 1 )

    : ( Locked i ) b ( locked_new [i] 1 )
    : !v PanicInfo r2 ( recover \ → v { ( locked_update [i] b \ inout i x → v { = x 2 ( panic `update` ) } ) } )
    // (the store before the panic stays: each store is whole)
    ( locked_again b `locked_update` 2 )

    : ( Locked i ) c ( locked_new [i] 1 )
    : !v PanicInfo r3 ( recover \ → v { : i got ( locked_apply [i i] c \ inout i x → i { ( panic `apply` ) ^ x } ) } )
    ( locked_again c `locked_apply` 1 )

    : ( Locked i ) d ( locked_new [i] 1 )
    : !v PanicInfo r4 ( recover \ → v { : i got ( locked_await [i i] d \ inout i x → ?i { ( panic `await` ) ^ @ ?i { T x } } ) } )
    ( locked_again d `locked_await` 1 )

    : ( Locked Bomb ) e ( locked_new [Bomb] @ Bomb { 1 } )
    : !v PanicInfo r5 ( recover \ → v { ( locked_set [Bomb] e @ Bomb { 0 } ) } )
    : !v PanicInfo r5b ( recover \ → v { ( locked_set [Bomb] e @ Bomb { 0 } ) } )
    ?? r5b { T _ → {} F _ → { ( fail `locked_set` ) } }

    : Mutex m ( mutex_new )
    : !v PanicInfo r6 ( recover \ → v { ( mutex_with m \ → v { ( panic `mutex` ) } ) } )
    : Mutex m2 ( Mutex_share m )
    : !Thread ThreadErr th ( thread_spawn_owned \ → v { ( mutex_with m2 \ → v {} ) } )
    ?? th { T t → { ( thread_join t ) } F _ → { ( fail `mutex_with` ) } }

    : ( RwLocked i ) w ( rw_new [i] 1 )
    : !v PanicInfo r7 ( recover \ → v { ( rw_update [i] w \ inout i x → v { ( panic `rw` ) } ) } )
    ? != ( rw_get [i] w ) 1 { ( fail `rw_update` ) } {}

    // a pool of one: a make that panics must give its place back
    : ( Box i ) n ( box_new [i] 0 )
    : ( Pool i s ) p ( pool_new [i s] \ → !i s {
        ( box_set [i] n + ( box_get [i] n ) 1 )
        ? == ( box_get [i] n ) 1 { ( panic `make` ) } {}
        ^ @ !i s { T 7 }
    } \ i x → b { ^ T } @ PoolCfg { 0 1 200 0 } `timeout` `closed` )
    : !v PanicInfo r8 ( recover \ → v { : !( Pooled i s ) s g ( pool_get [i s] p ) } )
    : !( Pooled i s ) s g2 ( pool_get_ms [i s] p 200 )
    ?? g2 { T gg → { ? != ( pooled_get [i s] gg ) 7 { ( fail `pool make` ) } {} } F _ → { ( fail `pool make: the place was kept` ) } }
    ( nurl_println `every lock was let go` )
    ^ 0
}
