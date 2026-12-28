// stdlib/std/set.nu — owned generic Set[E]
//
// Open addressing over the slots of stdlib/std/slots.nu, as HashMap[K V],
// without a values array. Same hash/eq closure-per-call convention as
// HashMap (NURL has no type-class dispatch).
//
// Direct implementation rather than a HashMap[T b] wrapper because the
// compiler's text-level pre-scan does not propagate struct instantiations
// through generic function bodies — Set[s] would need %HashMap__str__i1
// emitted from a literal `( HashMap s b )` in source, which we don't have.
//
// The control block is the table of slots itself (SlotTab: the elements, the
// state bytes and the counts).
//
// Resize policy: lazy first allocation at cap=8; rehash when
// (len + tombstones + 1) * 4 ≥ cap * 3 (≈75% load factor), which drops the
// tombstones, into twice the cap, or the same cap when the live elements
// fill at most half of it.
//
// Ownership:
//   set_new / set_with_cap → owned Set, dropped (with its elements) by its
//   owner at scope exit like a Vec (docs/MEMORY.md §7.6); set_free releases
//   early. An added element moves in; a removed one is dropped. For Set[s]
//   (raw string keys) the caller keeps the strings alive until removed.
//
// API:
//   ( set_new      [E] )                                   → ( Set E )
//   ( set_with_cap [E] n hash_fn )                         → ( Set E )
//   ( set_len      [E] s )                                 → i
//   ( set_cap      [E] s )                                 → i
//   ( set_is_empty [E] s )                                 → b
//   ( set_add      [E] s x hash_fn eq_fn )                 → b   (T = newly inserted, F = already there)
//   ( set_remove   [E] s x hash_fn eq_fn )                 → b   (T = removed, F = was absent)
//   ( set_contains [E] s x hash_fn eq_fn )                 → b
//   ( set_each     [E] s f )    f : (@ v E)                → v
//   ( set_fold     [E B] s init f )  f : (@ B B E)         → B
//   ( set_free     [E] s )                                 → v
//   ( set_free_with [E] s drop ) drop : (@ v E)            → v   (drop each element first)
//
// Use the same stock hash/eq as HashMap (`hash_string`/`eq_string`,
// `hash_int`/`eq_int`) — import `stdlib/std/hashmap.nu` alongside this
// file to get them; set.nu itself does not depend on it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/slots.nu`

// The handle owns the boxed table. Dropping the set drops its live keys; the
// record and its buffers (RawBlocks, which release themselves) go with the
// handle's field.

: Set [E] { ( Box SlotTab ) ctl }

// ── Internal helpers ────────────────────────────────────────────────

// __set_grow: rehash into a buffer with `target_cap` (rounded up to a
// power of two ≥ 8 ≥ target). Tombstones drop during rehash. The keys are
// copied bitwise into new buffers held by this frame, and the set takes
// them only once every key is in, as __map_grow does: whenever `hash_fn`
// runs (and may panic under a `recover`) the set is the set it was
// (AGORA-1063). The old buffers are released last.
@ __set_grow [E] * SlotTab c i target_cap ( @ i E ) hash_fn → v {
    : i cap ( alloc_grow_pow2 . c cap target_cap 8 )
    : RawBlock nkb ( raw_block_zero ( alloc_size Z E cap ) )
    : RawBlock nsb ( raw_block_zero cap )
    : *E old_keys # *E ( raw_block_ptr . c keys )
    : *E new_keys # *E ( raw_block_ptr nkb )
    : *u new_states # *u ( raw_block_ptr nsb )
    : i old_cap . c cap
    : *u old_states # *u ( raw_block_ptr . c states )
    : ~ i i 0
    ~ < i old_cap {
        ? >= # i . old_states i _SLOTS_FULL {
            // (the element moves, as a write-back: see __map_grow)
            : E k . old_keys i
            ( mem_put_back k )
            : i h ( hash_fn k )
            : i idx ( _slots_free new_states cap h )
            = . new_keys idx k
            = . new_states idx # u ( _slots_state h )
        } {}
        = i + i 1
    }
    // Commit: no call from here on.
    : RawBlock okb ( mem_replace [RawBlock] . c keys nkb )
    : RawBlock osb ( mem_replace [RawBlock] . c states nsb )
    = . c cap cap
    = . c tomb 0
}

@ __set_ctl_new → ( Box SlotTab ) {
    ^ ( box_new [SlotTab] @ SlotTab { @ RawBlock { # s 0 0 } @ RawBlock { # s 0 0 } 0 0 0 } )
}

// ── Constructors ────────────────────────────────────────────────────

@ set_new [E] → ( Set E ) {
    ^ @ ( Set E ) { ( __set_ctl_new ) }
}

@ set_with_cap [E] i n ( @ i E ) hash_fn → ( Set E ) {
    : ( Set E ) st @ ( Set E ) { ( __set_ctl_new ) }
    ? > n 0 { ( __set_grow [E] ( box_ptr [SlotTab] . st ctl ) n hash_fn ) } {}
    ^ st
}

// ── Inspectors ──────────────────────────────────────────────────────

@ set_len [E] ( Set E ) st → i {
    ^ . ( box_ptr [SlotTab] . st ctl ) len
}

@ set_cap [E] ( Set E ) st → i {
    ^ . ( box_ptr [SlotTab] . st ctl ) cap
}

@ set_is_empty [E] ( Set E ) st → b {
    ^ == . ( box_ptr [SlotTab] . st ctl ) len 0
}

// ── Mutation ────────────────────────────────────────────────────────

// Returns T if newly inserted, F if `x` was already present.
@ set_add [E] ( Set E ) st E key ( @ i E ) hash_fn ( @ b E E ) eq_fn → b {
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    ? == . c cap 0 { ( __set_grow [E] c 8 hash_fn ) } {}
    : i room ( _slots_room c )
    ? > room 0 { ( __set_grow [E] c room hash_fn ) } {}
    : i h ( hash_fn key )
    : i slot ( _slots_find [E E] c key h eq_fn )
    ? >= slot 0 { ^ F } {}
    : *E keys # *E ( raw_block_ptr . c keys )
    = . keys ( _slots_claim c h ) key
    ^ T
}

// Returns T if removed, F if `x` was absent.
@ set_remove [E] ( Set E ) st E key ( @ i E ) hash_fn ( @ b E E ) eq_fn → b {
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    ? == . c cap 0 { ^ F } {}
    : i slot ( _slots_find [E E] c key ( hash_fn key ) eq_fn )
    ? < slot 0 { ^ F } {}
    : *E keys # *E ( raw_block_ptr . c keys )
    // The stored element leaves with its slot.
    : E gone . keys slot
    ( mem_take gone )
    ( _slots_vacate c slot )
    ^ T
}

@ set_contains [E] ( Set E ) st E key ( @ i E ) hash_fn ( @ b E E ) eq_fn → b {
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    ? == . c cap 0 { ^ F } {}
    ^ >= ( _slots_find [E E] c key ( hash_fn key ) eq_fn ) 0
}

// ── Higher-order ────────────────────────────────────────────────────

@ set_each [E] ( Set E ) st ( @ v E ) f → v {
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    : i cap . c cap
    ? > cap 0 {
        : *E keys # *E ( raw_block_ptr . c keys )
        : *u states # *u ( raw_block_ptr . c states )
        : ~ i i 0
        ~ < i cap {
            ? >= # i . states i _SLOTS_FULL {
                ( f . keys i )
            } {}
            = i + i 1
        }
    } {}
}

@ set_fold [E B] ( Set E ) st B init ( @ B B E ) f → B {
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    : i cap . c cap
    : ~ B acc init
    ? > cap 0 {
        : *E keys # *E ( raw_block_ptr . c keys )
        : *u states # *u ( raw_block_ptr . c states )
        : ~ i i 0
        ~ < i cap {
            ? >= # i . states i _SLOTS_FULL {
                = acc ( f acc . keys i )
            } {}
            = i + i 1
        }
    } {}
    ^ acc
}

// ── Cleanup ─────────────────────────────────────────────────────────

// Release every element from slot `next` on; the set is empty when
// this returns. An element leaves the set — its slot a tombstone, the
// count down — before it is dropped, and `next` is moved past it: so
// whenever a destructor runs the set holds exactly the elements still to
// go, and calling this again with the same `next` releases those
// (stdlib/core/mem.nu, "A release a panic can go on with").
@ __set_release [E] * SlotTab c inout i next → v {
    : i cap . c cap
    : *E keys # *E ( raw_block_ptr . c keys )
    : *u states # *u ( raw_block_ptr . c states )
    : ~ i i next
    ~ < i cap {
        ? >= # i . states i _SLOTS_FULL {
            ( _slots_vacate c i )
            = next + i 1
            : E e . keys i
            ( mem_take e )
        } {}
        = i + i 1
    }
    = next cap
}

// A set whose release is under way, and the slot it has come to: what a
// panic out of an element's destructor finds in the journal, to go on with
// the elements after it.
: SetRelease [E] { * SlotTab c i next }

@ SetRelease_drop [E] sink ( SetRelease E ) r → v {
    : *SlotTab c . r c
    : ~ i next . r next
    ( mem_release_rest \ → v { ( __set_release [E] c next ) } )
}

// What dropping a set does (its owner does it at scope exit — docs/
// MEMORY.md §7.6): every live element is dropped (no work, and no loop,
// for elements that own nothing); the record and its buffers go with the
// handle's field. Where dropping an element may run code of the program's
// own, a destructor that panics does not end it: the elements after it
// are still dropped, each once (agora #659).
@ Set_drop [E] sink ( Set E ) st → v {
    ? ( box_is_null [SlotTab] . st ctl ) { ^ } {}
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    : i cap . c cap
    ? > cap 0 {
        ? ( mem_drop_runs_code [E] ) {
            : ~ ( SetRelease E ) rest @ ( SetRelease E ) { c 0 }
            ( __set_release [E] c . rest next )
            ( mem_forget rest )
        } {
            ? != 0 ( nurl_exiting ) { ^ } {}
            : *E keys # *E ( raw_block_ptr . c keys )
            : *u states # *u ( raw_block_ptr . c states )
            : ~ i i 0
            ~ < i cap {
                ? >= # i . states i _SLOTS_FULL {
                    : E e . keys i
                    ( mem_take e )
                } {}
                = i + i 1
            }
        }
    } {}
}

// What the reference-count cycle collector sees in a set (docs/MEMORY.md
// §7.7): every live element.
@ Set_trace [E] ( Set E ) st s vis → v {
    ( set_each [E] st \ E x → v { ( mem_trace [E] x vis ) } )
}

// The thread crossing's check (docs/MEMORY.md §6.5): every live element. (A
// loop, not set_each: a closure the check panics through would leak its
// environment, agora #131.)
@ Set_sendck [E] ( Set E ) st s what → v {
    : *SlotTab c ( box_ptr [SlotTab] . st ctl )
    : i cap . c cap
    ? > cap 0 {
        : *E keys # *E ( raw_block_ptr . c keys )
        : *u states # *u ( raw_block_ptr . c states )
        : ~ i i 0
        ~ < i cap {
            ? >= # i . states i _SLOTS_FULL {
                ( mem_send_check [E] . keys i what )
            } {}
            = i + i 1
        }
    } {}
}

// A copy that owns its own elements, at the same slot layout (no rehash).
@ Set_clone [E] ( Set E ) st → ( Set E ) {
    : *SlotTab sc ( box_ptr [SlotTab] . st ctl )
    : ( Set E ) out @ ( Set E ) { ( __set_ctl_new ) }
    : i cap . sc cap
    ? > cap 0 {
        : *SlotTab dc ( box_ptr [SlotTab] . out ctl )
        ( _slots_alike dc sc ( alloc_size Z E cap ) )
        : *E skeys # *E ( raw_block_ptr . sc keys )
        : *u sstates # *u ( raw_block_ptr . sc states )
        : *E dkeys # *E ( raw_block_ptr . dc keys )
        : *u dstates # *u ( raw_block_ptr . dc states )
        // A copy may run a library handle's own `_clone`, which may panic
        // under a `recover`: a slot is filled — what the copy's drop reads —
        // only once its element is stored, so a panic leaves a copy holding
        // exactly the elements it counts (AGORA-1063, as HashMap_clone).
        : ~ i i 0
        ~ < i cap {
            ? >= # i . sstates i _SLOTS_FULL {
                : E e . skeys i
                : E ce ( mem_dup e )
                = . dkeys i ce
                = . dstates i . sstates i
                = . dc len + . dc len 1
            } {}
            = i + i 1
        }
    } {}
    ^ out
}

// Early release: exactly what dropping `st` does (Set_drop).
@ set_free [E] sink ( Set E ) st → v {}

// Early release with a last look at every live element (see
// vec_free_with); then `st` goes as `set_free` releases it.
@ set_free_with [E] sink ( Set E ) st ( @ v E ) drop → v {
    ( set_each [E] st drop )
}

// ── Set algebra ─────────────────────────────────────────────────────
//
// Closures capture the output Set by value, but the captured ctl
// pointer references the same heap, so set_add through the captured
// handle mutates the same buffer the caller sees.
//
// All three return a fresh owned Set; caller calls set_free.
// Element bytes are bitwise-copied (same caveat as vec_map): safe for
// trivial element types (i, raw s, fat-ptr slices), unsafe for owned
// String / Vec / HashMap unless you also clone them.

// Closures below capture the output Set handle and the hash/eq closures
// — both are aggregate values which the compiler now stores in the env
// struct with their native LLVM type (no ptrtoint shimming).

// out = a ∪ b
@ set_union [E] ( Set E ) a ( Set E ) b ( @ i E ) hash_fn ( @ b E E ) eq_fn → ( Set E ) {
    : ( Set E ) out ( set_new [E] )
    : ( @ v E ) add_each \ E x → v { ( set_add [E] out x hash_fn eq_fn ) }
    ( set_each [E] a add_each )
    ( set_each [E] b add_each )
    ^ out
}

// out = a ∩ b
@ set_intersect [E] ( Set E ) a ( Set E ) b ( @ i E ) hash_fn ( @ b E E ) eq_fn → ( Set E ) {
    : ( Set E ) out ( set_new [E] )
    : ( @ v E ) keep_in_b \ E x → v {
        ? ( set_contains [E] b x hash_fn eq_fn )
        { ( set_add [E] out x hash_fn eq_fn ) }
        {}
    }
    ( set_each [E] a keep_in_b )
    ^ out
}

// out = a \ b   (elements in a but not b)
@ set_diff [E] ( Set E ) a ( Set E ) b ( @ i E ) hash_fn ( @ b E E ) eq_fn → ( Set E ) {
    : ( Set E ) out ( set_new [E] )
    : ( @ v E ) keep_not_in_b \ E x → v {
        ? ( set_contains [E] b x hash_fn eq_fn ) {} {
            ( set_add [E] out x hash_fn eq_fn )
        }
    }
    ( set_each [E] a keep_not_in_b )
    ^ out
}
