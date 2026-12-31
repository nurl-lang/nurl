// stdlib/std/atomic.nu — a 64-bit integer every thread may change at once.
//
// A counter that threads share and change — the next transaction id, a
// log sequence number, a pin count, a stop flag — is neither an `Arc`
// (whose payload is frozen once made, docs/MEMORY.md §6.5) nor worth a
// `Locked` (a mutex round trip for one add). An `Atomic` is a shared handle
// over one word that is only ever read and written with atomic
// instructions, so safe code on any number of threads changes it without
// a lock and without a data race. Every copy of the handle is the same
// word; the last one releases it.
//
//   ( atomic_new x )                 → Atomic   a word holding x
//   ( atomic_load a )                → i
//   ( atomic_store a x )             → v
//   ( atomic_add a d )               → i        fetch-add: the value BEFORE
//   ( atomic_sub a d )               → i        fetch-sub: the value BEFORE
//   ( atomic_swap a x )              → i        the value it replaced
//   ( atomic_cas a expect desired )  → b        stored `desired` iff the
//                                               value was `expect`
//   ( atomic_max a x )               → i        raise to at least x; the
//                                               value BEFORE
//
// Many of them, side by side in one block of 8 bytes each (an `Atomic` takes a
// block of its own), and just as `Sync`:
//   ( atomics_new n )                → Atomics  n words, each 0
//   ( atomics_len a )                → i
//   ( atomics_load a k )             → i        word k; one that `a` has not
//   ( atomics_store a k x )          → v        panics, in all three
//   ( atomics_add a k d )            → i        the value BEFORE
//
// Every operation is sequentially consistent: what one thread wrote before
// an operation is visible to a thread that sees its result. The word lives
// in a counted block (stdlib/core/rcbox.nu), so capture the handle in the
// closures a thread runs, store it in a struct or an `Arc`'s payload, or
// send it through a channel: every copy reaches the same word.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/vec.nu`

& `c` @ nurl_atomic_i64_load in *u p → i

& `c` @ nurl_atomic_i64_store sync *u p i v → v

// …which only lets go what was written before it: the end of a spin lock.
& `c` @ nurl_atomic_i64_store_release sync *u p i v → v

& `c` @ nurl_atomic_i64_fetch_add sync *u p i d → i

& `c` @ nurl_atomic_i64_swap sync *u p i v → i

& `c` @ nurl_atomic_i64_cas sync *u p i expect i desired → i

& `c` @ nurl_atomic_i64_fetch_max sync *u p i v → i

// The word: the block's value, reached only through the calls below.
: AtomicCell { i v }

: Atomic { ( Shared AtomicCell ) ctl }

// SAFETY: the word is read and changed with atomic instructions only, once
// atomic_new has written it into a block nobody else knows. Not derived: the
// word lies behind an address.
% Sync Atomic {}

@ Atomic_share Atomic a → Atomic { ^ @ Atomic { ( shared_clone [AtomicCell] . a ctl ) } }

@ Atomic_drop sink Atomic a → v {}

@ atomic_new i x → Atomic { ^ @ Atomic { ( shared_new [AtomicCell] @ AtomicCell { x } ) } }

// The word's address: the cell is the block's whole value.
@ __atomic_word Atomic a → *u { ^ # *u ( shared_ptr [AtomicCell] . a ctl ) }

@ atomic_load Atomic a → i { ^ ( nurl_atomic_i64_load ( __atomic_word a ) ) }

@ atomic_store Atomic a i x → v { ( nurl_atomic_i64_store ( __atomic_word a ) x ) }

@ atomic_add Atomic a i d → i { ^ ( nurl_atomic_i64_fetch_add ( __atomic_word a ) d ) }

@ atomic_sub Atomic a i d → i { ^ ( nurl_atomic_i64_fetch_add ( __atomic_word a ) - 0 d ) }

@ atomic_swap Atomic a i x → i { ^ ( nurl_atomic_i64_swap ( __atomic_word a ) x ) }

@ atomic_cas Atomic a i expect i desired → b {
    ^ == ( nurl_atomic_i64_cas ( __atomic_word a ) expect desired ) expect
}

@ atomic_max Atomic a i x → i { ^ ( nurl_atomic_i64_fetch_max ( __atomic_word a ) x ) }

// ── many words ─────────────────────────────────────────────────────────

// (The Vec keeps its length, so its words stay where they are.)
: AtomicWords { ( Vec i ) words }

: Atomics { ( Shared AtomicWords ) ctl }

// SAFETY: the Vec is made in atomics_new and neither handed out nor resized;
// its words are read and changed with atomic instructions only. Not derived:
// they lie behind an address.
% Sync Atomics {}

@ Atomics_share Atomics a → Atomics { ^ @ Atomics { ( shared_clone [AtomicWords] . a ctl ) } }

@ Atomics_drop sink Atomics a → v {}

@ atomics_new i n → Atomics {
    : ( Vec i ) words ( vec_new [i] )
    : b _r ( vec_resize_zeroed [i] words n )
    ^ @ Atomics { ( shared_new [AtomicWords] @ AtomicWords { words } ) }
}

@ atomics_len Atomics a → i { ^ ( vec_len [i] . ( shared_ptr [AtomicWords] . a ctl ) words ) }

inline @ __atomics_word Atomics a i k → *u {
    : ( Vec i ) words . ( shared_ptr [AtomicWords] . a ctl ) words
    ? || < k 0 >= k ( vec_len [i] words ) { ( nurl_panic `atomics: no such word` ) } {}
    ^ # *u + # i ( vec_data [i] words ) * k 8
}

@ atomics_load Atomics a i k → i { ^ ( nurl_atomic_i64_load ( __atomics_word a k ) ) }

@ atomics_store Atomics a i k i x → v { ( nurl_atomic_i64_store ( __atomics_word a k ) x ) }

@ atomics_add Atomics a i k i d → i { ^ ( nurl_atomic_i64_fetch_add ( __atomics_word a k ) d ) }
