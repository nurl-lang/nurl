// stdlib/std/slots.nu — the slots of a hash table: where a key's hash looks
// for it, and what each slot's state byte says. HashMap and Set are built
// on it.
//
// Open addressing over a power-of-two capacity of at least 8, one state
// byte per slot:
//   0          empty
//   1          a tombstone (its entry was removed)
//   128 | tag  occupied; the tag is seven bits of the key's mixed hash
//
// A key is looked for at its home first, the slot its hash's low bits name;
// then in the home's group of eight slots, whose state bytes are read as one
// word; then in one group after another, a step apart that comes from every
// bit of the hash. So keys whose hashes fill the low bits evenly (0, 1, 2, …
// under `hash_int`) are each at home, one probe away; keys that share a few
// low bits meet in one cache line; and keys that share them all (page
// addresses, ids shifted left, doubles) part at the first step. The step is
// odd, so the groups of a probe are all of them, each once
// (formal/B/Map.lean: `slotAt_covers`).
//
// A key itself is read only where the state byte carries its tag: about
// once per lookup, however long the probe.
//
// The functions are the containers' own (`_slots_`): they take a table whose
// owner keeps it alive. Only `_slots_find` is generic; what does not look at
// a key is compiled once.

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`

// A table without its values: the keys and the state bytes (blocks that
// release themselves), the live count, the capacity (0: no storage yet) and
// the count of tombstones. With storage, it always has an empty slot.
: SlotTab { RawBlock keys RawBlock states i len i cap i tomb }

// The state bytes from this one on are those of occupied slots.
: i _SLOTS_FULL 128

// Eight state bytes in a word: 1 in each, 128 in each.
: i _SLOTS_ONES 72340172838076673
: i _SLOTS_HIGH -9187201950435737472

// The state byte of an occupied slot whose key hashes to `h`.
inline @ _slots_state i h → i { ^ | _SLOTS_FULL & >> * h -7046029254386353131 57 127 }

// The step between the groups of a probe: odd, and from every bit of the
// hash (a multiplication carries bits up only, so the high half is folded
// down and multiplied up again).
inline @ _slots_step i h → i {
    : i m * h -7046029254386353131  // 0x9E3779B97F4A7C15
    ^ | 1 >> * ^^ m # i >> # u64 m 32 -49064778989728563 35  // 0xff51afd7ed558ccd
}

// The slot of the lowest marked byte of the group `g`.
inline @ __slots_at i g i marks → i {
    ^ + << g 3 >> # i ( nurl_ctz # u64 marks ) 3
}

// Where the key `q` is, in a table with storage whose keys `eq` compares
// with it (`h` is its hash), or -1.
@ _slots_find [K Q] * SlotTab t Q q i h ( @ b K Q ) eq → i {
    : *K keys # *K ( raw_block_ptr . t keys )
    : i home & h - . t cap 1
    : i st # i . # *u ( raw_block_ptr . t states ) home
    ? == st 0 { ^ -1 } {}
    ? == st ( _slots_state h ) {
        : K k . keys home
        ? ( eq k q ) { ^ home } {}
    } {}
    : ~ i at -1
    ~ T {
        = at ( __slots_next t h at )
        ? < at 0 { ^ -1 } {}
        : K k . keys at
        ? ( eq k q ) { ^ at } {}
    }
}

// The next slot of the probe of `h`, from its home's group on, whose state
// byte is that of `h`; or -1 when an empty slot comes first. `after` is the
// slot answered last, -1 at the start.
@ __slots_next * SlotTab t i h i after → i {
    : *i words # *i ( raw_block_ptr . t states )
    : i last - >> . t cap 3 1
    : i want * _SLOTS_ONES ( _slots_state h )
    : ~ i g ? < after 0 & >> h 3 last >> after 3
    : ~ i unseen ? < after 0 -1 << -2 | << & after 7 3 7
    ~ T {
        : i w . words g
        : i none & & ^^ w -1 ^^ << w 7 -1 _SLOTS_HIGH
        // A byte equal to the wanted state turns 0, and the subtraction
        // marks it (and may mark a byte after it that differs in one bit:
        // another occupied slot, whose key then differs). Only the bytes up
        // to the first empty one count, as if read one by one.
        : i x ^^ w want
        : i hits & & & & - x _SLOTS_ONES ^^ x -1 _SLOTS_HIGH ^^ none - none 1 unseen
        ? != hits 0 { ^ ( __slots_at g hits ) } {}
        ? != none 0 { ^ -1 } {}
        = unseen -1
        = g & + g ( _slots_step h ) last
    }
}

// The first slot of the probe of `h` that holds no key, empty or a
// tombstone, in the states of a table of `cap` slots: where a key that is
// not in the table goes.
@ _slots_free * u states i cap i h → i {
    : i home & h - cap 1
    ? < # i . states home _SLOTS_FULL { ^ home } {}
    : *i words # *i states
    : i last - >> cap 3 1
    : ~ i g & >> h 3 last
    : ~ i open & ^^ . words g -1 _SLOTS_HIGH
    ~ == open 0 {
        = g & + g ( _slots_step h ) last
        = open & ^^ . words g -1 _SLOTS_HIGH
    }
    ^ ( __slots_at g open )
}

// The slot of a new entry whose key hashes to `h`, now occupied and
// counted: the caller stores the key (and its value) before anything else
// runs.
@ _slots_claim * SlotTab t i h → i {
    : *u states # *u ( raw_block_ptr . t states )
    : i at ( _slots_free states . t cap h )
    ? == # i . states at 1 { = . t tomb - . t tomb 1 } {}
    = . states at # u ( _slots_state h )
    = . t len + . t len 1
    ^ at
}

// The entry of slot `at` leaves the table: a tombstone in its place.
@ _slots_vacate * SlotTab t i at → v {
    : *u states # *u ( raw_block_ptr . t states )
    = . states at # u 1
    = . t len - . t len 1
    = . t tomb + . t tomb 1
}

// The capacity a table with storage grows to before one more entry goes in,
// or 0 while there is room. Once three quarters of the slots would be in
// use it is twice the size only when the live entries need it: when they
// would fill no more than half the table it is the same size, which clears
// the tombstones, so a table whose entries come and go (a cache, a
// connection table) stays the size its entries need.
@ _slots_room * SlotTab t → i {
    : i cap . t cap
    ? < * + + . t len . t tomb 1 4 * cap 3 { ^ 0 } {}
    ^ ? <= * + . t len 1 2 cap cap * cap 2
}

// `t`, empty, becomes a table laid out as `src` with its keys (`key_bytes`
// in all) still to come: the same capacity and the same tombstones, so every
// key goes in the slot it has in `src`.
@ _slots_alike * SlotTab t * SlotTab src i key_bytes → v {
    : i cap . src cap
    = . t keys ( raw_block_zero key_bytes )
    = . t states ( raw_block_zero cap )
    : *i from # *i ( raw_block_ptr . src states )
    : *i to # *i ( raw_block_ptr . t states )
    : ~ i g 0
    ~ < << g 3 cap {
        // (a tombstone's bit: an occupied slot may carry it too until its
        // entry comes)
        = . to g & . from g _SLOTS_ONES
        = g + g 1
    }
    = . t cap cap
    = . t tomb . src tomb
}
