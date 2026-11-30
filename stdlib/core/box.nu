// stdlib/core/box.nu — owned, single-T, heap-stable allocation.
//
// `Box[T]` is the most basic building block of NURL's heap allocator
// surface: an opaque 8-byte handle wrapping a heap allocation that
// holds exactly one value of type `T`. Used wherever a struct must
// have a *stable address* — passable by value through closures, FFI
// parameters, channels, or thread spawns — without copying the value
// every time the handle moves.
//
// Conceptually the same role `Box<T>` plays in Rust: a box has one owner,
// which drops it — payload first, then the storage — at scope exit, like a
// Vec (docs/MEMORY.md §7.6). `box_free` releases early.
//
// API:
//
//   ( box_new  [T] x )            → ( Box T )    heap-allocate, store x
//   ( box_zero [T] )              → ( Box T )    heap-allocate, zero-init
//   ( box_get  [T] b )            → T            the payload, borrowed
//   ( box_set  [T] b x )          → v            overwrite payload (old dropped)
//   ( box_replace [T] b x )       → T            store new, return old (owned)
//   ( box_ptr  [T] b )            → *T           borrowed raw pointer (FFI)
//   ( box_into [T] b )            → T            consume the box, keep the payload
//   ( box_clone [T] b )           → ( Box T )    a box owning a copy of the payload
//   ( box_clone_with [T] b f )    → ( Box T )    copy via f : (@ T T)
//   ( box_free [T] b )            → v            early release (payload + storage)
//   ( box_free_with [T] b drop )  → v            drop : (@ v T) owns the payload
//   ( box_is_null [T] b )         → b            T iff allocation failed
//
// Memory model:
//
//   * `Box[T]` is a single-pointer handle. The 8-byte handle is the
//     value passed around; the actual T storage lives in a dedicated
//     `nurl_alloc(Z T)` block whose address the handle holds.
//   * Copying a `Box[T]` by value — assigning it to a new binding,
//     passing it to a function — duplicates the handle, not the
//     storage. Both handles see the same heap slot, like `Channel` /
//     `String` / `Arena`. Mutate through either; both observe the
//     change. The binding that owns the box drops it; the others borrow.
//   * `box_ptr b` returns a raw `*T` borrowed from the box's slot.
//     The pointer is valid until `box_free` (which deallocates) or
//     `box_set` (which overwrites the slot but keeps the address).
//     Never `nurl_free` a pointer from `box_ptr`; the Box owns it.
//   * `box_into b` is the only operation that consumes a Box: it
//     copies the T out by value, frees the slot, and renders the
//     handle dead. Any prior `box_ptr` borrow is now dangling.
//
// Payload ownership: `box_get` hands back the payload BORROWED — stored
// into an owner it is copied, like a vec_get element; `box_into` moves it
// out.
//
// Why a *single*-T heap slot when arena/vec already exist:
//
//   * Arena gives a *bump-allocated, lifetime-tied-to-the-arena* region;
//     pointers become invalid on `arena_reset`. Box gives a *dedicated,
//     independently-freeable* slot with a lifetime tied only to the
//     handle's owner. Different use case.
//   * Vec[T] of length 1 gives 24 bytes of overhead (data + len + cap)
//     for what should be 8 (just the pointer). Vec also forbids holding
//     a stable `*T` across pushes (realloc), while Box guarantees the
//     address never moves until `box_free`.
//   * Heap-stable structs (DoS state, libcurl session, sqlite prepared-
//     statement view) need a stable address but no growth. Box is
//     the precise primitive — what PURIFY Phase 6/8/11/12 was missing.
//
// Lifecycle pattern:
//
//   : ( Box DosState ) s ( box_new @ DosState { 0 0 0 ( map_new ) m } )
//   ( do_work s )                     // s is a single handle, address stable
//   // dropped (DosState's table with it) when `s` goes out of scope

$ `stdlib/core/mem.nu`

: Box [T] { s ptr }

// ── Constructors ────────────────────────────────────────────────────

// Allocate sizeof(T) bytes, store `x` at offset 0, return a Box[T]
// handle. Returns a box with a NULL ptr on allocation failure (zero
// bytes asked, or malloc returned NULL) — callers can detect via
// `box_is_null`.
@ box_new [T] T x → ( Box T ) {
    : *T p ( alloc [T] 1 )
    ? != 0 # i p { = . p 0 x } {}
    ^ @ ( Box T ) { # s p }
}

// Allocate sizeof(T) bytes, zero-initialised. Suitable for T whose
// zero pattern is meaningful (pointer fields = null, integer = 0,
// boolean = F).
@ box_zero [T] → ( Box T ) {
    : *T p ( zalloc [T] 1 )
    ^ @ ( Box T ) { # s p }
}

// A box that holds nothing yet (box_is_null): a placeholder in a slot that
// fills later — dropping it releases nothing. Only box_is_null and the
// drop may be asked of it.
@ box_null [T] → ( Box T ) {
    ^ @ ( Box T ) { # s 0 }
}

// ── Inspectors ──────────────────────────────────────────────────────

@ box_is_null [T] ( Box T ) b → b {
    ^ == 0 # i . b ptr
}

// ── Access ──────────────────────────────────────────────────────────

// Load the payload by value. SEE TRAP in the file header for owned T.
@ box_get [T] ( Box T ) b → T {
    : *T p # *T . b ptr
    ^ . p 0
}

// Overwrite the payload in place; the old value is dropped. Use
// `box_replace` when the old value still matters.
@ box_set [T] ( Box T ) b T x → v {
    : *T p # *T . b ptr
    : T old . p 0
    ( mem_take old )
    = . p 0 x
}

// Store `x`, return the old payload, which the caller now owns.
@ box_replace [T] ( Box T ) b T x → T {
    : *T p # *T . b ptr
    : T old . p 0
    ( mem_take old )
    = . p 0 x
    ^ old
}

// Borrowed raw pointer into the box's slot. Valid until `box_free` /
// `box_into`. FFI-friendly: pass `( box_ptr b )` directly to libc
// functions expecting `T *`.
@ box_ptr [T] ( Box T ) b → *T {
    ^ # *T . b ptr
}

// ── Consumers ───────────────────────────────────────────────────────

// Move the payload OUT of the box; free the box's storage; return T.
// The handle `b` is dead afterwards — do not call any other box_* on
// it. This is the only owner-respecting way to extract owned T.
@ box_into [T] sink ( Box T ) b → T {
    // The payload leaves; only the storage is released.
    ( mem_forget b )
    : *T p # *T . b ptr
    : T v . p 0
    ( mem_take v )
    ( nurl_free # s p )
    ^ v
}

// ── Cloning ─────────────────────────────────────────────────────────

// A box of its own holding a copy of the payload (a String deep, an
// integer as is).
@ box_clone [T] ( Box T ) b → ( Box T ) {
    ^ ( Box_clone [T] b )
}

// What dropping a box does (its owner does it at scope exit — docs/
// MEMORY.md §7.6): the payload, then the storage.
@ Box_drop [T] sink ( Box T ) b → v {
    // This IS the drop: `b` is not dropped again on the way out.
    ( mem_forget b )
    : *T p # *T . b ptr
    ? != 0 # i p {
        : T v . p 0
        ( mem_take v )
        ( nurl_free # s p )
    } {}
}

// What the reference-count cycle collector sees in a box (docs/MEMORY.md
// §7.7): the payload's handles.
@ Box_trace [T] ( Box T ) b s vis → v {
    : *T p # *T . b ptr
    ? != 0 # i p { ( mem_trace [T] . p 0 vis ) } {}
}

// The thread crossing's check (docs/MEMORY.md §6.5): the payload.
@ Box_sendck [T] ( Box T ) b s what → v {
    : *T p # *T . b ptr
    ? != 0 # i p { ( mem_send_check [T] . p 0 what ) } {}
}

@ Box_clone [T] ( Box T ) b → ( Box T ) {
    : *T src # *T . b ptr
    ? == 0 # i src { ^ @ ( Box T ) { # s 0 } } {}
    // The copy first, an owned binding: a copy may run a library handle's
    // own `_clone`, which may panic under a `recover`, and then nothing has
    // been allocated for it yet (AGORA-1083; the block was allocated first,
    // and a panic left it to nobody).
    : T v . src 0
    : T c ( mem_dup v )
    : *T p ( alloc [T] 1 )
    ? != 0 # i p { = . p 0 c } {}
    ^ @ ( Box T ) { # s p }
}

// Deep clone: caller supplies `f : (@ T T)` that returns an
// independently-owned copy of its argument. Use for owned-T payloads.
//   ( box_clone_with [String] sb \ x → x { ( string_clone x ) } )
@ box_clone_with [T] ( Box T ) b ( @ T T ) f → ( Box T ) {
    : *T src # *T . b ptr
    ? == 0 # i src { ^ @ ( Box T ) { # s 0 } } {}
    : T orig . src 0
    : T copy ( f orig )
    ^ ( box_new [T] copy )
}

// ── Lifecycle ───────────────────────────────────────────────────────

// Release the box's storage. The handle is dead afterwards. Idempotent
// against a NULL-pointer box (e.g. `box_zero` over a zero-sized type
// where alloc returned NULL); not idempotent over an already-freed
// non-NULL box — calling twice is undefined behaviour (double-free),
// matching `vec_free` / `nurl_free`.
@ box_free [T] sink ( Box T ) b → v { ( Box_drop [T] b ) }

// Early release with a last look: `drop` is lent the payload, then `b`
// goes as `box_free` releases it (the payload with it). The hook only
// borrows — see vec_free_with.
@ box_free_with [T] sink ( Box T ) b ( @ v T ) drop → v {
    : *T p # *T . b ptr
    ? != 0 # i p { ( drop . p 0 ) } {}
}
