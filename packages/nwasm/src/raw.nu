// packages/nwasm/src/raw.nu — the runtime's raw memory: a guest's linear
// memory and the pages generated code lives in.
//
// Each function checks what it is given against the block it reaches into,
// so it is safe for every argument, one a hostile module chose included; the
// few that hand an address on, or bytes that will run as code, are `raw`
// and say what their caller vouches for. The words of an instance the JIT
// shares with its code (contexts, tables, the slab) are Vecs, whose address
// `words_addr` / `bytes_addr` tell.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`

// Guard-page linear memory: a reservation of address space nobody may
// touch swallows every address a 32-bit index + 32-bit offset can form, so
// JIT code needs no bounds checks — an access past the committed pages
// faults and the runtime's SIGSEGV handler steers the faulting frame to its
// function's trap stub. Reserve returning 0 means the platform has no
// fault-to-trap plumbing and the bounds-checked path stays: a capability
// probe, not an error.
& `c` @ nurl_vmem_reserve i span → *u

& `c` @ nurl_vmem_commit *u base i old i new → i

& `c` @ nurl_vmem_release *u base i span → v

& `c` @ nurl_guard_mem_add *u base i span → i

& `c` @ nurl_guard_mem_del *u base → v

& `c` @ nurl_guard_code_add *u code i len *u stub → i

& `c` @ nurl_guard_code_del *u code → v

// Executable pages. On wasm32 alloc returns 0 and the runtime stays on the
// interpreter.
& `c` @ nurl_code_alloc i n → *u

& `c` @ nurl_code_seal *u p i n → i

& `c` @ nurl_code_free *u p i n → v

// The way back from nurl_code_seal: functions are packed into shared pages,
// so a page holding sealed code turns writable only while a neighbour is
// copied in, then executable again.
& `c` @ nurl_code_open *u p i n → i

: i PAGE 65536
: i PAGES_MOST 65536  // of a 32-bit memory

// The guard reservation: 4 GiB of index + 4 GiB of constant offset, the
// signed arithmetic generated code may do on them, and the widest access.
// Every address wasm32 can form from a masked index and a u32 offset lands
// inside it.
: i GUARD_SPAN 17179934720  // 2^34 + 65536

// … behind the globals' room, which the guest cannot address: an address of
// its own is 32 unsigned bits and an offset of as many more.
: i GUARD_FRONT 65536

// ── linear memory ───────────────────────────────────────────────

// A shared memory: reserved at its declared maximum, so that growing never
// moves it, and released with the last instance that holds it. `size` is how
// many bytes of it the guest has.
: LinShare { ( Arc ( Vec u ) ) mem Atomic size }

// The guest's memory. The block behind `p` holds at least `bytes` bytes, a
// whole number of pages, for as long as this lives: every function of this
// file relies on that, and none but them can write a field.
//   span > 0: p is a guarded reservation of that many bytes
//   sh: the memory of several threads (`bytes` is what this instance has
//       last seen of its size, which only grows)
//   else p is heap's data
raw : Lin { * u p i bytes i span ( Vec u ) heap ? LinShare sh }

% Drop Lin {
    // SAFETY: span is set by lin_new alone, with a reservation of exactly
    // that size around p which nothing else releases.
    unsafe @ drop Lin m → v {
        ? != 0 . m span {
            ( nurl_guard_mem_del . m p )
            ( nurl_vmem_release # *u - # i . m p GUARD_FRONT + GUARD_FRONT . m span )
        } {}
    }
}

// `pages` pages, zero-filled; a shared memory reserves `most`. `guard`: in
// a guarded reservation where the host has one to give.
// SAFETY: p and bytes come from the block made here, whose size is computed
// from the clamped page counts.
unsafe @ lin_new i pages i most b shared b guard → Lin {
    : i n * PAGE ? < pages 0 0 ? > pages PAGES_MOST PAGES_MOST pages
    ? shared {
        : i room * PAGE ? > most PAGES_MOST PAGES_MOST most
        : ( Arc ( Vec u ) ) mem ( arc_new [( Vec u )] ( vec_zeroed [u] ? > n room n room ) )
        : *u p ( vec_data [u] ( arc_get [( Vec u )] mem ) )
        ^ @ Lin { p n 0 ( vec_new [u] ) @ ?LinShare { T @ LinShare { mem ( atomic_new n ) } } }
    } {}
    ? guard {
        : i all + GUARD_FRONT GUARD_SPAN
        : *u r ( nurl_vmem_reserve all )
        ? != # i r 0 {
            : *u p # *u + # i r GUARD_FRONT
            ? & & == 0 ( nurl_vmem_commit r 0 GUARD_FRONT ) == 0 ( nurl_vmem_commit p 0 n ) == 0 ( nurl_guard_mem_add p GUARD_SPAN ) {
                ^ @ Lin { p n GUARD_SPAN ( vec_new [u] ) @ ?LinShare { F } }
            } {}
            ( nurl_vmem_release r all )
        } {}
    } {}
    : ( Vec u ) heap ( vec_zeroed [u] n )
    : *u p ( vec_data [u] heap )
    ^ @ Lin { p n 0 heap @ ?LinShare { F } }
}

@ lin_none → Lin { ^ ( lin_new 0 0 F F ) }

// What another thread needs to have the same memory; none when it is not a
// shared one.
@ lin_share Lin m → ?LinShare {
    ^ ?? . m sh {
        T x → @ ?LinShare { T ( lin_share_again x ) }
        F → @ ?LinShare { F }
    }
}

@ lin_share_again LinShare x → LinShare { ^ @ LinShare { ( arc_clone [( Vec u )] . x mem ) ( Atomic_share . x size ) } }

// SAFETY: a LinShare's vector never changes its length, and `size` is never
// more than that (lin_new, __lin_grow_shared).
unsafe @ lin_of_share sink LinShare x → Lin {
    : *u p ( vec_data [u] ( arc_get [( Vec u )] . x mem ) )
    : i n ( atomic_load . x size )
    ^ @ Lin { p n 0 ( vec_new [u] ) @ ?LinShare { T x } }
}

@ lin_shared inout Lin m → b { ^ ?? . m sh { T _ → T F → F } }

@ lin_guarded inout Lin m → b { ^ != 0 . m span }

// The memory's size now: another thread may have grown it.
// SAFETY: the atomic holds a size the shared block has room for.
unsafe @ lin_bytes inout Lin m → i {
    ?? . m sh { T x → { = . m bytes ( atomic_load . x size ) } F → {} }
    ^ . m bytes
}

// Is [ea, ea + n) inside? (Of a shared memory: inside what this instance
// has last seen of it.) No sum, which could wrap.
inline @ lin_has inout Lin m i ea i n → b { ^ & & >= ea 0 >= n 0 <= ea - . m bytes n }

// The n bytes at ea, 1, 2, 4 or 8, little-endian and zero-extended; 0 when
// they are not all inside. Put together from bytes, which the compiler turns
// into the one load the host has for it.
// SAFETY: lin_has says the n bytes are inside, and each arm reads n of them.
unsafe inline @ lin_load inout Lin m i ea i n → i {
    ? ! ( lin_has m ea n ) { ^ 0 } {}
    : *u q # *u + # i . m p ea
    ? == n 8 {
        : i lo | | # i . q 0 << # i . q 1 8 | << # i . q 2 16 << # i . q 3 24
        : i hi | | # i . q 4 << # i . q 5 8 | << # i . q 6 16 << # i . q 7 24
        ^ | lo << hi 32
    } {}
    ? == n 4 { ^ | | # i . q 0 << # i . q 1 8 | << # i . q 2 16 << # i . q 3 24 } {}
    ? == n 2 { ^ | # i . q 0 << # i . q 1 8 } {}
    ? == n 1 { ^ # i . q 0 } {}
    ^ 0
}

// The low n bytes of x to ea; nothing when they are not all inside. No byte
// beside them is written, so neighbouring stores of two threads are both
// seen.
// SAFETY: as lin_load.
unsafe inline @ lin_store inout Lin m i ea i n i x → v {
    ? ! ( lin_has m ea n ) { ^ v } {}
    : *u q # *u + # i . m p ea
    ? == n 8 {
        = . q 0 # u & x 255
        = . q 1 # u & >> x 8 255
        = . q 2 # u & >> x 16 255
        = . q 3 # u & >> x 24 255
        = . q 4 # u & >> x 32 255
        = . q 5 # u & >> x 40 255
        = . q 6 # u & >> x 48 255
        = . q 7 # u & >> x 56 255
        ^ v
    } {}
    ? == n 4 {
        = . q 0 # u & x 255
        = . q 1 # u & >> x 8 255
        = . q 2 # u & >> x 16 255
        = . q 3 # u & >> x 24 255
        ^ v
    } {}
    ? == n 2 { = . q 0 # u & x 255 = . q 1 # u & >> x 8 255 ^ v } {}
    ? == n 1 { = . q 0 # u & x 255 } {}
}

// memory.copy: overlapping ranges are fine. F, and nothing is written, when
// one is not inside.
// SAFETY: both ranges are checked.
unsafe @ lin_copy inout Lin m i dst i src i n → b {
    ? ! & ( lin_has m dst n ) ( lin_has m src n ) { ^ F } {}
    ? > n 0 { ( nurl_memmove # s + # i . m p dst # s + # i . m p src n ) } {}
    ^ T
}

// SAFETY: the range is checked.
unsafe @ lin_fill inout Lin m i dst i val i n → b {
    ? ! ( lin_has m dst n ) { ^ F } {}
    ? > n 0 { ( nurl_memset # s + # i . m p dst & val 255 n ) } {}
    ^ T
}

// All of src to dst.
// SAFETY: the target is checked, and src is as long as it says.
unsafe @ lin_put inout Lin m i dst ( Slice u ) src → b {
    : i n ( slice_len [u] src )
    ? ! ( lin_has m dst n ) { ^ F } {}
    ? > n 0 { ( nurl_memcpy # s + # i . m p dst # s ( slice_data [u] src ) n ) } {}
    ^ T
}

// The n bytes at src appended to out.
// SAFETY: the source is checked; the view of it ends with the statement.
unsafe @ lin_get inout Lin m i src i n ( Vec u ) out → b {
    ? ! ( lin_has m src n ) { ^ F } {}
    ? > n 0 { ( vec_extend [u] out ( vec_borrow_raw [u] # *u + # i . m p src n ) ) } {}
    ^ T
}

// The size in pages before the memory grew by `delta` of them, -1 when it
// may not have more than `most` or the host has none to give. The pages are
// zero.
// SAFETY: `bytes` goes up only behind the memory that holds them: committed
// pages of the reservation, which has room for PAGES_MOST, or the longer
// heap block, whose address may have changed.
unsafe @ lin_grow inout Lin m i delta i most → i {
    : i lim * PAGE ? < most PAGES_MOST most PAGES_MOST
    ? | < delta 0 > delta PAGES_MOST { ^ -1 } {}
    ?? . m sh {
        T x → {
            : i old ( __lin_grow_shared x * delta PAGE lim )
            = . m bytes ( atomic_load . x size )
            ^ old
        }
        F → {}
    }
    : i old . m bytes
    : i new + old * delta PAGE
    ? == delta 0 { ^ / old PAGE } {}
    ? > new lim { ^ -1 } {}
    ? != 0 . m span {
        ? != 0 ( nurl_vmem_commit . m p old new ) { ^ -1 } {}
    } {
        ? ! ( vec_resize_zeroed [u] . m heap new ) { ^ -1 } {}
        = . m p ( vec_data [u] . m heap )
    }
    = . m bytes new
    ^ / old PAGE
}

@ __lin_grow_shared LinShare x i more i lim → i {
    : i room ( vec_len [u] ( arc_get [( Vec u )] . x mem ) )
    ~ T {
        : i old ( atomic_load . x size )
        ? == more 0 { ^ / old PAGE } {}
        ? | > + old more lim > + old more room { ^ -1 } {}
        ? ( atomic_cas . x size old + old more ) { ^ / old PAGE } {}
    }
    ^ -1
}

// The address of byte 0, a number for generated code.
// SAFETY: makes a number of the address; whoever turns it into a pointer
// vouches for that.
unsafe inline @ lin_addr inout Lin m → i { ^ # i . m p }

// n bytes at off for a host call that takes an address; null when they are
// not all inside. The caller's part: the address is used for these n bytes
// and before the memory grows or goes.
// SAFETY: the range is checked.
raw @ lin_at inout Lin m i off i n → *u { ^ ? ( lin_has m off n ) # *u + # i . m p off # *u 0 }

// The words in front of a guarded memory, GUARD_FRONT bytes of them, none
// in front of another. The caller's part: the view goes before the memory
// does.
// SAFETY: lin_new committed them.
raw @ lin_front inout Lin m → ( Vec i ) {
    ? == 0 . m span { ^ ( vec_new [i] ) } {}
    ^ ( vec_borrow_raw [i] # *i - # i . m p GUARD_FRONT / GUARD_FRONT 8 )
}

// SAFETY: numbers, as lin_addr's.
unsafe @ words_addr ( Vec i ) v → i { ^ # i ( vec_data [i] v ) }

// SAFETY: a number, as lin_addr's.
unsafe @ bytes_addr ( Vec u ) v → i { ^ # i ( vec_data [u] v ) }

// ── the code arena ──────────────────────────────────────────────

// Compiled functions are packed into shared chunks instead of one mapping
// each: a page per function put every entry point at the same page offset, so
// the hot ones fought over the same L1i sets, and spread the code over an
// iTLB entry apiece.
//   at      address, size and kind (1: a reservation, committed as code
//           arrives; 0: executable memory) of each chunk
//   used    bytes handed out in the last
//   guarded the functions registered with the fault-to-trap handler
raw : Arena { ( Vec i ) at i used ( Vec i ) guarded }

% Drop Arena {
    // SAFETY: the lists hold what arena_room and arena_guard put there, each
    // mapping and each registration once. No code of the arena runs any more:
    // the instance that owns it is what runs it.
    unsafe @ drop Arena a → v {
        : ~ i k 0
        ~ < k ( vec_len [i] . a guarded ) { ( nurl_guard_code_del # *u ( vec_at [i] . a guarded k ) ) = k + k 1 }
        = k 0
        ~ < k ( vec_len [i] . a at ) {
            : *u p # *u ( vec_at [i] . a at k )
            : i n ( vec_at [i] . a at + k 1 )
            ? == 1 ( vec_at [i] . a at + k 2 ) { ( nurl_vmem_release p n ) } { ( nurl_code_free p n ) }
            = k + k 3
        }
    }
}

// SAFETY: an arena without a chunk.
unsafe @ arena_new → Arena { ^ @ Arena { ( vec_new [i] ) 0 ( vec_new [i] ) } }

: i ARENA_SPAN 1073741824
: i ARENA_CHUNK 1048576

@ __pg_lo i p → i { ^ & p -4096 }

@ __pg_hi i p → i { ^ & + p 4095 -4096 }

// The address of n bytes for code at a 64-byte boundary, 0 when the host has
// no executable memory.
// The first chunk is one 1 GiB reservation, so that every function is
// within a rel32 call of every other: separate mappings landed gigabytes
// apart (the guard memory's reservation between them) and left direct calls
// on their stubs.
// SAFETY: a chunk is listed with the size it was asked for with, and what
// is handed out lies inside the last one.
unsafe @ arena_room inout Arena a i n → i {
    ? | < n 0 > n ARENA_SPAN { ^ 0 } {}
    : i need & + n 63 -64
    ? == 0 ( vec_len [i] . a at ) {
        : *u r ( nurl_vmem_reserve ARENA_SPAN )
        ? != # i r 0 { ( __arena_chunk a # i r ARENA_SPAN 1 ) } {}
    } {}
    : i k - ( vec_len [i] . a at ) 3
    ? | < k 0 > + . a used need ( vec_at [i] . a at + k 1 ) {
        : i size ? > need ARENA_CHUNK ( __pg_hi need ) ARENA_CHUNK
        : *u p ( nurl_code_alloc size )
        ? == # i p 0 { ^ 0 } {}
        ( __arena_chunk a # i p size 0 )
    } {}
    : i p + ( vec_at [i] . a at - ( vec_len [i] . a at ) 3 ) . a used
    = . a used + . a used need
    ^ p
}

// The caller's part: `size` bytes at p are a mapping of its own.
// SAFETY: only lists it.
raw @ __arena_chunk inout Arena a i p i size i kind → v {
    ( vec_push [i] . a at p ) ( vec_push [i] . a at size ) ( vec_push [i] . a at kind )
    = . a used 0
}

// Do n bytes at address p lie in what the arena handed out?
@ __arena_has inout Arena a i p i n → b {
    : i nk ( vec_len [i] . a at )
    : ~ i k 0
    ~ < k nk {
        : i off - p ( vec_at [i] . a at k )
        : i end ? == + k 3 nk . a used ( vec_at [i] . a at + k 1 )
        ? & >= off 0 <= off - end n { ^ T } {}
        = k + k 3
    }
    ^ F
}

// `code` to address p of the arena, ready to run. The caller's part: it is
// code, whole, for the place it goes to, and p is room no code lives in.
// SAFETY: the range is inside the arena; its pages are open while it is
// written.
raw @ arena_put inout Arena a i p ( Vec u ) code → b {
    : i n ( vec_len [u] code )
    ? | == n 0 ! ( __arena_has a p n ) { ^ F } {}
    : i lo ( __pg_lo p )
    : i len - ( __pg_hi + p n ) lo
    ? != 0 ( nurl_code_open # *u lo len ) { ^ F } {}
    ( nurl_memcpy # s p # s ( vec_data [u] code ) n )
    ^ == 0 ( nurl_code_seal # *u lo len )
}

// Points the rel32 at address `site` to address `to`; F when that is out of
// its reach, and the site stays as it was. The caller's part: a call's or a
// jump's rel32 is at `site`, and `to` is an entry for it.
// SAFETY: as arena_put.
raw @ arena_link inout Arena a i site i to → b {
    : i rel - to + site 4
    ? | < rel -2147483648 > rel 2147483647 { ^ F } {}
    ? ! ( __arena_has a site 4 ) { ^ F } {}
    : i lo ( __pg_lo site )
    : i len - ( __pg_hi + site 4 ) lo
    ? != 0 ( nurl_code_open # *u lo len ) { ^ F } {}
    : *u q # *u site
    = . q 0 # u & rel 255
    = . q 1 # u & >> rel 8 255
    = . q 2 # u & >> rel 16 255
    = . q 3 # u & >> rel 24 255
    : i _r ( nurl_code_seal # *u lo len )
    ^ T
}

// An access past the guest's memory from the n bytes of code at p ends at
// address `stub`; F when the handler has no room for one more. The caller's
// part: `stub` is code of that function's that leaves it.
// SAFETY: only an address of the arena is registered, and its drop takes it
// out before the pages go.
raw @ arena_guard inout Arena a i p i n i stub → b {
    ? ! ( __arena_has a p n ) { ^ F } {}
    ? != 0 ( nurl_guard_code_add # *u p n # *u stub ) { ^ F } {}
    ( vec_push [i] . a guarded p )
    ^ T
}

// ── what the host says ──────────────────────────────────────────

& `c` @ nurl_code_trap_addr → i

& `c` @ nurl_guard_code_room → i

& `c` @ nurl_stack_left → i

// Where generated code goes to leave with a trap.
// SAFETY: a number; takes no memory.
unsafe @ trap_exit_addr → i { ^ ( nurl_code_trap_addr ) }

// Has the fault-to-trap handler room for one more function?
// SAFETY: a question; takes no memory.
unsafe @ guard_has_room → b { ^ != 0 ( nurl_guard_code_room ) }

// What is left of the stack this runs on, in bytes; 0 where the host cannot
// say.
// SAFETY: a question; takes no memory.
unsafe @ stack_left → i { ^ ( nurl_stack_left ) }
