// stdlib/std/pool.nu — a bounded pool of reusable resources.
//
// Database connections, sessions with a remote service, anything that is
// expensive to make and is used by one caller at a time: a Pool makes
// them on demand with a factory closure, lends each to one caller at a
// time, and takes it back when the caller lets go.
//
//   ( pool_new [A E] make check cfg timeout_err closed_err )  → ( Pool A E )
//   ( pool_new_tended [A E] make check probe cfg care timeout_err closed_err )  → ( Pool A E )
//                                        …that looks after what lies idle, and what is old
//   ( pool_get [A E] p )                 → !( Pooled A E ) E   wait up to cfg's wait_ms
//   ( pool_get_ms [A E] p i ms )         → !( Pooled A E ) E   …up to ms (< 0: no bound)
//   ( pooled_get [A E] g )               → A    the resource, lent while g lives
//   ( pool_discard [A E] g )             → v    drop it instead of returning it
//   ( pool_fill [A E] p )                → !v E make resources up to cfg's min
//   ( pool_evict_idle [A E] p )          → i    drop the ones idle too long; how many
//   ( pool_close [A E] p )               → v    no more checkouts; idle ones dropped
//   ( pool_drain [A E] p i ms )          → b    …and wait up to ms for the lent ones (< 0: no bound)
//   ( pool_live / pool_idle / pool_waiting [A E] p ) → i   counts (a snapshot)
//
//   make   ( @ !A E )   a fresh resource, or the error pool_get hands back
//   check  ( @ b A )    run on each resource coming back: F discards it (a
//                       connection that saw an I/O error, one left inside a
//                       transaction). Keep it cheap — it runs on every return
//   cfg    PoolCfg { min max wait_ms idle_ms }
//            min      kept on eviction, and what pool_fill makes up front
//            max      the most resources alive at once (lent + idle + being made)
//            wait_ms  how long pool_get waits when all max are lent; < 0 for
//                     ever, 0 not at all
//            idle_ms  a resource idle longer than this is dropped (kept down
//                     to min); <= 0 keeps them
//   probe  ( @ b A )    run on a resource that lay idle for longer than
//                       probe_ms before it is lent again, by the caller that
//                       gets it: F drops it, and the next one is tried or a new
//                       one made. It may do I/O (a ping), and has to bound it
//                       itself: the caller's wait does not
//   care   PoolCare { probe_ms age_ms }
//            probe_ms  see probe; < 0 never
//            age_ms    a resource older than this is dropped when it comes back
//                      or before it is lent; up to an eighth earlier, so that
//                      those made together do not go together. <= 0 keeps them
//   timeout_err / closed_err   the values of E pool_get reports for "waited
//                       wait_ms and nothing came back" and "the pool is
//                       closed", so a pool speaks its resource's own error
//                       type (psql's pg_pool reports PgErr, its factory's
//                       connect error included). PoolErr below is an E for
//                       pools that have none.
//
// A checkout is a GUARD: `Pooled A E` holds the resource and one owner of
// the pool, and its drop gives the resource back — at the end of the
// caller's scope, when the struct holding it goes, or in the unwind of a
// panic (docs/MEMORY.md §7.2). Nothing is returned by hand, and a resource
// cannot be returned twice. `pool_discard` is the one other way out: the
// caller saw the resource fail and it is dropped, which frees its place
// for a new one.
//
// Waiting is context-aware, as a Channel's is: on a fiber, pool_get parks
// the fiber (the worker runs other fibers meanwhile) with the runtime's
// timed park, which a returning resource and the deadline race for
// safely (nurl_fiber_park_io_with_mutex_ms); on a plain thread it waits on
// the pool's condvar with a bounded cond_wait_ms. Fibers and threads may
// share one pool. Waiters are served first come, first served, fibers
// before threads.
//
// The factory, the check and a resource's drop run with no lock held —
// they may do I/O (a connection's drop sends its goodbye) — so a slow
// connect does not stall the callers returning resources. A place for a
// resource being made is reserved first, so `max` holds however many
// callers make one at once.
//
// The pool is a shared handle: capture it in the threads and fibers that
// use it, store it, send it. Every copy is the same pool, and the last
// one drops the idle resources. A resource travels from whichever thread
// returned it to whichever one takes it next, so A must be Send; the
// handle is Sync because everything in it is reached under its mutex.
// `make`, `check` and `probe` run on whichever threads need them, several at
// once, so what they capture and change must be Sync (an Atomic, a Locked),
// and so must an E, which every caller that waits in vain gets a copy of.
//
//   : ( Pool Conn ConnErr ) pool ( pool_new [Conn ConnErr]
//       \ → !Conn ConnErr { ^ ( conn_open `db.example` ) }
//       \ Conn c → b { ^ ( conn_ok c ) }
//       @ PoolCfg { 1 16 5000 60000 } # ConnErr ConnTimeout # ConnErr ConnClosed )
//   ?? ( pool_get [Conn ConnErr] pool ) {
//       T g → { ( conn_send ( pooled_get [Conn ConnErr] g ) `PING` ) }  // returned here
//       F e → { … }
//   }

$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/async_ffi.nu`
$ `stdlib/std/time.nu`

// An error type for a pool whose resources have none of their own.
: | PoolErr {
    PoolTimeout  // waited wait_ms and no resource came back
    PoolClosed  // pool_close ran
    PoolCreate  // the factory failed
}

@ pool_err_name PoolErr e → s {
    ^ ?? e {
        PoolTimeout → `PoolTimeout`
        PoolClosed → `PoolClosed`
        PoolCreate → `PoolCreate`
    }
}

: PoolCfg {
    i min
    i max
    i wait_ms
    i idle_ms
}

: PoolCare {
    i probe_ms
    i age_ms
}

// Fibers in line, the oldest first, each known by its ticket. They stand in the
// order of their tickets, so one that gives up finds its place by halving.
: PoolLine {
    ( Vec i ) tickets
    ( Vec i ) places  // the fiber of each ticket; 0: it gave up
    i head  // the first place not served yet
    i next  // the next ticket
    i n  // how many wait
}

// Join the line: the ticket.
@ _pool_line_join inout PoolLine l i fiber → i {
    : i ticket . l next
    = . l next + ticket 1
    ( vec_push [i] . l tickets ticket )
    ( vec_push [i] . l places fiber )
    = . l n + . l n 1
    ^ ticket
}

// Leave the line, if nobody has taken the place yet.
@ _pool_line_leave inout PoolLine l i ticket → v {
    : ~ i lo . l head
    : ~ i hi ( vec_len [i] . l tickets )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( vec_at [i] . l tickets mid ) ticket { = lo + mid 1 } { = hi mid }
    }
    ? || >= lo ( vec_len [i] . l tickets ) != ( vec_at [i] . l tickets lo ) ticket { ^ } {}
    ? == ( vec_at [i] . l places lo ) 0 { ^ } {}
    ( vec_set [i] . l places lo 0 )
    = . l n - . l n 1
    ( __pool_line_trim l )
}

// Take the places nobody stands in any more out of the line, once they are
// more than those somebody stands in. So each is looked at a few times at most,
// and the line is as long as what waits, not as what ever waited.
@ __pool_line_trim inout PoolLine l → v {
    ? <= ( vec_len [i] . l places ) + 8 * 2 . l n { ^ } {}
    : ( Vec i ) tickets ( vec_with_cap [i] . l n )
    : ( Vec i ) places ( vec_with_cap [i] . l n )
    : ~ i k . l head
    ~ < k ( vec_len [i] . l places ) {
        : i fiber ( vec_at [i] . l places k )
        ? != fiber 0 { ( vec_push [i] tickets ( vec_at [i] . l tickets k ) ) ( vec_push [i] places fiber ) } {}
        = k + k 1
    }
    = . l tickets tickets
    = . l places places
    = . l head 0
}

// Take the oldest fiber out of the line, 0 when nobody waits.
@ _pool_line_next inout PoolLine l → i {
    : ~ i fiber 0
    ~ && == fiber 0 < . l head ( vec_len [i] . l places ) {
        = fiber ( vec_at [i] . l places . l head )
        = . l head + . l head 1
    }
    ? == fiber 0 { ^ 0 } {}
    = . l n - . l n 1
    ( __pool_line_trim l )
    ^ fiber
}

: PoolImpl [A E] {
    Mutex m
    Cond c  // threads waiting for a resource
    ( Vec A ) idle  // a stack: the most recently returned on top
    ( Vec i ) since  // when each idle one came back (monotonic ms)
    ( Vec i ) dies  // when each idle one is too old (monotonic ms); 0: never
    i made  // how many there have been
    i live  // made and not yet gone: lent + idle + being made + being dropped
    i dying  // those of them that are being dropped, or will be
    PoolCfg cfg
    // (Threads call these at once, unlocked. They stand in Arcs, which take no
    // closure that holds or changes what two threads may not share.)
    ( Arc ( @ !A E ) ) make
    ( Arc ( @ b A ) ) check
    ( Arc ( @ b A ) ) probe
    PoolCare care
    E timeout_err
    E closed_err
    PoolLine fibers  // parked fibers waiting
    i threads  // threads in cond_wait_ms
    b closed
}

: Pool [A E] { ( Shared ( PoolImpl A E ) ) ctl }

// SAFETY: what changes (`idle` to `dies`, the counts, the line, `closed`) is
// read and written under `m`; the rest stays as made. A resource goes to one
// thread at a time, A being Send; the closures and the two errors are used
// by several at once, which the Arcs and `E : Sync` ask for. Not derived: the
// state lies behind an address.
% Sync Pool {}

// A checked-out resource: one owner of the pool and the resource. Its
// drop returns `val` to the pool (pool_discard drops it instead).
: Pooled [A E] {
    ( Shared ( PoolImpl A E ) ) ctl
    A val
    i dies
    b unsure  // being looked at: a drop now does not give it back
}

@ Pool_share [A E] ( Pool A E ) p → ( Pool A E ) {
    ^ @ ( Pool A E ) { ( shared_clone [( PoolImpl A E )] . p ctl ) }
}

@ Pool_drop [A E] sink ( Pool A E ) p → v {}

@ __pool_now → i { ^ / ( monotonic_ns ) 1000000 }

// `n` places counted in `live` that this frame answers for: the one reserved
// while the caller's `make` runs, unlocked, or those of resources that are being
// dropped. The record is a binding of the frame, so a `make` or a drop that
// panics under a `recover` finds it in the journal, and its drop gives the places
// back and wakes as many waiters. Once a resource is made, the place is the
// resource's and the record is forgotten (AGORA-1085: the place was kept for
// good, and the pool's capacity shrank by one at every such panic).
: PoolSlot [A E] { * ( PoolImpl A E ) p i n b dying }

@ PoolSlot_drop [A E] sink ( PoolSlot A E ) s → v {
    : *( PoolImpl A E ) p . s p
    ( mutex_lock . p m )
    = . p live - . p live . s n
    ? . s dying { = . p dying - . p dying . s n } {}
    : ~ i k 0
    ~ < k . s n { ( __pool_wake_one [A E] p ) = k + k 1 }
    ( mutex_unlock . p m )
}

// Drop resources that left the pool, no lock held (it may do I/O). Their places
// are free once they are gone, not before: `live` counts what exists.
@ __pool_bury [A E] * ( PoolImpl A E ) p ( Vec A ) dead → v {
    ? == ( vec_len [A] dead ) 0 { ^ } {}
    : ~ ( PoolSlot A E ) places @ ( PoolSlot A E ) { p ( vec_len [A] dead ) T }
    ( vec_clear [A] dead )
}

// A resource comes to rest on top of the idle stack. Lock held.
@ __pool_push_idle [A E] * ( PoolImpl A E ) p sink A x i dies → v {
    ( vec_push [A] . p idle x )
    ( vec_push [i] . p dies dies )
    ( vec_push [i] . p since ( __pool_now ) )
}

// When the `nth` resource, made now, is too old.
@ __pool_dies [A E] * ( PoolImpl A E ) p i nth → i {
    : i age . . p care age_ms
    ? <= age 0 { ^ 0 } {}
    : i k % nth 8
    ^ - + ( __pool_now ) age / * / age 8 k 8
}

@ pool_new [A : Send E : Send : Sync] ( @ !A E ) make ( @ b A ) check PoolCfg cfg E timeout_err E closed_err → ( Pool A E ) {
    ^ ( pool_new_tended [A E] make check \ A x → b { ^ T } cfg @ PoolCare { -1 0 } timeout_err closed_err )
}

@ pool_new_tended [A : Send E : Send : Sync] ( @ !A E ) make ( @ b A ) check ( @ b A ) probe PoolCfg cfg PoolCare care E timeout_err E closed_err → ( Pool A E ) {
    : ~ PoolCfg k cfg
    ? < . k max 1 { = . k max 1 } {}
    ? < . k min 0 { = . k min 0 } {}
    ? > . k min . k max { = . k min . k max } {}
    ^ @ ( Pool A E ) { ( shared_new [( PoolImpl A E )] @ ( PoolImpl A E ) {
            ( mutex_new )
            ( cond_new )
            ( vec_new [A] )
            ( vec_new [i] )
            ( vec_new [i] )
            0
            0
            0
            k
            ( arc_new [( @ !A E )] make )
            ( arc_new [( @ b A )] check )
            ( arc_new [( @ b A )] probe )
            care
            timeout_err
            closed_err
            @ PoolLine { ( vec_new [i] ) ( vec_new [i] ) 0 0 0 }
            0
            F
        } ) }
}

// Wake the oldest waiter, if any: a resource came back, or a place for a
// new one opened. A fiber whose deadline beat the wake is already on its
// way back to look for itself, so nothing is lost. Lock held.
@ __pool_wake_one [A E] * ( PoolImpl A E ) p → v {
    : i fiber ( _pool_line_next . p fibers )
    ? != fiber 0 { : i _w ( nurl_fiber_wake fiber ) ^ } {}
    ? > . p threads 0 { ( cond_signal . p c ) } {}
}

// Take the slots idle longer than idle_ms out of the stack — the oldest
// are at the bottom — keeping `live` at min or more. They go into `dead`
// for the caller to drop once the lock is let go. Lock held.
@ __pool_take_expired [A E] * ( PoolImpl A E ) p i now ( Vec A ) dead → v {
    : i ttl . . p cfg idle_ms
    ? <= ttl 0 { ^ } {}
    ~ & > ( vec_len [A] . p idle ) 0 > - . p live . p dying . . p cfg min {
        ? <= - now ( vec_at [i] . p since 0 ) ttl { break } {}
        ( __pool_take_out [A E] p 0 dead )
    }
}

// The idle resource at `k` goes to `dead`. Lock held.
@ __pool_take_out [A E] * ( PoolImpl A E ) p i k ( Vec A ) dead → v {
    : ?i _t ( vec_remove [i] . p since k )
    : ?i _d ( vec_remove [i] . p dies k )
    ?? ( vec_remove [A] . p idle k ) {
        T x → { ( vec_push [A] dead x ) = . p dying + . p dying 1 }
        F → {}
    }
}

// The idle ones that are too old go to `dead`, however few are left. Lock held.
@ __pool_take_old [A E] * ( PoolImpl A E ) p i now ( Vec A ) dead → v {
    ? <= . . p care age_ms 0 { ^ } {}
    : ~ i k 0
    ~ < k ( vec_len [A] . p idle ) {
        ? >= now ( vec_at [i] . p dies k ) { ( __pool_take_out [A E] p k dead ) } { = k + k 1 }
    }
}

// Wait until something happens to the pool, `left` milliseconds at most (< 0:
// no bound). Lock held, before and after.
@ __pool_wait [A E] * ( PoolImpl A E ) p i left → v {
    : i fcur ( nurl_fiber_current )
    : ~ b parked F
    ? != fcur 0 {
        : i ticket ( _pool_line_join . p fibers fcur )
        : i rc ( nurl_fiber_park_io_with_mutex_ms # i ( mutex_raw . p m ) -1 0 left )
        ? >= rc 0 {
            = parked T
            ( mutex_lock . p m )
            // (Timed out: still in line.)
            ( _pool_line_leave . p fibers ticket )
        } {
            // No fiber backend after all: the mutex is still held.
            ( _pool_line_leave . p fibers ticket )
        }
    } {}
    ? ! parked {
        = . p threads + . p threads 1
        : b _sig ( cond_wait_ms . p c . p m left )
        = . p threads - . p threads 1
    } {}
}

@ pool_get [A E] ( Pool A E ) pool → !( Pooled A E ) E {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    ^ ( pool_get_ms [A E] pool . . p cfg wait_ms )
}

// Check a resource out, waiting at most `ms` milliseconds (< 0: no
// bound, 0: no wait) for one to come back when all `max` are lent.
@ pool_get_ms [A E] ( Pool A E ) pool i ms → !( Pooled A E ) E {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    : i start ( __pool_now )
    : i deadline ? < ms 0 -1 + start ms
    : ( Vec A ) dead ( vec_new [A] )
    ( mutex_lock . p m )
    ~ T {
        ? . p closed {
            ( mutex_unlock . p m )
            ^ @ !( Pooled A E ) E { F ( mem_dup . p closed_err ) }
        } {}
        : i now ( __pool_now )
        ( __pool_take_expired [A E] p now dead )
        ( __pool_take_old [A E] p now dead )
        ? > ( vec_len [A] dead ) 0 {
            ( mutex_unlock . p m )
            ( __pool_bury [A E] p dead )
            ( mutex_lock . p m )
            continue
        } {}
        ?? ( vec_pop [A] . p idle ) {
            T x → {
                : i since ?? ( vec_pop [i] . p since ) { T t → t F → now }
                : i dies ?? ( vec_pop [i] . p dies ) { T t → t F → 0 }
                ( mutex_unlock . p m )
                : ~ ( Pooled A E ) g @ ( Pooled A E ) { ( shared_clone [( PoolImpl A E )] . pool ctl ) x dies F }
                : i asleep . . p care probe_ms
                ? | < asleep 0 <= - now since asleep { ^ @ !( Pooled A E ) E { T g } } {}
                // It lay there for long: look at it first. (A checkout by
                // now, so a probe that panics gives its place back, and the
                // resource, of which nothing is known, is dropped.)
                = . g unsure T
                : ( @ b A ) look . # *( ArcImpl ( @ b A ) ) . . p probe ctl value
                ? & ( look . g val ) | == dies 0 < ( __pool_now ) dies { = . g unsure F ^ @ !( Pooled A E ) E { T g } } {}
                ( pool_discard [A E] g )
                ( mutex_lock . p m )
                continue
            }
            F → {}
        }
        ? < . p live . . p cfg max {
            // Reserve the place, then make the resource unlocked.
            = . p live + . p live 1
            = . p made + . p made 1
            : i nth . p made
            ( mutex_unlock . p m )
            : ~ ( PoolSlot A E ) slot @ ( PoolSlot A E ) { p 1 F }
            : ( @ !A E ) mk . # *( ArcImpl ( @ !A E ) ) . . p make ctl value
            ?? ( mk ) {
                T x → {
                    ( mem_forget slot )
                    ^ @ !( Pooled A E ) E { T @ ( Pooled A E ) { ( shared_clone [( PoolImpl A E )] . pool ctl ) x ( __pool_dies [A E] p nth ) F } }
                }
                // (the place goes back with slot's drop)
                F e → { ^ @ !( Pooled A E ) E { F e } }
            }
        } {}
        // All `max` are lent: wait for one to come back.
        ? & >= deadline 0 >= now deadline {
            ( mutex_unlock . p m )
            ^ @ !( Pooled A E ) E { F ( mem_dup . p timeout_err ) }
        } {}
        : i left ? < deadline 0 -1 - deadline now
        ( __pool_wait [A E] p left )
    }
}

// The resource, lent for as long as the guard lives.
@ pooled_get [A E] ( Pooled A E ) g → A { ^ . g val }

// The guard's drop: the resource goes back, unless the check refuses it
// or the pool closed — then it is dropped here, unlocked, and its place
// freed for a new one.
@ Pooled_drop [A E] sink ( Pooled A E ) g → v {
    // This IS the drop: the guard's two owned fields are taken over here.
    ( mem_forget g )
    : ( Shared ( PoolImpl A E ) ) sh . g ctl
    ( mem_take sh )
    : A x . g val
    ( mem_take x )
    ( __pool_return [A E] sh x . g dies . g unsure )
}

// Drop the resource instead of returning it (the caller saw it fail);
// its place is free for a new one.
@ pool_discard [A E] sink ( Pooled A E ) g → v {
    ( mem_forget g )
    : ( Shared ( PoolImpl A E ) ) sh . g ctl
    ( mem_take sh )
    : A x . g val
    ( mem_take x )
    ( __pool_return [A E] sh x . g dies T )
}

// A resource coming back: onto the idle stack, or — discarded, refused by
// the check, too old, or the pool closed — dropped at the end, with no lock held
// (its drop may do I/O), its place freed. The pool owner `sh` goes last.
@ __pool_return [A E] sink ( Shared ( PoolImpl A E ) ) sh sink A x i dies b gone → v {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] sh )
    // (Its place, should a check or the drop panic; bound before the resource,
    // so that it goes back after it.)
    : ~ ( PoolSlot A E ) place @ ( PoolSlot A E ) { p 1 F }
    : A back x
    // The next thread to check it out gets it: a handle in it whose copies
    // are one state may have no owner left with this one (docs/MEMORY.md
    // §6.5) — a copy the borrower kept of what pooled_get lent.
    ( mem_send_check [A] back `pool return` )
    : ~ b keep ! gone
    ? keep {
        : ( @ b A ) ck . # *( ArcImpl ( @ b A ) ) . . p check ctl value
        = keep ( ck back )
    } {}
    ( mutex_lock . p m )
    ? & & keep ! . p closed | == dies 0 < ( __pool_now ) dies {
        ( __pool_push_idle [A E] p back dies )
        ( __pool_wake_one [A E] p )
        ( mutex_unlock . p m )
        ( mem_forget place )
    } {
        = . p dying + . p dying 1
        = . place dying T
        ( mutex_unlock . p m )
        { : A last back }
    }
}

// Make resources until `min` are alive (a warm start). The first
// factory error is handed back; what was made by then stays. Resources that
// are being dropped hold their places under `max`: it does not wait for them.
@ pool_fill [A E] ( Pool A E ) pool → !v E {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    ~ T {
        ( mutex_lock . p m )
        ? | | . p closed >= - . p live . p dying . . p cfg min >= . p live . . p cfg max {
            ( mutex_unlock . p m )
            ^ @ !v E { T 0 }
        } {}
        = . p live + . p live 1
        = . p made + . p made 1
        : i nth . p made
        ( mutex_unlock . p m )
        : ~ ( PoolSlot A E ) slot @ ( PoolSlot A E ) { p 1 F }
        : ( @ !A E ) mk . # *( ArcImpl ( @ !A E ) ) . . p make ctl value
        ?? ( mk ) {
            T x → {
                ( mem_send_check [A] x `pool_fill` )
                ( mutex_lock . p m )
                ? . p closed {
                    // (closed meanwhile: dropped here, then its place)
                    ( mutex_unlock . p m )
                    { : A last x }
                    ^ @ !v E { T 0 }
                } {}
                ( __pool_push_idle [A E] p x ( __pool_dies [A E] p nth ) )
                ( __pool_wake_one [A E] p )
                ( mutex_unlock . p m )
                ( mem_forget slot )
            }
            // (the place goes back with slot's drop)
            F e → { ^ @ !v E { F e } }
        }
    }
    ^ @ !v E { T 0 }
}

// Drop the resources idle longer than idle_ms (down to min alive), and the
// ones too old, and say how many went. A checkout and a return do this too; a pool that
// sits unused needs a caller — a maintenance fiber, say — to do it.
@ pool_evict_idle [A E] ( Pool A E ) pool → i {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    : ( Vec A ) dead ( vec_new [A] )
    ( mutex_lock . p m )
    ( __pool_take_expired [A E] p ( __pool_now ) dead )
    ( __pool_take_old [A E] p ( __pool_now ) dead )
    ( mutex_unlock . p m )
    : i n ( vec_len [A] dead )
    ( __pool_bury [A E] p dead )
    ^ n
}

// No more checkouts: every waiter is woken and gets closed_err, the idle
// resources are dropped now, and the lent ones when they come back.
@ pool_close [A E] ( Pool A E ) pool → v {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    : ~ ( Vec A ) dead ( vec_new [A] )
    ( mutex_lock . p m )
    = . p closed T
    ~ > ( vec_len [A] . p idle ) 0 {
        ?? ( vec_pop [A] . p idle ) {
            T x → { ( vec_push [A] dead x ) = . p dying + . p dying 1 }
            F → {}
        }
    }
    ( vec_clear [i] . p since )
    ( vec_clear [i] . p dies )
    ~ > . . p fibers n 0 { ( __pool_wake_one [A E] p ) }
    ( cond_broadcast . p c )
    ( mutex_unlock . p m )
    ( __pool_bury [A E] p dead )
}

// Close the pool and wait until every lent resource has come back and is
// dropped: T when none is left. The idle ones are dropped first, here, as
// pool_close does it: a drop cannot be left half done, so one that blocks holds
// up the caller. What is left of `ms` milliseconds then (< 0: no bound) is the
// most it waits for the lent ones. What
// a program does before it ends, so that work under way is finished. A caller
// that holds a checkout itself waits for its own.
@ pool_drain [A E] ( Pool A E ) pool i ms → b {
    : i deadline ? < ms 0 -1 + ( __pool_now ) ms
    ( pool_close [A E] pool )
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    ( mutex_lock . p m )
    ~ > . p live 0 {
        : i now ( __pool_now )
        ? & >= deadline 0 >= now deadline { break } {}
        ( __pool_wait [A E] p ? < deadline 0 -1 - deadline now )
    }
    : b done == . p live 0
    // (Somebody else may wait for the same.)
    ( __pool_wake_one [A E] p )
    ( mutex_unlock . p m )
    ^ done
}

// Resources alive: lent, idle and being made.
@ pool_live [A E] ( Pool A E ) pool → i {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    ( mutex_lock . p m )
    : i n . p live
    ( mutex_unlock . p m )
    ^ n
}

@ pool_idle [A E] ( Pool A E ) pool → i {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    ( mutex_lock . p m )
    : i n ( vec_len [A] . p idle )
    ( mutex_unlock . p m )
    ^ n
}

// Callers waiting for a resource, fibers and threads.
@ pool_waiting [A E] ( Pool A E ) pool → i {
    : *( PoolImpl A E ) p ( shared_ptr [( PoolImpl A E )] . pool ctl )
    ( mutex_lock . p m )
    : i n + . . p fibers n . p threads
    ( mutex_unlock . p m )
    ^ n
}
