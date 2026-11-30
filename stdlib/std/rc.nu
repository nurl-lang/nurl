// stdlib/std/rc.nu — single-threaded reference-counted heap allocation.
//
// `Rc[T]` is a shared-ownership heap slot: several handles point at one
// value of type T, and the value is dropped when the LAST handle goes —
// handles are dropped by their owners like any library handle (docs/
// MEMORY.md §7.6); `rc_free` is an early release. NOT thread-safe: the
// counts use ordinary reads and writes, and since `Send`/`Sync`
// (stdlib/core/marker.nu) an Rc reaching `thread_spawn`, `spawn` or
// `chan_send` — directly, through a field, an element, a payload or a
// closure capture — is a compile error, and so is a `Weak`, which
// upgrades to an Rc on the same counts. Cross-thread sharing is `Arc[T]`
// (stdlib/std/arc.nu).
//
// Cycles are collected. A value that, through its own contents, holds an
// Rc to itself (a graph node listing its neighbours, a closure stored in
// the value it captured) keeps its count above zero forever under plain
// counting. For a payload type whose ownership graph can close — the
// compiler decides (`mem_cyclic`) — every handle that goes without
// reaching zero files its block as a possible root, and the context's
// cycle collector (stdlib/runtime_core.c) finds and releases the
// unreachable cycles: when enough roots pile up, and when the thread, the
// fiber or the program ends (docs/MEMORY.md §7.7). An acyclic payload —
// every Rc[String], Rc[Config], a tree of Rc whose nodes hold no Rc back —
// never pays for it. A payload whose cycles can hold a `% Resource` (a
// file, a socket, a child process, a database — stdlib/core/marker.nu) is
// collected the moment a handle going leaves it unreachable: its files
// close where the last outside handle went, deterministically, at the cost
// of a walk over what is reachable from that block on every such drop.
// `Weak[T]` (rc_downgrade / weak_upgrade) is a
// non-owning handle for back-edges whose target must not be kept alive.
//
// The collector drops garbage the way counting would have: a value that
// is in no cycle after everything that holds a handle on it, so its
// destructor finds what its value holds whole. Inside a cycle it takes
// the members' values one after the other; a destructor that reads a
// member taken before it panics (`rc: the value was released by the cycle
// collector`), and a handle a destructor keeps names an empty block from
// then on (docs/MEMORY.md §7.7).
//
// API:
//
//   ( rc_new       [T] x )          → ( Rc T )    count = 1
//   ( rc_zero      [T] )            → ( Rc T )    count = 1, value zero-init
//   ( rc_get       [T] r )          → T           the shared value, lent
//   ( rc_set       [T] r x )        → v           overwrite (shared: every handle sees it)
//   ( rc_replace   [T] r x )        → T           store new, return old
//   ( rc_ptr       [T] r )          → *T          raw pointer (FFI; manual territory)
//   ( rc_clone     [T] r )          → ( Rc T )    another handle, count + 1
//   ( rc_strong    [T] r )          → i           current strong count
//   ( rc_weak      [T] r )          → i           current weak count
//   ( rc_is_unique [T] r )          → b           count == 1 (safe to mutate)
//   ( rc_free      [T] r )          → v           early release of this handle
//   ( rc_free_with [T] r look )     → v           release; the last handle lends `look` the value first
//   ( rc_downgrade [T] r )          → ( Weak T )  a non-owning handle
//   ( weak_upgrade [T] w )          → ?( Rc T )   a handle again, if the value is still alive
//   ( rc_collect )                  → v           collect this context's cycles now
//
// Layout: ( Rc T ) and ( Weak T ) are one pointer to
//   RcImpl[T] = [ i strong ][ i weak ][ i cc ][ T value ]
// `weak` counts the Weak handles plus one held by the strong handles
// together (as `Arc` does, stdlib/std/arc.nu). The value is dropped when
// the strong count reaches zero; the strong handles' share of `weak` is
// given up after that drop; and whoever takes `weak` to zero frees the
// block (once the collector no longer lists it). So a Weak the value
// itself holds on its own block - a child's pointer back to its parent -
// is released by the value's drop with the block still allocated
// (AGORA-1064). `cc` is the collector's word (colour, buffered, dead).
//
// Shared mutation: `rc_set` / `rc_replace` change what EVERY handle sees —
// there is no copy-on-write. Check `rc_is_unique` first when that matters.

& `c` @ nurl_cc_possible_root *u impl *u ops → v

& `c` @ nurl_cc_collect_now *u impl *u ops → v

& `c` @ nurl_rc_drop_value *u impl *u ops → v

& `c` @ nurl_cc_buffered *u impl → i32

& `c` @ nurl_cc_collect → v

$ `stdlib/core/mem.nu`

: RcImpl [A] {
    i count
    i weak
    i cc
    A value
}

: Rc [A] { s ctl }

// The bit of `cc` (beside the collector's, stdlib/runtime_core.c) that
// says the value is checked out (rc_take).
: i RC_TAKEN 32

// The collector's bit (NURL_CC_DEAD): the block was part of garbage — a
// cycle nothing could reach, or what hung off one — that the collector is
// releasing or has released. With RC_TAKEN it says the collector took the
// value and dropped it: the block is empty for good.
: i RC_DEAD 8

: i RC_COLLECTED 40

// The collector's colour (the low two bits of `cc`) and RC_DEAD. Whenever
// code of the program runs the colour is black (0) or purple (3, a block
// filed as a possible root): gray and white live only inside the
// collector's walks, which run none. So a block to file is one with none
// of these bits set.
: i RC_FILE_MASK 11

@ __rc_collected_panic → v {
    ( nurl_panic `rc: the value was released by the cycle collector — a destructor read a member of its own cycle that was dropped before it, or kept a handle on one (docs/MEMORY.md 7.7)` )
}

@ __rc_taken_panic i cc → v {
    ? != 0 & cc RC_DEAD { ( __rc_collected_panic ) } {}
    ( nurl_panic `rc: the value was taken (rc_take) and not restored` )
}

@ __rc_not_taken_panic → v {
    ( nurl_panic `rc_restore: the value was not taken` )
}

@ __rc_restore_dead_panic → v {
    ( nurl_panic `rc_restore: the block is part of a cycle the collector is releasing (docs/MEMORY.md 7.7)` )
}

: Weak [A] { s ctl }

// ── Constructors ────────────────────────────────────────────────────

@ rc_new [A] A x → ( Rc A ) {
    : *( RcImpl A ) impl # *( RcImpl A ) ( nurl_alloc Z ( RcImpl A ) )
    = . impl count 1
    = . impl weak 1
    = . impl cc 0
    = . impl value x
    ^ @ ( Rc A ) { # s impl }
}

@ rc_zero [A] → ( Rc A ) {
    : *( RcImpl A ) impl # *( RcImpl A ) ( nurl_zalloc Z ( RcImpl A ) )
    = . impl count 1
    = . impl weak 1
    ^ @ ( Rc A ) { # s impl }
}

// ── Inspectors ──────────────────────────────────────────────────────

@ rc_strong [A] ( Rc A ) r → i {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ^ . impl count
}

// The Weak handles (not the strong handles' own share of `weak`, which
// `r` is one holder of).
@ rc_weak [A] ( Rc A ) r → i {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ^ - . impl weak 1
}

@ rc_is_unique [A] ( Rc A ) r → b {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ^ == . impl count 1
}

// ── Access ──────────────────────────────────────────────────────────

// The shared value, lent: a binding of it borrows from the handle, and
// storing or returning it copies (docs/MEMORY.md §7.6).
@ rc_get [A] ( Rc A ) r → A {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? != 0 & . impl cc RC_TAKEN { ( __rc_taken_panic . impl cc ) } {}
    ^ . impl value
}

// Overwrite the shared value; the old one is dropped. EVERY handle sees
// the new value.
@ rc_set [A] ( Rc A ) r A x → v {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? != 0 & . impl cc RC_TAKEN { ( __rc_taken_panic . impl cc ) } {}
    = . impl value x  // drops the old value
}

// Overwrite and hand back the old value (the caller's from now on).
@ rc_replace [A] ( Rc A ) r A x → A {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? != 0 & . impl cc RC_TAKEN { ( __rc_taken_panic . impl cc ) } {}
    : A old . impl value
    ( mem_take old )
    = . impl value x
    ^ old
}

// The value, taken out of the Rc to be changed and put back with
// `rc_restore`: the check-out of state that every handle shares. Nothing
// is copied: the value moves out, and until it is restored every handle
// on it — `rc_get`, `rc_set`, `rc_replace`, `rc_take` through any of them
// — panics instead of reading a value that is not there. One never put
// back (dropped, or its owner panicked) leaves the Rc empty for good;
// nothing leaks and nothing is read that is gone.
@ rc_take [A] ( Rc A ) r → A {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? != 0 & . impl cc RC_TAKEN { ( __rc_taken_panic . impl cc ) } {}
    // (Claimed out of its slot, it leaves zero bytes there, which trace
    // as nothing; RC_TAKEN tells the last handle's drop there is no value
    // to drop — a `% Drop` type's destructor would run on them, #795.)
    : A x . impl value
    ( mem_take x )
    = . impl cc | . impl cc RC_TAKEN
    ^ x
}

// Put back a value `rc_take` took out (or any other: the Rc holds it from
// now on). Panics when the Rc's value was not taken.
@ rc_restore [A] ( Rc A ) r sink A x → v {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? == 0 & . impl cc RC_TAKEN { ( __rc_not_taken_panic ) } {}
    // (A block of a cycle the collector is releasing takes no new value:
    // the collector may be past it, and nothing would ever drop it.)
    ? ( mem_cyclic [A] ) {
        ? != 0 & . impl cc RC_DEAD { ( __rc_restore_dead_panic ) } {}
    } {}
    = . impl cc ^^ . impl cc RC_TAKEN
    // It replaces the zero bytes rc_take left: they own nothing, so they
    // are swapped out and forgotten rather than run through the value's
    // drop glue.
    : A zero ( mem_replace [A] . impl value x )
    ( mem_forget zero )
}

// A raw `*T` to the shared value's slot, for FFI that fills a struct in
// place. Writing a value through it is manual memory management: the
// slot's previous value is not dropped (docs/MEMORY.md §7.4).
@ rc_ptr [A] ( Rc A ) r → *A {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    : i base # i impl
    // The payload's offset, from the layout: 24 while A is aligned to at
    // most 8, rounded up to A's alignment above that (AGORA-1066).
    ^ # *A + base ( mem_offset_of [( RcImpl A )] value )
}

// ── Handles ─────────────────────────────────────────────────────────

// Another handle on the same value: the count goes up, nothing is copied.
@ rc_clone [A] ( Rc A ) r → ( Rc A ) {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    = . impl count + . impl count 1
    : s c . r ctl
    ^ @ ( Rc A ) { c }
}

// What dropping a handle does (its owner does it at scope exit): the
// count goes down; the last handle drops the value, and the block goes
// once no Weak is left. A handle that leaves the count above zero may
// have left a cycle behind: for a payload that can form one, the block
// is filed with the collector.
@ Rc_drop [A] sink ( Rc A ) r → v {
    // This IS the drop: `r` is not dropped again on the way out.
    ( mem_forget r )
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? == 0 # i impl { ^ } {}
    // (A handle on a block the collector is releasing counts like any
    // other: the collector holds the block itself until every value of
    // the cycle is dropped, so this never takes it to zero under that.)
    = . impl count - . impl count 1
    ? <= . impl count 0 {
        // A value that holds handles of its own is released by the runtime
        // (nurl_rc_drop_value), which keeps a long chain of releases off the
        // stack; a leaf value is dropped right here.
        ? ( mem_rc_nested [A] ) { ( nurl_rc_drop_value # s impl ( mem_cc_ops [A] ) ) ^ } {}
        // (A value checked out by rc_take and never put back is its
        // taker's: the slot holds zero bytes nobody owns, which a `% Drop`
        // type's destructor ran over a second time — agora #795. The
        // runtime asks the same of the two paths above.)
        ? == 0 & . impl cc RC_TAKEN {
            : A v . impl value
            ( mem_take v )
        } {}
        // The strong handles' share of `weak`, after the value is dropped:
        // a Weak the value held on this very block has let go by now, and
        // found the block held.
        = . impl weak - . impl weak 1
        ? == 0 . impl weak { ( nurl_free # s impl ) } {}
    } {
        // A cycle that can hold a resource (a file, a socket — `% Resource`)
        // is released the moment it becomes garbage; any other waits for
        // the collector.
        // (Not a block filed already — purple, the common case of a
        // handle cloned and dropped again — nor one the collector
        // released: the runtime would only look and return.)
        ? ( mem_cyclic [A] ) {
            ? == 0 & . impl cc RC_FILE_MASK {
                ? ( mem_resource [A] ) { ( nurl_cc_collect_now # s impl ( mem_cc_ops [A] ) ) }
                { ( nurl_cc_possible_root # s impl ( mem_cc_ops [A] ) ) }
            } {}
        } {}
    }
}

// Another owner of the same value: the count goes up, nothing is copied.
@ Rc_share [A] ( Rc A ) r → ( Rc A ) {
    ^ ( rc_clone [A] r )
}

// Early release of this handle (Rc_drop).
@ rc_free [A] sink ( Rc A ) r → v {}

// Release this handle as `rc_free` does; when it is the last one, `look`
// is lent the final value first. The hook only borrows (a closure's
// parameters always do, docs/MEMORY.md §7.5).
@ rc_free_with [A] sink ( Rc A ) r ( @ v A ) look → v {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    ? & & != 0 # i impl == . impl count 1 == 0 & . impl cc RC_TAKEN { ( look . impl value ) } {}
}

// ── Weak handles ────────────────────────────────────────────────────

// A handle that does not keep the value alive: for a back-edge (a child's
// pointer to its parent) whose target lives exactly as long as its strong
// handles say.
@ rc_downgrade [A] ( Rc A ) r → ( Weak A ) {
    : *( RcImpl A ) impl # *( RcImpl A ) . r ctl
    = . impl weak + . impl weak 1
    : s c . r ctl
    ^ @ ( Weak A ) { c }
}

// A strong handle again while the value is alive, `F` once it is gone:
// its last strong handle went, or the collector dropped it (a handle
// another value of the cycle, or a destructor, still holds on the block
// does not bring it back).
@ weak_upgrade [A] ( Weak A ) w → ?( Rc A ) {
    : *( RcImpl A ) impl # *( RcImpl A ) . w ctl
    ? | == 0 # i impl <= . impl count 0 { ^ @ ?( Rc A ) { F } } {}
    ? ( mem_cyclic [A] ) {
        ? == RC_COLLECTED & . impl cc RC_COLLECTED { ^ @ ?( Rc A ) { F } } {}
    } {}
    = . impl count + . impl count 1
    : s c . w ctl
    ^ @ ?( Rc A ) { T @ ( Rc A ) { c } }
}

@ Weak_drop [A] sink ( Weak A ) w → v {
    ( mem_forget w )
    : *( RcImpl A ) impl # *( RcImpl A ) . w ctl
    ? == 0 # i impl { ^ } {}
    // (No Weak and no strong handle is left at zero: the strong handles
    // hold one of `weak` until the value is dropped.)
    = . impl weak - . impl weak 1
    ? == 0 . impl weak {
        ? == 0 ( nurl_cc_buffered # s impl ) { ( nurl_free # s impl ) } {}
    } {}
}

@ Weak_share [A] ( Weak A ) w → ( Weak A ) {
    : *( RcImpl A ) impl # *( RcImpl A ) . w ctl
    ? != 0 # i impl { = . impl weak + . impl weak 1 } {}
    : s c . w ctl
    ^ @ ( Weak A ) { c }
}

// ── Collection ──────────────────────────────────────────────────────

// Collect this context's unreachable cycles now (it also happens on its
// own, and at the end of every thread, fiber and the program).
@ rc_collect → v {
    ( nurl_cc_collect )
}
