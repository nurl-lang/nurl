// stdlib/std/dict.nu — Dict[V]: values under text keys, in insertion order
//
// What a JSON object is made of. The entries lie in one Vec in the order
// their keys were first set, so walking a Dict is walking an array. Below
// thirty-two entries a key is found by comparing it with each; from there on
// through hash chains, which take no memory of their own: an entry's `link`
// is eight bytes beside its key.
//
// Chains. A Dict of n entries, n >= 32, has as many buckets as the largest
// power of two that is at most n, and entry k stands in for bucket k: the
// low half of its link names the first entry of that bucket, the high half the
// next entry of the chain entry k itself is on (both as position + 1, 0 for
// none). The links are made anew when n reaches a power of two, so setting n
// keys costs O(n).
//
// Hash. hash_untrusted_bytes (std/hash_keyed.nu): whoever sends the keys does
// not know the process's key, so cannot pick many that share a chain. In a
// process that has no key and gets no randomness for one, a Dict has no chains
// and compares every key, however many it has; bit 31 of an entry's link says
// that the Dict has them.
//
// Ownership: a Dict owns its keys and values and is dropped with them by its
// owner at scope exit, like a Vec (docs/MEMORY.md §7.6). A copy owns copies
// of both. `dict_get` and the three `…_at` lend. A key is not to be changed in
// place, as in any map: it would be looked for where its old bytes put it.
// Reading a Dict changes nothing in it, so threads that share a frozen one may
// read it at once.
//
// API:
//   ( dict_new          [V] )             → ( Dict V )
//   ( dict_from_entries [V] v )           → ( Dict V )   the entries as they are, equal keys too
//   ( dict_entry        [V] key val )     → ( DictEntry V )
//   ( dict_len          [V] d )           → i
//   ( dict_get          [V] d key )       → ? V          the first entry with that key
//   ( dict_has          [V] d key )       → b
//   ( dict_set          [V] d key val )   → b            T: a new key, at the end; F: replaced in place
//   ( dict_get_bytes    [V] d bytes )     → ? V          dict_get for a key as a ( Slice u )
//   ( dict_set_bytes    [V] d bytes val ) → b            dict_set for a key as a ( Slice u )
//   ( dict_add          [V] d key val )   → b            a String key, takes val; F: the key was there, nothing is changed
//   ( dict_key_at       [V] d k )         → String       the key of entry k, in order
//   ( dict_val_at       [V] d k )         → V            its value
//   ( dict_entry_at     [V] d k )         → ( DictEntry V )   both, with one check: `. e key`, `. e val`
//   ( dict_clone        [V] d )           → ( Dict V )

$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hash_keyed.nu`

: DictEntry [V] { String key i link V val }

: Dict [V] { ( Vec ( DictEntry V ) ) entries }

// ── Chains ──────────────────────────────────────────────────────────

// From this many entries on, chains. Below, comparing every key costs a lookup
// less than hashing each of them once costs a Dict that is read and looked into
// a few times.
: i _DICT_SCAN 32

// The bucket of a hash is its low bits: these.
@ _dict_mask i n → i { ^ # i >> # u64 -1 + ( nurl_clz n ) 1 }

// Where entry `k` lies: its link and its value are changed in place.
@ _dict_slot [V] ( Vec ( DictEntry V ) ) v i k → *( DictEntry V ) {
    ? >= # u64 k # u64 ( vec_len [( DictEntry V )] v ) { ( nurl_panic `dict: no such entry` ) } {}
    ^ # *( DictEntry V ) + # i ( vec_data [( DictEntry V )] v ) * k Z ( DictEntry V )
}

// A link: the half's position, and the bit that says there are chains.
: i _DICT_POS 0x7FFFFFFF
: i _DICT_ON 0x80000000

// May a Dict of `n` entries have chains? Not without a key for the process.
// Asked before the entry goes in: a Dict has no more than a link can name.
@ _dict_may_chain i n → b {
    ? > n _DICT_POS { ( nurl_panic `dict: more entries than a link can name` ) } {}
    ^ ( hash_untrusted_ready )
}

// Put the entries from `from` on into their chains; from 0, every link is
// made anew. From the last entry to the first, so that of equal keys the
// first is found first.
@ _dict_index [V] ( Vec ( DictEntry V ) ) v i from → v {
    : i n ( vec_len [( DictEntry V )] v )
    : i mask ( _dict_mask n )
    : ~ i k ? == from 0 0 n
    ~ < k n {
        : *( DictEntry V ) e ( _dict_slot [V] v k )
        = . e link _DICT_ON
        = k + k 1
    }
    ~ > k from {
        = k - k 1
        : *( DictEntry V ) e ( _dict_slot [V] v k )
        : i h ( hash_untrusted_bytes ( string_bytes . e key ) )
        : *( DictEntry V ) b ( _dict_slot [V] v & h mask )
        : i head & . b link _DICT_POS
        = . b link | & . b link -2147483648 + k 1
        = . e link | & . e link 0xFFFFFFFF << head 32
    }
}

// The number of the first entry whose key is `key`, or -1.
@ _dict_find [V] ( Dict V ) d ( Slice u ) key → i {
    : ( Vec ( DictEntry V ) ) v . d entries
    : i n ( vec_len [( DictEntry V )] v )
    ? | < n _DICT_SCAN == 0 & . ( vec_at [( DictEntry V )] v 0 ) link _DICT_ON {
        : ~ i k 0
        ~ < k n {
            : ( DictEntry V ) e ( vec_at [( DictEntry V )] v k )
            ? ( slice_bytes_eq ( string_bytes . e key ) key ) { ^ k } {}
            = k + k 1
        }
        ^ -1
    } {}
    : i h ( hash_untrusted_bytes key )
    : ( DictEntry V ) bucket ( vec_at [( DictEntry V )] v & h ( _dict_mask n ) )
    : ~ i at & . bucket link _DICT_POS
    ~ != at 0 {
        : ( DictEntry V ) e ( vec_at [( DictEntry V )] v - at 1 )
        ? ( slice_bytes_eq ( string_bytes . e key ) key ) { ^ - at 1 } {}
        = at & >> . e link 32 _DICT_POS
    }
    ^ -1
}

// ── Making one ──────────────────────────────────────────────────────

@ dict_new [V] → ( Dict V ) { ^ @ ( Dict V ) { ( vec_new [( DictEntry V )] ) } }

// A key is all of its bytes. One with a zero byte in it is no key that an `s`
// spells: `dict_get` and `dict_has` do not take it for the shorter one, and
// `dict_get_bytes` finds it.
@ dict_entry [V] sink String key sink V val → ( DictEntry V ) { ^ @ ( DictEntry V ) { key 0 val } }

// The Dict of the entries in `v`, taken as they are, equal keys included.
@ dict_from_entries [V] sink ( Vec ( DictEntry V ) ) v → ( Dict V ) {
    : i n ( vec_len [( DictEntry V )] v )
    ? >= n _DICT_SCAN { ? ( _dict_may_chain n ) { ( _dict_index [V] v 0 ) } {} } {}
    ^ @ ( Dict V ) { v }
}

// A Dict is a library handle: Dict_clone is what makes every copy of one,
// the compiler's own included. Its entries drop with its field, so the drop
// hook has nothing to add.
@ Dict_drop [V] sink ( Dict V ) d → v {}

// What the reference-count cycle collector sees in a Dict (docs/MEMORY.md
// §7.7), and what a crossing to another thread checks (§6.5): every value.
@ Dict_trace [V] ( Dict V ) d s vis → v {
    ( mem_trace [( Vec ( DictEntry V ) )] . d entries vis )
}

@ Dict_sendck [V] ( Dict V ) d s what → v {
    ( mem_send_check [( Vec ( DictEntry V ) )] . d entries what )
}

@ Dict_clone [V] ( Dict V ) d → ( Dict V ) {
    // (The links hold in the copy: its entries lie as these do.)
    ^ @ ( Dict V ) { ( mem_dup . d entries ) }
}

@ dict_clone [V] ( Dict V ) d → ( Dict V ) { ^ ( Dict_clone [V] d ) }

// ── Using one ───────────────────────────────────────────────────────

@ dict_len [V] ( Dict V ) d → i { ^ ( vec_len [( DictEntry V )] . d entries ) }

@ dict_entry_at [V] ( Dict V ) d i k → ( DictEntry V ) { ^ ( vec_at [( DictEntry V )] . d entries k ) }

@ dict_key_at [V] ( Dict V ) d i k → String { ^ . ( vec_at [( DictEntry V )] . d entries k ) key }

@ dict_val_at [V] ( Dict V ) d i k → V { ^ . ( vec_at [( DictEntry V )] . d entries k ) val }

@ dict_get [V] ( Dict V ) d s key → ?V {
    ^ ( dict_get_bytes [V] d ( slice_of_str key ) )
}

@ dict_get_bytes [V] ( Dict V ) d ( Slice u ) key → ?V {
    : i at ( _dict_find [V] d key )
    ? < at 0 { ^ @ ?V { F # V 0 } } {}
    : V val ( dict_val_at [V] d at )
    ^ @ ?V { T val }
}

@ dict_has [V] ( Dict V ) d s key → b { ^ >= ( _dict_find [V] d ( slice_of_str key ) ) 0 }

@ dict_set [V] ( Dict V ) d s key V val → b { ^ ( dict_set_bytes [V] d ( slice_of_str key ) val ) }

@ dict_set_bytes [V] ( Dict V ) d ( Slice u ) key V val → b {
    : ( Vec ( DictEntry V ) ) v . d entries
    : i at ( _dict_find [V] d key )
    ? >= at 0 {
        : *( DictEntry V ) e ( _dict_slot [V] v at )
        = . e val val
        ^ F
    } {}
    ( _dict_push [V] v ( dict_entry [V] ( string_from_slice key 0 . key len ) val ) )
    ^ T
}

@ dict_add [V] ( Dict V ) d String key sink V val → b {
    ? >= ( _dict_find [V] d ( string_bytes key ) ) 0 { ^ F } {}
    ( _dict_push [V] . d entries ( dict_entry [V] ( string_clone key ) val ) )
    ^ T
}

// A new entry, at the end.
@ _dict_push [V] ( Vec ( DictEntry V ) ) v sink ( DictEntry V ) added → v {
    // The links are made anew at every power of two; between two of them the
    // entry joins its chain, where there are chains.
    : i n + ( vec_len [( DictEntry V )] v ) 1
    : b anew & >= n _DICT_SCAN == & n - n 1 0
    : b chain ? anew ( _dict_may_chain n ) & > n _DICT_SCAN != 0 & . ( vec_at [( DictEntry V )] v 0 ) link _DICT_ON
    ( vec_push [( DictEntry V )] v added )
    ? chain { ( _dict_index [V] v ? anew 0 - n 1 ) } {}
}
