// stdlib/core/vec.nu — owned growable Vec[A]
//
// Vec[A] is an opaque generic handle around a heap-allocated control
// block {data, len, cap}. The handle is passed by value; all mutations
// go through the heap pointer, so the caller's handle stays valid
// across pushes (even when the buffer is reallocated). Aliasing
// behaviour mirrors String — two Vec handles pointing at the same
// buffer see each other's mutations.
//
// The type parameter A is *phantom* — the control block layout does
// not depend on A, only element size (`Z A`) does. Mixing Vec[i] and
// Vec[s] through type coercion is undefined at runtime; the compiler
// keeps them distinct by mangling `%Vec__i64` vs `%Vec__str`.
//
// Control block layout (3 × i64 = 24 bytes, accessed via nurl_vctl_get/_set):
//   word 0: data pointer (ptrtoint'd to i64; 0 when no buffer allocated)
//   word 1: len
//   word 2: cap
//
// Ownership:
//   vec_new / vec_with_cap → an owned Vec, dropped with its elements by
//   its owner at scope exit (docs/MEMORY.md §7.6). `vec_free` releases it
//   early; `vec_free_with` lends each element to a closure first.
//
// The type-var name is `A` (not `T`) because the boolean literal `T`
// collides with whole-identifier substitution at monomorphisation time.
//
// API:
//   ( vec_new [A] )                → ( Vec A )   empty, no alloc
//   ( vec_with_cap [A] n )         → ( Vec A )   room for exactly n (≥ 4)
//   ( vec_borrow_raw [A] p n )     → ( Vec A )   BORROWED view of p[0..n):
//                                                reads see the caller's
//                                                buffer, the first growth
//                                                detaches into an owned
//                                                copy (copy-on-write), and
//                                                vec_free releases only the
//                                                handle — never p. Caller
//                                                keeps p alive and stable
//                                                for as long as the view
//                                                is read. Element writes
//                                                (vec_set/swap/…) before a
//                                                detach go THROUGH to p.
//   ( vec_borrow_into [A] v p n )  → v          re-point an EXISTING handle
//                                                (e.g. a struct field) at
//                                                p[0..n) as a view, freeing
//                                                what it owned
//   ( vec_zeroed [A] n )           → ( Vec A )   n zero-filled elements,
//                                                len == n, one calloc
//   ( vec_unstash [A] kind n )     → ( Vec A )   an empty Vec from the
//                                                per-thread stash `kind`,
//                                                with the buffer it had;
//                                                vec_with_cap n on a miss
//   ( vec_stash [A] kind v max )   → v          drop v's elements and park
//                                                it, buffer and all, for
//                                                the next vec_unstash of
//                                                `kind` (see "Recycling")
//   ( vec_len [A] v )              → i          current length
//   ( vec_cap [A] v )              → i          current capacity
//   ( vec_is_empty [A] v )         → b          len == 0
//   ( vec_data [A] v )             → *A         borrowed raw pointer
//   ( vec_get [A] v i )            → ? A        None if idx out of range
//   ( vec_set [A] v i x )          → b          drops the old element; F if idx out of range
//   ( vec_push [A] v x )           → v          grows buffer if needed
//   ( vec_pop [A] v )              → ? A        None if empty
//   ( vec_insert [A] v idx x )     → b          F if idx out of range; idx == len → push
//   ( vec_remove [A] v idx )       → ? A        None if idx out of range
//   ( vec_clear [A] v )            → v          drops the elements, len=0, keeps cap
//   ( vec_truncate [A] v n )       → b          keep the first n, drop the rest
//   ( vec_set_len [A] v n )        → b          commit raw-pointer writes
//                                                up to index n; F when n
//                                                is negative or > current
//                                                cap (no-op then). Used
//                                                by FFI bridges that fill
//                                                a Vec via vec_data + the
//                                                runtime (TCP, file IO,
//                                                Vec[u]-backed crypto).
//   ( vec_swap [A] v i j )         → b          swaps two slots
//   ( vec_retain [A] v keep )      → v          keep : (@ b A) — drop the
//                                                rest, in place, once every
//                                                element is judged
//   ( vec_put_back [A] v i x )     → v          x, read out of slot i and
//                                                updated, goes back
//   ( vec_reverse [A] v )          → v          in-place reverse
//   ( vec_reserve [A] v n )        → v          ensure cap ≥ len + n
//   ( vec_resize_zeroed [A] v n )  → b          set len to exactly n;
//                                                a longer n zero-fills the
//                                                new tail in one memset
//   ( vec_shrink_to_fit [A] v )    → v          release unused capacity
//   ( vec_extend [A] dst src )     → v          copies of src's elements onto
//                                                dst (deep for owned elements)
//   ( vec_append [A] dst src )     → v          MOVE every element of src onto
//                                                dst; src is consumed (any A)
//   ( vec_split_off_packed [A] v at ) → ( Vec A ) MOVE [at, len) into a Vec
//                                                of exactly that count, its
//                                                buffer in its handle's
//                                                allocation (A aligned to at
//                                                most 8: a compile error
//                                                otherwise)
//   ( vec_with_cap_packed [A] n )  → ( Vec A )   empty, room for n in the
//                                                handle's own allocation
//                                                (as above)
//
//   Equality (closure-based, mirrors HashMap eq_fn convention):
//   ( vec_contains [A] v target eq_fn ) → b     eq_fn : (@ b A A)
//   ( vec_index_of [A] v target eq_fn ) → ? i   first index or None
//   ( vec_eq [A] a b eq_fn )            → b     element-wise equal lengths + eq_fn
//   ( vec_free [A] v )             → v          release buffer; call once
//   ( vec_free_with [A] v drop )   → v          drop : (@ v A) — call drop
//                                                per element in [0..len)
//                                                before releasing buffer.
//                                                Use for Vec[String] etc.
//
//   Higher-order (element-preserving — caller still owns the Vec):
//   ( vec_each [A] v f )           → v          f : (@ v A)
//   ( vec_fold [A B] v init f )    → B          f : (@ B B A)
//
//   Higher-order (allocate a new Vec — same single-owner caveats apply
//   to element types: bitwise-copy is safe for i/f/b/raw-s/slice, NOT
//   for owned String/Vec/HashMap; for those build manually):
//   ( vec_map [A B] v f )          → ( Vec B )  f : (@ B A)
//   ( vec_filter [A] v pred )      → ( Vec A )  pred : (@ b A); trivial
//   ( vec_filter_with [A] v pred clone ) → ( Vec A )  owned-safe filter —
//                                                clone : (@ A A) clones
//                                                every kept element
//
//   Higher-order (search — no allocation):
//   ( vec_find [A] v pred )        → ? A        first match or None
//   ( vec_any  [A] v pred )        → b          short-circuit
//   ( vec_all  [A] v pred )        → b          short-circuit on first F
//
//   Clone (mirrors the vec_free / vec_free_with split):
//   ( vec_clone [A] v )            → ( Vec A )  a copy owning copies of the
//                                                elements (deep for String,
//                                                Vec, owning structs)
//   ( vec_clone_with [A] v clone ) → ( Vec A )  copy via clone : (@ A A)

: Vec [A] { s ctl }

// ── Internal helpers ────────────────────────────────────────────────

@ __vec_data_raw s ctl → s {
    ^ # s ( nurl_vctl_get ctl 0 )
}

@ __vec_len_raw s ctl → i {
    ^ ( nurl_vctl_get ctl 1 )
}

@ __vec_cap_raw s ctl → i {
    ^ ( nurl_vctl_get ctl 2 )
}

// A borrowed view (vec_borrow_raw) keeps cap == -1: the buffer is not
// ours to grow, shrink or free. Every path that would touch the
// allocation checks this first; readers never need to.
@ __vec_is_borrowed s ctl → b {
    ^ < ( __vec_cap_raw ctl ) 0
}

// ── Allocation sizes ────────────────────────────────────────────────
// Every size the library allocates for a caller's count is checked: a
// count whose byte size cannot be represented panics before anything is
// allocated — a size that wrapped would hand back a tiny buffer that the
// count then writes past. The checks sit on growth paths only.
//
//   ( alloc_size size n )              →  i   n * size, or the panic
//   ( alloc_count_add a b )            →  i   a + b, or the panic
//   ( alloc_grow_cap cap need )        →  i   doubled from cap until need fits
//   ( alloc_grow_pow2 cap need first ) →  i   …a power of two, from `first`

// Never return: defined ahead of their callers (the noreturn registry).
@ __alloc_size_panic i size i n → v {
    ( nurl_eprint `allocation too large: ` ) ( nurl_eprint_int n )
    ( nurl_eprint ` items of ` ) ( nurl_eprint_int size )
    ( nurl_eprintln ` bytes cannot be represented` )
    ( nurl_panic `allocation size overflow` )
}

@ __alloc_count_panic i a i b → v {
    ( nurl_eprint `allocation too large: ` ) ( nurl_eprint_int a )
    ( nurl_eprint ` + ` ) ( nurl_eprint_int b )
    ( nurl_eprintln ` items cannot be represented` )
    ( nurl_panic `allocation size overflow` )
}

// The byte size of `n` items of `size` bytes each, or the panic: a
// negative count, or a product past what a size can hold.
inline @ alloc_size i size i n → i {
    // (Both under 2^31: the product fits — no division on the common path.)
    ? & & >= n 0 < n 2147483648 < size 2147483648 { ^ * size n } {}
    ? | < n 0 & > size 0 > n / 9223372036854775807 size { ( __alloc_size_panic size n ) } {}
    ^ * size n
}

// `a + b` for two counts (a length and what is added to it), or the panic.
inline @ alloc_count_add i a i b → i {
    ? | | < a 0 < b 0 > a - 9223372036854775807 b { ( __alloc_count_panic a b ) } {}
    ^ + a b
}

// The capacity a growing buffer doubles to from `cap` (4 when empty)
// until it holds `need` — `need` itself where doubling would overflow.
inline @ alloc_grow_cap i cap i need → i {
    : ~ i c ? > cap 0 cap 4
    // (Up to 2^62 every doubling below `need` fits: one test, not one per
    // doubling.)
    ? > need 4611686018427387904 { ^ ? > c need c need } {}
    ~ < c need { = c * c 2 }
    ^ c
}

// …a power of two from `first` (a hash table's), or the panic when `need`
// is past the largest one.
inline @ alloc_grow_pow2 i cap i need i first → i {
    ? > need 4611686018427387904 { ( __alloc_size_panic 1 need ) } {}
    : ~ i c ? > cap 0 cap first
    ~ < c need { = c * c 2 }
    ^ c
}

// The capacity a growth to `need` elements moves the buffer to: doubled
// from cap (from 4 for a view's detach, to at least its length), or 0
// when the buffer already holds them. With `exact`, a FIRST buffer is
// `need` itself (at least 4): a count the caller chose — `vec_with_cap
// n`, a first `vec_reserve` — names the size it wants, where a copy or an
// append is likely to be appended to again and keeps the doubling's room.
// Rounded up to a power of two, a table of 18 944 limbs took 32 768.
inline @ __vec_grow_cap s ctl i need i exact → i {
    : i cap ( __vec_cap_raw ctl )
    ? < cap 0 {
        : i len ( __vec_len_raw ctl )
        ^ ( alloc_grow_cap 4 ? > len need len need )
    } {}
    ? < cap need {
        ? & != exact 0 == cap 0 { ^ ? > need 4 need 4 } {}
        ^ ( alloc_grow_cap cap need )
    } {}
    ^ 0
}

// The buffer behind `ctl` moved to one of `bytes` bytes that holds
// `new_cap` elements of `z` bytes each. Inlined into both growths, so each stays one
// out-of-line body that its callers call on their slow path only.
// - A borrowed view (cap < 0) DETACHES: the live elements are copied into
//   a fresh owned buffer and the source is left untouched. From here on
//   this is an ordinary owned Vec.
// - The packed-string layout (string_from_bytes_packed: the data sits in
//   the control block's own allocation, at ctl+24) is copied out the same
//   way: realloc() would walk into the middle of another malloc block.
//   The next free of this Vec then frees both blocks (the packed-aware
//   vec_free below skips the in-ctl buffer).
// - A first buffer comes from nurl_alloc, not realloc(NULL, n): the
//   runtime's small-allocation cache sits behind nurl_alloc/nurl_free,
//   and a Vec's first buffer is the most recycled block shape there is.
// - Any other is reallocated.
inline @ __vec_place s ctl i z i new_cap i bytes → v {
    : s cur ( __vec_data_raw ctl )
    : i ctl_end + # i ctl 24
    ? | < ( __vec_cap_raw ctl ) 0 & != 0 # i cur == # i cur ctl_end {
        : s fresh ( nurl_alloc bytes )
        : i copy_bytes * z ( __vec_len_raw ctl )
        ? > copy_bytes 0 { ( nurl_memcpy fresh cur copy_bytes ) } {}
        ( nurl_vctl_set ctl 0 # i fresh )
    } {
        ? == 0 # i cur {
            : s fresh ( nurl_alloc bytes )
            ( nurl_vctl_set ctl 0 # i fresh )
        } {
            : s fresh ( nurl_realloc cur bytes )
            ( nurl_vctl_set ctl 0 # i fresh )
        }
    }
    ( nurl_vctl_set ctl 2 new_cap )
}

// Grow the buffer so that cap >= need, for a `need` a caller chose (a
// count that may be anything): a capacity past what memory can hold
// panics here, before anything is allocated (alloc_size). Safe when the
// data pointer is null (cap == 0).
// (Callers test `cap < need` first: this is the slow path, and a call per
// push / reserve / string seal that only found room cost 8 % of an HTTP
// server's user time.)
@ __vec_grow [A] s ctl i need → v {
    : i new_cap ( __vec_grow_cap ctl need 1 )
    ? > new_cap 0 { ( __vec_place ctl Z A new_cap ( alloc_size Z A new_cap ) ) } {}
}

// Grow the buffer so that cap >= need, for a `need` that counts elements
// which exist: the length plus a count of elements already in memory (one
// pushed value, a source being appended). Its byte size cannot overflow,
// so there is nothing to check and no panic. cap·Z and the appended
// count·Z are each the size of memory that exists (below 2^57 bytes on
// every target), so `need`·Z < 2^58, and doubling to it stays below 2^59.
// A zero-sized element is 0 bytes for any count. Every push and append
// reaches here, and inside a `recover` extent a function that no panic can
// leave journals none of its bindings: a growth that could panic made all
// of them register (agora #283).
@ __vec_grow_to [A] s ctl i need → v {
    : i new_cap ( __vec_grow_cap ctl need 0 )
    ? > new_cap 0 { ( __vec_place ctl Z A new_cap * Z A new_cap ) } {}
}

// ── Constructors ────────────────────────────────────────────────────

@ vec_new [A] → ( Vec A ) {
    : s ctl ( nurl_zalloc 24 )
    ^ @ ( Vec A ) { ctl }
}

// A size past what memory can hold panics before anything is allocated
// (alloc_size), so nothing is left behind.
@ vec_with_cap [A] i n → ( Vec A ) {
    ? <= n 0 { ^ ( vec_new [A] ) } {}
    : i cap ? > n 4 n 4
    : s data ( nurl_alloc ( alloc_size Z A cap ) )
    : s ctl ( nurl_zalloc 24 )
    ( nurl_vctl_set ctl 0 # i data )
    ( nurl_vctl_set ctl 2 cap )
    ^ @ ( Vec A ) { ctl }
}

// vec_with_cap for `n` elements of A that exist elsewhere (a copy's
// source, a concatenation's parts): no check, no panic (__vec_grow_to).
@ _vec_with_room [A] i n → ( Vec A ) {
    : s ctl ( nurl_zalloc 24 )
    ? > n 0 { ( __vec_grow_to [A] ctl n ) } {}
    ^ @ ( Vec A ) { ctl }
}

// A BORROWED view of `p[0..n)`: a Vec handle whose data pointer is the
// caller's buffer. Reads (`vec_len`, `vec_data`, `vec_get`, iteration,
// `bytes_extend_bytes`, the socket writers …) work unchanged and see the
// caller's bytes with no copy. The first operation that needs capacity
// (`vec_push`, `vec_extend`, `vec_reserve`, …) detaches: it copies the
// live elements into a fresh owned buffer and the handle becomes an
// ordinary owned Vec (copy-on-write). `vec_free` on an undetached view
// releases only the 24-byte handle, never `p`.
//
// The contract is the caller's: `p` must stay alive and unchanged for as
// long as the view is read — the borrow checker cannot see through a
// raw pointer. Element writes made through the view before it detaches
// (`vec_set`, `vec_swap`, `vec_reverse`, raw `vec_data` stores) land in
// `p`, exactly like two handles on one buffer do today.
//
// Why: the HTTP server's large-body path. A handler serving a
// precomputed buffer (a static asset, an mmap, a cache entry) used to
// pay a full copy of it into the response (`response_set_body_bytes`);
// hyper's `Bytes::clone` is a refcount bump. With a view the response
// body is the caller's buffer and the write path reads it in place.
// `n <= 0` (or a null `p`) is an ordinary empty owned Vec.
@ vec_borrow_raw [A] * A p i n → ( Vec A ) {
    : s ctl ( nurl_zalloc 24 )
    ( __vec_point_at ctl # i p n )
    ^ @ ( Vec A ) { ctl }
}

// Re-point an EXISTING handle at `p[0..n)` as a borrowed view, releasing
// whatever buffer it owned. This is how a Vec that lives in a struct
// field becomes a view: struct values travel by copy, so assigning a
// fresh handle into `. r body` inside a helper would change only the
// helper's copy and leave the caller holding a freed one — the control
// block is the shared thing, so it is the control block that changes.
@ vec_borrow_into [A] ( Vec A ) v * A p i n → v {
    : s ctl . v ctl
    : s data ( __vec_data_raw ctl )
    : i ctl_end + # i ctl 24
    ? & ! ( __vec_is_borrowed ctl ) & != 0 # i data != # i data ctl_end { ( nurl_free data ) } {}
    ( __vec_point_at ctl # i p n )
}

// Write a borrowed view into a control block; an empty or null range is
// the empty owned state (data 0, len 0, cap 0).
@ __vec_point_at s ctl i p i n → v {
    ? & > n 0 != 0 p {
        ( nurl_vctl_set ctl 0 p )
        ( nurl_vctl_set ctl 1 n )
        ( nurl_vctl_set ctl 2 -1 )
    } {
        ( nurl_vctl_set ctl 0 0 )
        ( nurl_vctl_set ctl 1 0 )
        ( nurl_vctl_set ctl 2 0 )
    }
}

// ── Recycling ───────────────────────────────────────────────────────
// A per-thread stash of EMPTY control blocks that keep their buffers
// (stdlib/runtime_core.c §9a′), for objects built and dropped at a steady
// rate — the HTTP server's response header Vec and body, the router's
// Params. `vec_stash` empties a Vec (its elements are dropped) and parks
// it; the next `vec_unstash` of the same kind on that thread takes it back
// with its capacity, so a steady stream of same-shaped objects stops
// allocating. It is a cache, not a container: a kind holds a bounded
// number of blocks, and one it refuses — kind full, buffer past `max`
// bytes, NURL_STASH=0 — is released as dropping the Vec releases it.
// Elements never sit in the stash, but a parked block keeps its capacity
// counted in the elements of the type that parked it: a kind taken back
// as another element type would come back with room for `cap` of those
// in a buffer sized for `cap` of the old ones. So a kind belongs to one
// element type, which the compiler cannot check — the four functions are
// `raw` (requires: every stash and unstash of a kind names one element
// type), for the library code that owns the kinds below.
//
// Kinds in use (0..7): 0 HttpResponse headers, 1 HttpResponse body,
// 2 header Strings (string_stash), 3 router Params, 4 a span's bytes, and as zeroed blocks 5 spans, 7 HTTP requests heard of.
& `libc` @ nurl_stash_pop i kind → s

& `libc` @ nurl_stash_push i kind s ctl → i

// Grow the buffer behind a raw control block to hold `need` elements —
// vec_reserve for library code that works on the block without binding
// a handle (core/string.nu's recycled-String paths).
@ _vec_ctl_reserve [A] s ctl i need → v {
    ? < ( __vec_cap_raw ctl ) need { ( __vec_grow [A] ctl need ) } {}
}

// …for a `need` that counts elements which exist (__vec_grow_to).
@ _vec_ctl_reserve_to [A] s ctl i need → v {
    ? < ( __vec_cap_raw ctl ) need { ( __vec_grow_to [A] ctl need ) } {}
}

// SAFETY: the caller names a kind whose blocks were all stashed with this
// element type, so the capacity counts elements of this size. The block is
// empty and nobody else's since the stash gave it up.
raw @ vec_unstash [A] i kind i n → ( Vec A ) {
    : s ctl ( nurl_stash_pop kind )
    ? == # i ctl 0 { ^ ( vec_with_cap [A] n ) } {}
    ? < ( __vec_cap_raw ctl ) n { ( __vec_grow [A] ctl n ) } {}
    ^ @ ( Vec A ) { ctl }
}

// SAFETY: the caller names a kind that belongs to this element type. `v` is
// owned here and its elements are dropped first; the stash takes the block,
// which is then forgotten, or refuses it and `v` is dropped as usual.
raw @ vec_stash [A] i kind sink ( Vec A ) v i max → v {
    : s ctl . v ctl
    : s data ( __vec_data_raw ctl )
    // A packed String buffer (data inside the control block) stays with
    // its block's ordinary release.
    ? & != 0 # i data == # i data + # i ctl 24 { ^ } {}
    ? ( __vec_is_borrowed ctl ) {
        // A view owns no buffer: it parks as the empty owned state.
        ( __vec_point_at ctl 0 0 )
    } {
        ( vec_clear [A] v )
        ? > ( alloc_size Z A ( __vec_cap_raw ctl ) ) max {
            ( nurl_free data )
            ( __vec_point_at ctl 0 0 )
        } {}
    }
    ? != 0 ( nurl_stash_push kind ctl ) { ( mem_forget v ) } {}
}

// `n` zero-filled elements in ONE allocation, with `len` already at n —
// the calloc-shaped sibling of `vec_with_cap`. Reaching the same state
// by pushing a zero n times costs n bounds checks, n length stores and
// log2(n) reallocations, and it writes every page; this hands the size
// straight to `nurl_zalloc`, so a large buffer arrives as untouched
// zero pages from the kernel and costs nothing until it is written.
//
// Bitwise zero has to be a valid A — the same trivial-element-type rule
// as `vec_extend` / `vec_map`. `n <= 0` is an empty Vec with no buffer.
@ vec_zeroed [A] i n → ( Vec A ) {
    ? <= n 0 { ^ ( vec_new [A] ) } {}
    : s data ( nurl_zalloc ( alloc_size Z A n ) )
    : s ctl ( nurl_zalloc 24 )
    ( nurl_vctl_set ctl 0 # i data )
    ( nurl_vctl_set ctl 1 n )
    ( nurl_vctl_set ctl 2 n )
    ^ @ ( Vec A ) { ctl }
}

// ── Inspectors ──────────────────────────────────────────────────────

@ vec_len [A] ( Vec A ) v → i {
    ^ ( __vec_len_raw . v ctl )
}

// For a borrowed view the capacity is its length: nothing beyond the
// live elements may be written without detaching.
@ vec_cap [A] ( Vec A ) v → i {
    : s ctl . v ctl
    ? ( __vec_is_borrowed ctl ) { ^ ( __vec_len_raw ctl ) } {}
    ^ ( __vec_cap_raw ctl )
}

@ vec_is_empty [A] ( Vec A ) v → b {
    ^ == ( __vec_len_raw . v ctl ) 0
}

@ vec_data [A] ( Vec A ) v → *A {
    ^ # *A ( nurl_peek . v ctl 0 )
}

& `c` @ nurl_prefetch_write *u p i bytes → v

// The next `n` elements go in soon: the processor may fetch the memory past
// the end meanwhile. A hint, nothing more.
@ _vec_prefetch_end [A] ( Vec A ) v i n → v {
    : i len ( vec_len [A] v )
    : i room - ( vec_cap [A] v ) len
    ( nurl_prefetch_write # *u + # i ( vec_data [A] v ) * len Z A * Z A ? < n room n room )
}

// ── Access ──────────────────────────────────────────────────────────

@ vec_get [A] ( Vec A ) v i idx → ?A {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ^ @ ?A { F # A 0 } } {}
    : *A data # *A ( nurl_vctl_data ctl )
    : A x . data idx
    ^ @ ?A { T x }
}

// One panic carrying the whole story — "index out of bounds: the index is
// 5 but the length is 2" — printed once, and what a recover frame sees
// (runtime_core.c; noreturn, so the check stays a loop exit).
& `c` @ nurl_panic_index i idx i len in s what in s at → v

// Never returns: defined ahead of its callers so they are compiled knowing
// that (the noreturn registry), and the optimiser can treat the check as a
// loop exit.
@ __vec_index_panic i idx i len → v {
    ( nurl_panic_index idx len `length` `` )
}

// …naming the caller's location, `at` ("file:line:col").
@ __vec_index_panic_at i idx i len s at → v {
    ( nurl_panic_index idx len `length` at )
}

// The element at `idx` — the indexing a loop over a Vec wants, with no
// raw pointer: a bounds check (which the optimiser lifts out of a counted
// loop) and a panic naming the index and the length when it fails. Like
// vec_get's payload, an owning element comes back as a borrow of the Vec.
@ vec_at [A] ( Vec A ) v i idx → A {
    ^ ( vec_at_loc [A] v idx `` )
}

// What every `( vec_at [T] v i )` call compiles to: vec_at, with the
// CALLER's location — "main.nu:7:24", passed by nurlc as a constant — so
// an index past the end names the line that asked for it ("" names none).
// Inlined, the constant costs nothing until the check fails. (`inline`: the
// whole of it is a call's worth of code, and in a loop behind a long chain of
// tests LLVM takes the call for one that hardly runs, and leaves it.)
inline @ vec_at_loc [A] ( Vec A ) v i idx s at → A {
    // Both loads ahead of the check: on every path through the function,
    // so the optimiser can lift them, and the check with them, out of a
    // loop.
    : s ctl . v ctl
    : *A data # *A ( nurl_vctl_data ctl )
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ( __vec_index_panic_at idx len at ) } {}
    ^ . data idx
}

// Store `x` at `idx` (dropping the element it replaces); panics like vec_at
// when `idx` is out of range — vec_set's bounds check without the `b` to
// thread through when an out-of-range index is a bug, not a case.
@ vec_put [A] ( Vec A ) v i idx A x → v {
    ( vec_put_loc [A] v idx x `` )
}

// What every `( vec_put [T] v i x )` call compiles to (see vec_at_loc).
@ vec_put_loc [A] ( Vec A ) v i idx A x s at → v {
    : s ctl . v ctl
    : *A data # *A ( nurl_vctl_data ctl )
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ( __vec_index_panic_at idx len at ) } {}
    : A old . data idx
    ( mem_take old )
    = . data idx x
}

// Run `f` on the element at `idx` in place: nothing is copied, moved or
// dropped, so a large record or one that owns buffers is changed where it
// lives. F, and `f` does not run, when `idx` is out of range. `v` is taken
// `inout`, so a closure that could reach `v` (capturing it, or the record
// it is a field of) is rejected: nothing can grow or shrink the Vec under
// the element `f` is holding.
@ vec_update [A] inout ( Vec A ) v i idx ( @ v inout A ) f → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ^ F } {}
    : ~ * A data # *A ( nurl_vctl_data ctl )
    ( f . data idx )
    ^ T
}

// vec_update with a result: `f`'s, or `none` (and `f` does not run) when
// `idx` is out of range.
@ vec_apply [A R] inout ( Vec A ) v i idx R none ( @ R inout A ) f → R {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ^ none } {}
    : ~ * A data # *A ( nurl_vctl_data ctl )
    ^ ( f . data idx )
}

// The element `x` replaces is dropped (vec_replace hands it back instead).
@ vec_set [A] ( Vec A ) v i idx A x → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ^ F } {}
    : *A data # *A ( nurl_vctl_data ctl )
    : A old . data idx
    ( mem_take old )
    = . data idx x
    ^ T
}

// Put `x` at `idx` and hand the element it replaces back, owned — bind it
// and it is dropped with the binding. `F` (and `x` is not stored) when
// `idx` is out of range.
@ vec_replace [A] ( Vec A ) v i idx A x → ?A {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ^ @ ?A { F # A 0 } } {}
    : *A data # *A ( nurl_vctl_data ctl )
    : A old . data idx
    ( mem_take old )  // the element leaves the container
    = . data idx x
    ^ @ ?A { T old }
}

// ── Mutation ────────────────────────────────────────────────────────

@ vec_push [A] ( Vec A ) v A x → v {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    // Only call into __vec_grow when the buffer is actually full: the
    // grow path is too big to inline, and paying a call per push showed
    // up at ~6 % of a parse-heavy profile. The common push is then a
    // load, a compare, a store and a length bump.
    ? >= len ( __vec_cap_raw ctl ) { ( __vec_grow_to [A] ctl + len 1 ) } {}
    : *A data # *A ( nurl_vctl_data ctl )
    = . data len x
    ( nurl_vctl_set ctl 1 + len 1 )
}

// Append the low `w` bytes (1..8) of `x` to a byte Vec, least significant
// first (`be`: most significant first) — one capacity check and one
// length bump for the whole word, so a serializer writing u32/u64 fields
// does not pay eight pushes per field.
@ vec_push_word_u8 ( Vec u ) v i x i w b be → v {
    ? | < w 1 > w 8 { ^ } {}
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? > + len w ( __vec_cap_raw ctl ) { ( __vec_grow_to [u] ctl + len w ) } {}
    : *u data # *u ( nurl_vctl_data ctl )
    : ~ i k 0
    ~ < k w {
        : i sh * 8 ? be - - w 1 k k
        = . data + len k # u & >> x sh 255
        = k + k 1
    }
    ( nurl_vctl_set ctl 1 + len w )
}

// Insert `x` at index `idx`, shifting existing [idx..len) right by one.
// Valid indices: [0..len]. idx == len behaves like vec_push. Returns
// false if idx is out of range. Out-of-range insert is a no-op.
@ vec_insert [A] ( Vec A ) v i idx A x → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? | < idx 0 > idx len { ^ F } {}
    ? < ( __vec_cap_raw ctl ) + len 1 { ( __vec_grow_to [A] ctl + len 1 ) } {}
    : *A data # *A ( nurl_vctl_data ctl )
    // Shift right [idx..len) → [idx+1..len+1). Walk from the tail to
    // keep adjacent slots from clobbering each other.
    : ~ i i len
    ~ > i idx {
        = . data i . data - i 1
        = i - i 1
    }
    = . data idx x
    ( nurl_vctl_set ctl 1 + len 1 )
    ^ T
}

// Remove the element at `idx`, shifting the tail down by one. Returns
// the removed element wrapped in Some, or None if idx is out of range.
@ vec_remove [A] ( Vec A ) v i idx → ?A {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? >= # u64 idx # u64 len { ^ @ ?A { F # A 0 } } {}
    : *A data # *A ( nurl_vctl_data ctl )
    : A x . data idx
    ( mem_take x )  // the element leaves the container
    : ~ i i idx
    ~ < i - len 1 {
        = . data i . data + i 1
        = i + i 1
    }
    ( nurl_vctl_set ctl 1 - len 1 )
    ^ @ ?A { T x }
}

@ vec_pop [A] ( Vec A ) v → ?A {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? == len 0 { ^ @ ?A { F # A 0 } } {}
    : i last - len 1
    : *A data # *A ( nurl_vctl_data ctl )
    : A x . data last
    ( mem_take x )  // the element leaves the container
    ( nurl_vctl_set ctl 1 last )
    ^ @ ?A { T x }
}

@ vec_clear [A] ( Vec A ) v → v {
    : s ctl . v ctl
    ? ( mem_drop_runs_code [A] ) { ( __vec_release_from [A] ctl 0 ) ^ } {}
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    // Length first, so a drop that reaches `v` sees it empty.
    ( nurl_vctl_set ctl 1 0 )
    // The elements leave with the length: each is dropped, in index order
    // (nothing at all for elements that own nothing). One whose destructor
    // panics does not end it: the ones after it are still dropped.
    ( mem_drop_range [A] data 0 len )
}

// The elements from `from` on, for an element type whose drop runs code of
// the program's own (mem_drop_runs_code): they leave the Vec's STORAGE
// before the first destructor runs, not only its count — moved into a
// buffer of the release's own, the Vec left with the ones before `from`
// and its buffer, and dropped from there in index order (mem_move_drop,
// Agora #709). Dropped out of the Vec's own buffer, its length already
// short, they sat in slots the Vec counts free: a destructor that reached
// `v` and pushed wrote over the next element to go, which was never
// dropped, the release then dropped the pushed one while `v` held it too,
// and a push that grew the buffer freed the storage the release was
// walking. Now what a destructor does to `v` is its own business. (The
// buffer is the runtime's stack where it fits, so a small release
// allocates nothing — Agora #748; taken before anything moves, a failed
// allocation leaves `v` as it was.)
@ __vec_release_from [A] s ctl i from → v {
    : i len ( __vec_len_raw ctl )
    ? >= from len { ^ } {}
    : s at # s + # i ( nurl_vctl_data ctl ) * Z A from
    // (The length is the control block's second word: nurl_vctl_set's 1.)
    ( mem_move_drop [A] at - len from # s 0 0 # *i + # i ctl 8 from )
}

// Shorten `v` to its first `n` elements; the ones past `n` are dropped
// (vec_set_len would forget them). F when `n` is negative or past the end.
@ vec_truncate [A] ( Vec A ) v i n → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? | < n 0 > n len { ^ F } {}
    ? ( mem_drop_runs_code [A] ) { ( __vec_release_from [A] ctl n ) ^ T } {}
    : *A data # *A ( nurl_vctl_data ctl )
    // Length first, so a drop that reaches `v` sees it short.
    ( nurl_vctl_set ctl 1 n )
    ( mem_drop_range [A] data n len )
    ^ T
}

// Commit a raw write that the caller performed via `vec_data` directly
// — used by FFI bridges (TCP read, binary file IO, hash digest sinks)
// that hand the Vec's data pointer to the runtime and then need to
// promote `len` from 0 to the number of bytes the runtime stored.
//
// Returns F (no-op) if `n` is negative or larger than the current cap.
// Caller is responsible for ensuring slots [0..n) are initialised
// before calling — `vec_set_len` does NOT zero-fill.
@ vec_set_len [A] ( Vec A ) v i n → b {
    ? < n 0 { ^ F } {}
    : s ctl . v ctl
    // A borrowed view can only shrink: its writable extent is its length.
    : i cap ? ( __vec_is_borrowed ctl ) ( __vec_len_raw ctl ) ( __vec_cap_raw ctl )
    ? > n cap { ^ F } {}
    ( nurl_vctl_set ctl 1 n )
    ^ T
}

// Fresh Vec[i] pre-filled with [lo, lo+1, ..., hi-1]. hi <= lo is a
// fresh empty Vec[i]. Single allocation, no per-element grow. Useful
// when sorting an index permutation.
@ vec_iota i lo i hi → ( Vec i ) {
    : i n ? > hi lo - hi lo 0
    : ( Vec i ) v ( vec_with_cap [i] n )
    ? > n 0 {
        : *i data ( vec_data [i] v )
        : ~ i k 0
        ~ < k n {
            = . data k + lo k
            = k + k 1
        }
        : b _ok ( vec_set_len [i] v n )
    } {}
    ^ v
}

@ vec_swap [A] ( Vec A ) v i i_idx i j_idx → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? | | | < i_idx 0 >= i_idx len < j_idx 0 >= j_idx len { ^ F } {}
    ? == i_idx j_idx { ^ T } {}
    : *A data # *A ( nurl_vctl_data ctl )
    // The two elements change places: each goes back into the buffer as
    // it is, neither copied nor taken over. (Stored as plain bindings, two
    // closures were copied — each slot got a clone of the other's
    // environment and the two it held were nobody's: agora #706.)
    : A a . data i_idx
    : A b . data j_idx
    ( mem_put_back a )
    ( mem_put_back b )
    = . data i_idx b
    = . data j_idx a
    ^ T
}

@ vec_reverse [A] ( Vec A ) v → v {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? > len 1 {
        : *A data # *A ( nurl_vctl_data ctl )
        : ~ i i 0
        : ~ i j - len 1
        ~ < i j {
            // (each goes back as it is: see vec_swap)
            : A a . data i
            : A b . data j
            ( mem_put_back a )
            ( mem_put_back b )
            = . data i b
            = . data j a
            = i + i 1
            = j - j 1
        }
    } {}
}

// ── Capacity ────────────────────────────────────────────────────────

// Ensure cap ≥ len + n. n ≤ 0 is a no-op. Allocates lazily; safe on a
// fresh Vec with cap == 0.
@ vec_reserve [A] ( Vec A ) v i n → v {
    ? > n 0 {
        : s ctl . v ctl
        : i len ( __vec_len_raw ctl )
        // Against the room left: `len + n` wraps for a huge `n`, and the
        // reserve did nothing — a caller then handed `n` to recv(2).
        ? < - ( __vec_cap_raw ctl ) len n { ( __vec_grow [A] ctl ( alloc_count_add len n ) ) } {}
    } {}
}

// vec_reserve for `n` elements that exist elsewhere and are about to be
// appended (core/string.nu's appends): no check, no panic (__vec_grow_to).
@ _vec_reserve_more [A] ( Vec A ) v i n → v {
    ? > n 0 {
        : s ctl . v ctl
        : i len ( __vec_len_raw ctl )
        ? < - ( __vec_cap_raw ctl ) len n { ( __vec_grow_to [A] ctl + len n ) } {}
    } {}
}

// Set the length to exactly `n`. Growing zero-fills the new tail with a
// single `nurl_memset` instead of a push-a-zero loop; shrinking only
// lowers the length, running no per-element drop, so the same
// trivial-element-type rule as `vec_extend` applies. Returns F — and
// changes nothing — for a negative `n`.
@ vec_resize_zeroed [A] ( Vec A ) v i n → b {
    ? < n 0 { ^ F } {}
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? <= n len { ( nurl_vctl_set ctl 1 n ) ^ T } {}
    ? < ( __vec_cap_raw ctl ) n { ( __vec_grow [A] ctl n ) } {}
    : s data ( __vec_data_raw ctl )
    : s tail # s + # i data * Z A len
    ( nurl_memset tail 0 * Z A - n len )
    ( nurl_vctl_set ctl 1 n )
    ^ T
}

// Release any unused capacity. If len == 0 the buffer is freed entirely
// (cap → 0, data → null). Otherwise the buffer is realloc'd down to len.
@ vec_shrink_to_fit [A] ( Vec A ) v → v {
    : s ctl . v ctl
    // Not our buffer to resize or free.
    ? ( __vec_is_borrowed ctl ) { ^ } {}
    // A packed buffer (vec_split_off_packed, string_from_bytes_packed) is
    // the tail of the handle's own block: already exact, and not a block
    // realloc or free may be handed.
    : s pdata ( __vec_data_raw ctl )
    ? & != 0 # i pdata == # i pdata + # i ctl 24 { ^ } {}
    : i len ( __vec_len_raw ctl )
    : i cap ( __vec_cap_raw ctl )
    ? == len 0 {
        : s data ( __vec_data_raw ctl )
        ? != 0 # i data { ( nurl_free data ) } {}
        ( nurl_vctl_set ctl 0 0 )
        ( nurl_vctl_set ctl 2 0 )
    } {
        ? < len cap {
            : s cur ( __vec_data_raw ctl )
            : s fresh ( nurl_realloc cur * Z A len )
            ( nurl_vctl_set ctl 0 # i fresh )
            ( nurl_vctl_set ctl 2 len )
        } {}
    }
}

// Append copies of `src[off .. off+n)` to `dst`, as vec_extend below.
//
// The whole-vector form makes a caller who has only a sub-range build a
// temporary Vec to pass it — a full copy of the data, plus an
// allocation and a free, to move bytes it already had. net/tcpstack.nu
// hits this on every outgoing segment (TCP carries no length field, so
// the segments arrive as offsets into one buffer), which is the wrong
// place to be allocating.
//
// Out-of-range requests are clamped rather than trapped: `off` past the
// end appends nothing, and a length running past the end appends what
// is there. A caller computing a range from a parsed header should not
// have to re-verify what the vector can already answer.
@ vec_extend_range [A] ( Vec A ) dst ( Vec A ) src i off i n → v {
    : s sctl . src ctl
    : i slen ( __vec_len_raw sctl )
    : i start ? < off 0 0 off
    ? >= start slen { ^ } {}
    : i want ? < n 0 0 n
    // (Against the room left, not `start + want`: a count near i64 max
    // wrapped the sum negative and skipped the clamp.)
    : i cnt ? > want - slen start - slen start want
    ? <= cnt 0 { ^ } {}
    : s dctl . dst ctl
    : i dlen ( __vec_len_raw dctl )
    ? < ( __vec_cap_raw dctl ) + dlen cnt { ( __vec_grow_to [A] dctl + dlen cnt ) } {}
    : *A ddata # *A ( nurl_vctl_data dctl )
    : *A sdata # *A ( nurl_vctl_data sctl )
    : ~ i i 0
    // (Each copy counted as it is stored where a copy may run code: as in
    // vec_extend, AGORA-1083.)
    ? ( mem_drop_runs_code [A] ) {
        ~ < i cnt {
            : A c ( mem_dup . sdata + start i )
            = . ddata + dlen i c
            ( nurl_vctl_set dctl 1 + + dlen i 1 )
            = i + i 1
        }
    } {
        ~ < i cnt {
            = . ddata + dlen i ( mem_dup . sdata + start i )
            = i + i 1
        }
        ( nurl_vctl_set dctl 1 + dlen cnt )
    }
}

// Append a copy of every element of `src` to `dst`: an element that owns
// something (a String, a Vec, an owning struct) is copied deep
// (`mem_dup`), anything else as is — so `src` keeps its elements. To MOVE
// them instead, use vec_append.
@ vec_extend [A] ( Vec A ) dst ( Vec A ) src → v {
    : s sctl . src ctl
    : i n ( __vec_len_raw sctl )
    ? > n 0 {
        : s dctl . dst ctl
        : i dlen ( __vec_len_raw dctl )
        ? < ( __vec_cap_raw dctl ) + dlen n { ( __vec_grow_to [A] dctl + dlen n ) } {}
        : *A ddata # *A ( nurl_vctl_data dctl )
        : *A sdata # *A ( nurl_vctl_data sctl )
        : ~ i i 0
        // A copy may run a library handle's own `_clone`, which may panic
        // under a `recover`: then each copy is counted as it is stored, and
        // `dst` holds exactly what it counts (AGORA-1083). A copy runs code
        // of the program's own only through such a handle or a closure, and
        // either makes the drop run code too, so `mem_drop_runs_code` is a
        // sound test for it: every other element type keeps the plain loop.
        ? ( mem_drop_runs_code [A] ) {
            ~ < i n {
                : A c ( mem_dup . sdata i )
                = . ddata + dlen i c
                ( nurl_vctl_set dctl 1 + + dlen i 1 )
                = i + i 1
            }
        } {
            ~ < i n {
                = . ddata + dlen i ( mem_dup . sdata i )
                = i + i 1
            }
            ( nurl_vctl_set dctl 1 + dlen n )
        }
    } {}
}

// The elements themselves, bitwise: vec_append's move.
@ __vec_extend_move [A] ( Vec A ) dst ( Vec A ) src → v {
    : s sctl . src ctl
    : i n ( __vec_len_raw sctl )
    ? > n 0 {
        : s dctl . dst ctl
        : i dlen ( __vec_len_raw dctl )
        ? < ( __vec_cap_raw dctl ) + dlen n { ( __vec_grow_to [A] dctl + dlen n ) } {}
        : *A ddata # *A ( nurl_vctl_data dctl )
        : *A sdata # *A ( nurl_vctl_data sctl )
        : ~ i i 0
        ~ < i n {
            = . ddata + dlen i . sdata i
            = i + i 1
        }
        ( nurl_vctl_set dctl 1 + dlen n )
    } {}
}

// Move every element of `src` onto the end of `dst`, then release `src`'s
// buffer: the elements change owner, nothing is cloned or dropped. This is
// the vec_extend for element types that own something — one memcpy-shaped
// loop and one free, where extend-then-free would drop what it just copied.
@ vec_append [A] ( Vec A ) dst sink ( Vec A ) src → v {
    ( __vec_extend_move [A] dst src )
    // The elements live in `dst` now; `src` leaves empty.
    ( nurl_vctl_set . src ctl 1 0 )
}

// The elements [at, len) of `v` moved into a new Vec of exactly their
// count; `v` keeps [0, at) and its capacity. Nothing is cloned or dropped.
// The new Vec's buffer shares one allocation with its handle: the packed
// layout of core/string.nu's string_from_bytes_packed, which every
// release and growth path here and in the runtime knows (the first growth
// moves the elements out to a buffer of their own). That is one
// allocation and no spare room, where a handle, a buffer and the
// doubling's slack are two and up to half again. It is for a container
// assembled on a scratch stack and closed once its count is known, as
// ext/json.nu's parser closes an array or object.
//
// A's alignment must be at most 8 — the buffer starts 24 bytes into the
// block, where a SIMD vector element would sit misaligned — and an A
// aligned above that is a compile error here (mem_align_at_most,
// AGORA-1066). That leaves the caller no contract to keep, so neither
// constructor is `raw`: safe code calls them (AGORA-1312). An `at`
// outside [0, len) moves nothing and gives an empty Vec, as does a
// borrowed view, which owns no element to move.
@ vec_split_off_packed [A] ( Vec A ) v i at → ( Vec A ) {
    ( mem_align_at_most [A] 8 `vec_split_off_packed` )
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? | | < at 0 >= at len ( __vec_is_borrowed ctl ) { ^ ( vec_new [A] ) } {}
    : i n - len at
    : s pack ( __vec_pack_new [A] n n )
    ( nurl_memcpy ( __vec_data_raw pack ) # s + # i ( __vec_data_raw ctl ) * Z A at * Z A n )
    // The elements live in the new Vec now; `v` ends before them.
    ( nurl_vctl_set ctl 1 at )
    ^ @ ( Vec A ) { pack }
}

// An empty Vec with room for `n` elements in its handle's own allocation
// (the packed layout above): one allocation instead of two, for a scratch
// Vec that lives for one call, as ext/json.nu's parse stack does. Growth
// past `n` moves the elements to a buffer of their own. A's alignment
// must be at most 8 (mem_align_at_most: a compile error otherwise).
@ vec_with_cap_packed [A] i n → ( Vec A ) {
    ( mem_align_at_most [A] 8 `vec_with_cap_packed` )
    ? <= n 0 { ^ ( vec_new [A] ) } {}
    ^ @ ( Vec A ) { ( __vec_pack_new [A] n 0 ) }
}

// A packed control block: room for `n` elements right after its own 24
// bytes, `len` of them counted live (the caller fills them).
@ __vec_pack_new [A] i n i len → s {
    : s pack ( nurl_alloc ( alloc_count_add 24 ( alloc_size Z A n ) ) )
    ( nurl_vctl_set pack 0 + # i pack 24 )
    ( nurl_vctl_set pack 1 len )
    ( nurl_vctl_set pack 2 n )
    ^ pack
}

// ── Cleanup ─────────────────────────────────────────────────────────

// Early release: exactly what dropping `v` does — its elements are dropped
// (for elements that own nothing that is no work), then the buffer and the
// handle (docs/MEMORY.md §7.6). The `sink` parameter is dropped on the way
// out; a borrowed view (vec_borrow_raw) releases only its handle, and a
// packed String buffer is freed with its control block (nurl_vec_drop).
@ vec_free [A] sink ( Vec A ) v → v {}

// Early release with a last look: `drop` is lent every live element in
// [0..len), then `v` goes exactly as `vec_free` releases it — its elements
// with it. The hook only borrows (a closure's parameters always do, docs/
// MEMORY.md §7.4): it is for teardown the element type does not do itself
// — closing a raw C handle, logging — never for releasing what `v` owns.
@ vec_free_with [A] sink ( Vec A ) v ( @ v A ) drop → v {
    : s ctl . v ctl
    // A borrowed view owns neither the elements nor the buffer: no hook.
    ? ( __vec_is_borrowed ctl ) { ^ } {}
    : i len ( __vec_len_raw ctl )
    : s data ( __vec_data_raw ctl )
    ? != 0 # i data {
        : *A buf # *A data
        : ~ i i 0
        ~ < i len {
            ( drop . buf i )
            = i + i 1
        }
    } {}
}

// ── Clone ───────────────────────────────────────────────────────────

// A copy of `v` owning copies of its elements: an element that owns
// something (a String, a Vec, an owning struct) is copied deep
// (`mem_dup`), anything else as is. `vec_clone_with` is for a copy made
// some other way than the element type's own.
@ vec_clone [A] ( Vec A ) v → ( Vec A ) {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : ( Vec A ) out ( _vec_with_room [A] len )
    ? > len 0 {
        : *A src # *A ( nurl_vctl_data ctl )
        : *A dst ( vec_data [A] out )
        : ~ i i 0
        // A copy may run a library handle's own `_clone`, which may panic
        // under a `recover`: then each copy is counted as it is stored, and
        // the Vec holds exactly what it counts (AGORA-1083). A copy runs code
        // of the program's own only through such a handle or a closure, and
        // either makes the drop run code too, so `mem_drop_runs_code` is a
        // sound test for it: every other element type keeps the plain loop.
        ? ( mem_drop_runs_code [A] ) {
            ~ < i len {
                : A c ( mem_dup . src i )
                = . dst i c
                ( nurl_vctl_set . out ctl 1 + i 1 )
                = i + i 1
            }
        } {
            ~ < i len {
                = . dst i ( mem_dup . src i )
                = i + i 1
            }
            : b _ok ( vec_set_len [A] out len )
        }
    } {}
    ^ out
}

// Deep copy: a fresh Vec whose elements are produced by calling `clone`
// on every element of `v` in order. `clone` must return an element that
// owns its own heap storage independently of the source — for Vec[String]
// pass `\ String s → String { ^ ( string_clone s ) }`, for Vec[Json]
// `\ Json j → Json { ^ ( json_clone j ) }`, etc. The source Vec is left
// untouched; the caller owns both Vecs and frees each with the matching
// `vec_free_with`.
@ vec_clone_with [A] ( Vec A ) v ( @ A A ) clone → ( Vec A ) {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : ( Vec A ) out ( _vec_with_room [A] len )
    ? > len 0 {
        : *A src # *A ( nurl_vctl_data ctl )
        : ~ i i 0
        ~ < i len {
            : A x . src i
            ( vec_push [A] out ( clone x ) )
            = i + i 1
        }
    } {}
    ^ out
}

// ── Higher-order ────────────────────────────────────────────────────

@ vec_each [A] ( Vec A ) v ( @ v A ) f → v {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    ? > len 0 {
        : *A data # *A ( nurl_vctl_data ctl )
        : ~ i i 0
        ~ < i len {
            ( f . data i )
            = i + i 1
        }
    } {}
}

@ vec_fold [A B] ( Vec A ) v B init ( @ B B A ) f → B {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ B acc init
    : ~ i i 0
    ~ < i len {
        : A x . data i
        = acc ( f acc x )
        = i + i 1
    }
    ^ acc
}

// Map every element through `f` into a fresh Vec[B]. The source Vec is
// not modified; the caller owns both. Element bytes are copied bitwise
// — safe for trivial element types (i, f, b, raw s pointers, fat-ptr
// slices). For owned types like String, vec_map would alias buffers
// across two Vecs and break the single-owner invariant; build a Vec
// manually with vec_each + vec_push and an explicit clone.
@ vec_map [A B] ( Vec A ) v ( @ B A ) f → ( Vec B ) {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : ( Vec B ) out ( vec_with_cap [B] len )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ( vec_push [B] out ( f x ) )
        = i + i 1
    }
    ^ out
}

// Keep elements where `pred` returns T. Same trivial-element caveat as
// vec_map: the kept elements are bitwise-copied into the output Vec.
@ vec_filter [A] ( Vec A ) v ( @ b A ) pred → ( Vec A ) {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : ( Vec A ) out ( vec_new [A] )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ? ( pred x ) { ( vec_push [A] out x ) } {}
        = i + i 1
    }
    ^ out
}

// Owned-safe filter: keep elements where `pred` returns T, but push a
// `clone` of each kept element into the output instead of a bitwise
// alias. The result Vec owns its elements independently of `v`, so both
// can be freed with `vec_free_with` without a double-free. Use this for
// Vec[String] / Vec[Json] / nested containers; `vec_filter` stays the
// faster path for trivial element types.
@ vec_filter_with [A] ( Vec A ) v ( @ b A ) pred ( @ A A ) clone → ( Vec A ) {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : ( Vec A ) out ( vec_new [A] )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ? ( pred x ) { ( vec_push [A] out ( clone x ) ) } {}
        = i + i 1
    }
    ^ out
}

// First element matching `pred`, or None.
@ vec_find [A] ( Vec A ) v ( @ b A ) pred → ?A {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ? ( pred x ) { ^ @ ?A { T x } } {}
        = i + i 1
    }
    ^ @ ?A { F # A 0 }
}

// True if any element satisfies `pred`. Short-circuits.
@ vec_any [A] ( Vec A ) v ( @ b A ) pred → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ? ( pred x ) { ^ T } {}
        = i + i 1
    }
    ^ F
}

// True if `target` is present in `v` (according to `eq_fn`). Short-circuits.
// Use the same eq closures HashMap takes (`eq_int`, `eq_string`) or a custom
// one. For trivial element types the closure body is just `== a b`.
@ vec_contains [A] ( Vec A ) v A target ( @ b A A ) eq_fn → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ? ( eq_fn x target ) { ^ T } {}
        = i + i 1
    }
    ^ F
}

// First byte index where `target` occurs in `v`, or None. Same eq_fn
// convention as vec_contains.
@ vec_index_of [A] ( Vec A ) v A target ( @ b A A ) eq_fn → ?i {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        ? ( eq_fn x target ) { ^ @ ?i { T i } } {}
        = i + i 1
    }
    ^ @ ?i { F 0 }
}

// Length-equal + element-wise equality under `eq_fn`. Short-circuits.
@ vec_eq [A] ( Vec A ) a ( Vec A ) b ( @ b A A ) eq_fn → b {
    : s actl . a ctl
    : s bctl . b ctl
    : i la ( __vec_len_raw actl )
    : i lb ( __vec_len_raw bctl )
    ? != la lb { ^ F } {}
    : *A da # *A ( nurl_vctl_data actl )
    : *A db # *A ( nurl_vctl_data bctl )
    : ~ i i 0
    ~ < i la {
        : A x . da i
        : A y . db i
        : b ok ( eq_fn x y )
        ? ! ok { ^ F } {}
        = i + i 1
    }
    ^ T
}

// True if every element satisfies `pred`. Short-circuits on first F.
@ vec_all [A] ( Vec A ) v ( @ b A ) pred → b {
    : s ctl . v ctl
    : i len ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    : ~ i i 0
    ~ < i len {
        : A x . data i
        : b ok ( pred x )
        ? ! ok { ^ F } {}
        = i + i 1
    }
    ^ T
}

// ── In place ────────────────────────────────────────────────────────

// Keep the elements `keep` answers T for, in order; the others are
// dropped. In place: the same buffer and control block, so every copy of
// the handle sees the result, and nothing is allocated.
//
// Every element is judged first, and only then are the others dropped: the
// kept ones are swapped to the front, slot for slot, so that `v` holds
// each of its elements exactly once whenever `keep` runs — one that
// panics leaves a Vec the unwind can drop — and the others end up behind
// them, in no order of their own. The length goes down to the kept ones
// before the first destructor runs, as in vec_truncate: one that panics
// leaves `v` with what was kept, and the others still to go are dropped
// all the same (agora #624). Dropping them one by one inside the loop left
// `v`, on a panic, with its old length over slots already given up.
@ vec_retain [A] ( Vec A ) v ( @ b A ) keep → v {
    : s ctl . v ctl
    : i n ( __vec_len_raw ctl )
    : *A data # *A ( nurl_vctl_data ctl )
    // The kept ones ahead of the first to go are where they belong.
    : ~ i w 0
    ~ < w n {
        : A x . data w
        ? ! ( keep x ) { break } {}
        = w + w 1
    }
    ? == w n { ^ } {}
    // Slot `w` holds one that goes, and so does every slot up to `r`.
    : ~ i r + w 1
    ~ < r n {
        : A x . data r
        ? ( keep x ) {
            // (the two change places, each as it is: see vec_swap)
            : A y . data w
            ( mem_put_back x )
            ( mem_put_back y )
            = . data w x
            = . data r y
            = w + w 1
        } {}
        = r + r 1
    }
    // (The ones to go out of the Vec's storage first: __vec_release_from.)
    ? ( mem_drop_runs_code [A] ) { ( __vec_release_from [A] ctl w ) ^ } {}
    // Length first, so a drop that reaches `v` sees it short.
    ( nurl_vctl_set ctl 1 w )
    ( mem_drop_range [A] data w n )
}

// Write `x` — the element of slot `idx`, read out (vec_at) and updated —
// back into that slot. It IS the slot's value, so nothing is dropped and
// nothing is copied: the check-in of a table that lends its records out
// by value.
@ vec_put_back [A] ( Vec A ) v i idx A x → v {
    : *A data ( vec_data [A] v )
    ( mem_put_back x )
    = . data idx x
}

// ── Publish-once ────────────────────────────────────────────────────

& `c` @ nurl_once_slot i id i candidate → i

& `c` @ nurl_once_get i id → i

& `c` @ nurl_once_vec i id s ctl i bytes → i

// The word published in slot `slot`, 0 while nothing is: ask it first, on
// every use, and keep no copy of it in a global (a global is read and
// written relaxed, so a thread that found the word there need not see the
// table behind it).
@ once_published i slot → i { ^ ( nurl_once_get slot ) }

// A table the whole program shares, built lazily by whichever thread gets
// there first: `v` is offered for the runtime's publish-once slot `slot`
// (stdlib/runtime_core.c; the slot registry is in stdlib/std/tls_server.nu).
// The first Vec published there stays for the program's life, on cache lines of
// its own, so that reading it costs four threads what it costs one; a later one
// is dropped here. The published Vec comes back as its word, to lend out as
// `# ( Vec A ) w`; once_published reads it again.
@ vec_publish_once [A] i slot sink ( Vec A ) v → i {
    // (The first one's elements move there, and `v` goes without them.)
    ^ ( nurl_once_vec slot . v ctl * ( vec_len [A] v ) Z A )
}
