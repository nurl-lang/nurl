// stdlib/std/front.nu — a buffer one thread fills from the front while
// others read the part that is finished.
//
// A stage of a pipeline often makes a large result in order — a decoded
// picture row by row, a decompressed block, a rendered frame — and the
// next stage could start on the finished part long before the whole is
// done. `Locked` and `RwLocked` give the whole value to one side at a
// time, and an `Arc` is frozen from the start, so neither lets a writer
// and its readers work on one buffer at once. A front does. It is split
// by a mark: what is before the mark is published, read-only and seen by
// everyone; what is behind it is the writer's alone.
//
//   ( front_new [A] data units per )   → ( FrontWriter A )  takes `data`
//   ( front_new_in [A] pool data units per )                … back to `pool`
//                                                           when all let go
//   ( front_rest [A] w k )             → ( Slice A )  lane k from the mark
//                                                     on, to write
//   ( front_publish [A] w units )      → v            the mark moves on
//   ( front_reader [A] w )             → ( Front A )  a handle that reads
//
//   ( front_wait [A] f units )         → b   sleep until that many units are
//                                            published; F when the writer
//                                            went before it published them
//   ( front_ready [A] f )              → i   units published now
//   ( front_units [A] f )              → i   units in all
//   ( front_view [A] f )               → ( FrontView A )  what is published
//                                                     now
//   ( front_lane [A] v k )             → ( Slice A )  lane k of a view,
//                                                     read-only
//
// A front has one or more LANES, runs of elements that advance together:
// a picture's three planes, a table's columns. `per` holds how many
// elements of each lane one unit is, and `data` holds the lanes one after
// another, `units` times `per` each. One mark serves them all, so a unit is
// visible in every lane or in none.
//
// Why no element is ever written and read at once: the writer's view of a
// lane starts at the mark, a reader's ends at it, and the mark only moves
// forward. `front_publish` ends every view `front_rest` gave out before; a
// `FrontView` keeps the length it had when it was taken, and it is
// `% Frozen` (stdlib/core/marker.nu), so nothing changes an element through
// it. The mark is stored after the elements before it and loaded before
// they are read, both sequentially consistent.
//
// A `Front` is a handle: copy it, capture it, send it. The buffer goes with
// the last handle of either kind; made with front_new_in it goes back to
// its pool instead, and front_pool_take hands it out again.

$ `stdlib/core/marker.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`

// ── A pool of buffers ───────────────────────────────────────────────

// Buffers whose fronts are gone, at most `keep` of them. Every copy of a
// pool is the same pool.
: FrontPool [A] { ( Locked ( Vec ( Vec A ) ) ) free i keep }

@ front_pool [A] i keep → ( FrontPool A ) {
    ^ @ ( FrontPool A ) { ( locked_new [( Vec ( Vec A ) )] ( vec_new [( Vec A )] ) ) keep }
}

// A buffer of exactly `n` elements some front let go of, with what that
// front left in it; F when there is none. A buffer of another size met on
// the way is released: a pool whose users changed size holds only the new.
// That happens after the pool is back in its lock, so a destructor of an
// element that panics leaves no one waiting for it.
@ front_pool_take [A] ( FrontPool A ) p i n → ?( Vec A ) {
    : ( Vec ( Vec A ) ) other ( vec_new [( Vec A )] )
    : ~ ? ( Vec A ) got @ ?( Vec A ) { F }
    : ~ ( Vec ( Vec A ) ) free ( locked_take [( Vec ( Vec A ) )] . p free )
    : ~ b more T
    ~ more {
        ?? ( vec_pop [( Vec A )] free ) {
            T v → { ? == n ( vec_len [A] v ) { = got @ ?( Vec A ) { T v } = more F } { ( vec_push [( Vec A )] other v ) } }
            F → { = more F }
        }
    }
    ( locked_restore [( Vec ( Vec A ) )] . p free free )
    ^ got
}

@ __front_pool_give [A] ( FrontPool A ) p sink ( Vec A ) v → v {
    : ~ ( Vec ( Vec A ) ) free ( locked_take [( Vec ( Vec A ) )] . p free )
    ? < ( vec_len [( Vec A )] free ) . p keep { ( vec_push [( Vec A )] free v ) } {}
    ( locked_restore [( Vec ( Vec A ) )] . p free free )
}

// ── The buffer ──────────────────────────────────────────────────────

: FrontImpl [A] {
    Atomic mark  // units published
    Atomic asleep  // readers in front_wait's slow path
    Atomic gone  // 1: the writer let go before it published everything
    Mutex lock
    Cond moved
    i units
    ( Vec i ) at  // lane k's first element
    ( Vec i ) per  // elements of lane k in one unit
    ( Vec A ) data
    ( FrontPool A ) home  // where `data` goes with the last handle
}

// The one writer. It has no copy; it may move to another thread.
: FrontWriter [A] { ( Shared ( FrontImpl A ) ) ctl }

// Any number of readers, on any thread.
: Front [A] { ( Shared ( FrontImpl A ) ) ctl }

// SAFETY: the words that change are Atomics, and the one writer changes only
// elements behind `mark`; readers are lent those before it, and only read them (a
// FrontView is Frozen). The rest stays as made; front_new asks that A be Send and
// Sync. Not derived: the elements lie behind an address.
% Sync Front {}

// One reader's window on the published part, as long as it was when it was
// taken. It holds the front, so what it lends outlives every other handle.
: FrontView [A] { ( Shared ( FrontImpl A ) ) ctl i mark }

// What it lends is read by others at the same time.
% Frozen FrontView {}

@ Front_share [A] ( Front A ) f → ( Front A ) { ^ @ ( Front A ) { ( shared_clone [( FrontImpl A )] . f ctl ) } }

// One handle fewer; the last one hands the buffer to its pool and frees the
// rest. Written out, as Locked_drop is, because the block's own drop would
// free the buffer. The pool is reached with no lock of the front's held.
@ __front_let_go [A] i b → v {
    ? != 0 ( nurl_rc_release # *u b ) {
        : *( RcBox ( FrontImpl A ) ) box # *( RcBox ( FrontImpl A ) ) b
        : *( FrontImpl A ) p ( rcbox_ptr [( FrontImpl A )] b )
        : ( Vec A ) data . p data
        ( mem_take data )
        = . p data ( vec_new [A] )
        ( __front_pool_give [A] . p home data )
        : ( FrontImpl A ) rest . box value
        ( mem_take rest )
        ( nurl_free # s b )
    } {}
}

@ Front_drop [A] sink ( Front A ) f → v {
    ( mem_forget f )
    ( __front_let_go [A] ( shared_addr [( FrontImpl A )] . f ctl ) )
}

@ __front_wake [A] * ( FrontImpl A ) p → v {
    ? > ( atomic_load . p asleep ) 0 {
        ( mutex_lock . p lock )
        ( cond_broadcast . p moved )
        ( mutex_unlock . p lock )
    } {}
}

@ FrontView_drop [A] sink ( FrontView A ) v → v {
    ( mem_forget v )
    ( __front_let_go [A] ( shared_addr [( FrontImpl A )] . v ctl ) )
}

// A writer that goes early must not leave its readers asleep.
@ FrontWriter_drop [A] sink ( FrontWriter A ) w → v {
    : *( FrontImpl A ) p ( shared_ptr [( FrontImpl A )] . w ctl )
    ? < ( atomic_load . p mark ) . p units {
        ( atomic_store . p gone 1 )
        ( __front_wake [A] p )
    } {}
    ( mem_forget w )
    ( __front_let_go [A] ( shared_addr [( FrontImpl A )] . w ctl ) )
}

@ __front_make [A] sink ( Vec A ) data i units ( Vec i ) per ( FrontPool A ) home → ( FrontWriter A ) {
    : i lanes ( vec_len [i] per )
    : ( Vec i ) at ( vec_with_cap [i] lanes )
    : ( Vec i ) own ( vec_with_cap [i] lanes )
    ? < units 0 { ( nurl_panic `front_new: a negative number of units` ) } {}
    : ~ i sum 0
    : ~ i k 0
    ~ < k lanes {
        : i one ( vec_at [i] per k )
        ? < one 0 { ( nurl_panic `front_new: a lane of negative width` ) } {}
        ( vec_push [i] at sum )
        ( vec_push [i] own one )
        = sum ( alloc_count_add sum ( alloc_size one units ) )
        = k + k 1
    }
    ? != sum ( vec_len [A] data ) { ( nurl_panic `front_new: the buffer is not units times the lanes' widths` ) } {}
    ^ @ ( FrontWriter A ) { ( shared_new [( FrontImpl A )] @ ( FrontImpl A ) {
            ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( mutex_new ) ( cond_new )
            units at own data home
        } ) }
}

// A front over `data`, nothing of it published. Several threads will read
// its elements at once, so A must be Send and Sync.
@ front_new [A : Send : Sync] sink ( Vec A ) data i units ( Vec i ) per → ( FrontWriter A ) {
    ^ ( __front_make [A] data units per ( front_pool [A] 0 ) )
}

// The same, `data` going back to `pool` with the front's last handle.
@ front_new_in [A : Send : Sync] ( FrontPool A ) pool sink ( Vec A ) data i units ( Vec i ) per → ( FrontWriter A ) {
    ^ ( __front_make [A] data units per pool )
}

// The buffer, lent, and where lane `k` starts in it and how long `units`
// units of it are. front_rest and front_lane are built from these three and
// touch no raw pointer themselves: the borrow checker then follows the view
// they hand out to the handle it is of, so a view of the writer ends at the
// next front_publish and one out of a FrontView stays frozen.
@ __front_wdata [A] ( FrontWriter A ) w → ( Vec A ) { ^ . ( shared_ptr [( FrontImpl A )] . w ctl ) data }

@ __front_vdata [A] ( FrontView A ) v → ( Vec A ) { ^ . ( shared_ptr [( FrontImpl A )] . v ctl ) data }

@ __front_at [A] ( Shared ( FrontImpl A ) ) ctl i k → i { ^ ( vec_at [i] . ( shared_ptr [( FrontImpl A )] ctl ) at k ) }

@ __front_size [A] ( Shared ( FrontImpl A ) ) ctl i k i units → i { ^ * units ( vec_at [i] . ( shared_ptr [( FrontImpl A )] ctl ) per k ) }

@ __front_mark [A] ( Shared ( FrontImpl A ) ) ctl → i { ^ ( atomic_load . ( shared_ptr [( FrontImpl A )] ctl ) mark ) }

@ __front_total [A] ( Shared ( FrontImpl A ) ) ctl → i { ^ . ( shared_ptr [( FrontImpl A )] ctl ) units }

// ── The writer ──────────────────────────────────────────────────────

// Lane `k` from the mark to its end, to read and write. Element 0 is the
// first one not published. The view ends at the next front_publish.
@ front_rest [A] ( FrontWriter A ) w i k → ( Slice A ) {
    : i now ( __front_mark [A] . w ctl )
    : i from + ( __front_at [A] . w ctl k ) ( __front_size [A] . w ctl k now )
    ^ ( slice_window [A] ( slice_from_vec [A] ( __front_wdata [A] w ) ) from ( __front_size [A] . w ctl k - ( __front_total [A] . w ctl ) now ) )
}

// The next `n` units are finished: every reader may see them, and the
// writer may not change them any more. Panics past the end.
@ front_publish [A] inout ( FrontWriter A ) w i n → v {
    : *( FrontImpl A ) p ( shared_ptr [( FrontImpl A )] . w ctl )
    : i now ( atomic_load . p mark )
    ? | < n 0 > n - . p units now { ( nurl_panic `front_publish: more units than are left` ) } {}
    ( atomic_store . p mark + now n )
    ( __front_wake [A] p )
    // The writer's handle is given anew, so that the borrow checker ends
    // every view front_rest lent out of the old one: they reach into what
    // is published now.
    = . w ctl ( shared_clone [( FrontImpl A )] . w ctl )
}

@ front_reader [A] ( FrontWriter A ) w → ( Front A ) { ^ @ ( Front A ) { ( shared_clone [( FrontImpl A )] . w ctl ) } }

// ── The readers ─────────────────────────────────────────────────────

@ front_units [A] ( Front A ) f → i { ^ . ( shared_ptr [( FrontImpl A )] . f ctl ) units }

@ front_ready [A] ( Front A ) f → i { ^ ( atomic_load . ( shared_ptr [( FrontImpl A )] . f ctl ) mark ) }

// Until `units` units are published, or the writer is gone. The reader
// counts itself asleep before it looks at the mark again and the writer
// looks at the count after it moved the mark, both sequentially
// consistent: one of the two sees the other, so no wake-up is lost.
@ front_wait [A] ( Front A ) f i units → b {
    : *( FrontImpl A ) p ( shared_ptr [( FrontImpl A )] . f ctl )
    ? >= ( atomic_load . p mark ) units { ^ T } {}
    ? > units . p units { ( nurl_panic `front_wait: more units than the front has` ) } {}
    ( mutex_lock . p lock )
    : i _a ( atomic_add . p asleep 1 )
    ~ & < ( atomic_load . p mark ) units == 0 ( atomic_load . p gone ) { ( cond_wait . p moved . p lock ) }
    : i _b ( atomic_sub . p asleep 1 )
    ( mutex_unlock . p lock )
    ^ >= ( atomic_load . p mark ) units
}

// What is published now, to read. Take another to see more.
@ front_view [A] ( Front A ) f → ( FrontView A ) {
    ^ @ ( FrontView A ) { ( shared_clone [( FrontImpl A )] . f ctl ) ( __front_mark [A] . f ctl ) }
}

// The units the view covers.
@ front_seen [A] ( FrontView A ) v → i { ^ . v mark }

// Lane `k` from its first element to the view's mark, read-only.
@ front_lane [A] ( FrontView A ) v i k → ( Slice A ) {
    ^ ( slice_window [A] ( slice_from_vec [A] ( __front_vdata [A] v ) ) ( __front_at [A] . v ctl k ) ( __front_size [A] . v ctl k . v mark ) )
}
