// stdlib/std/lru.nu — a fixed-capacity LRU (least-recently-used) cache.
//
// String keys → generic values `[V]`, backed by a HashMap (key → slot)
// plus an intrusive doubly-linked recency list over preallocated slot
// arrays. get / put / contains / remove are all O(1): the map locates
// the slot, the list moves it to the front (MRU) or drops the tail
// (LRU) on overflow. Slots are recycled through a free list, so a cache
// at capacity does no further allocation.
//
//   ( lru_new      [V] i cap )            → ( LruCache V )   cap >= 1
//   ( lru_len      [V] c )                → i
//   ( lru_cap      [V] c )                → i
//   ( lru_is_empty [V] c )                → b
//   ( lru_contains [V] c s key )          → b        (no reorder)
//   ( lru_peek     [V] c s key )          → ?V       borrow, no reorder
//   ( lru_get      [V] c s key )          → ?V       borrow, moves to MRU
//   ( lru_put      [V] c s key V val )    → ?V       displaced value (replaced
//                                                    or evicted), owned; None
//   ( lru_remove   [V] c s key )          → ?V       owned, or None
//   ( lru_pop_oldest [V] c )              → ?V       the LRU entry, owned; None when empty
//   ( lru_each     [V] c f )              → v        f:(@ v s V), MRU→LRU
//   ( lru_free     [V] c )                → v        early release (drops keys and values)
//   ( lru_free_with[V] c drop )           → v        drop:(@ v V) each value
//
// The cache OWNS a private copy of each key (duplicated on insert) and
// each value handed to `lru_put`, and drops them with its last owner.
// `lru_get` / `lru_peek` lend the stored value: releasing it is rejected,
// and a later `lru_put` or `lru_remove` (which may evict it) ends it
// (h313, h314). `lru_free_with` lends each value to a closure before the
// cache goes.

$ `stdlib/core/box.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`  // HashMap, map_*, eq_string
$ `stdlib/std/hash_keyed.nu`

// The cache's three control words: the head and tail slots (both -1 when
// empty) and the live count.
: LruCtl { i head i tail i count }

// meta boxes the control words (a Box, so changes survive the
// value-passed struct, as HashMap keeps its MapCtl). A Box always holds
// one LruCtl and cannot be built by a literal, so the words are read in
// place with no check: a raw `s ctl` field into a Vec's buffer was
// trusted for 24 bytes, and a literal could point it anywhere (the struct
// is generic, so it cannot be a `raw` one). A literal can still box any
// three numbers; every slot index is checked where it is used. The
// collections (keys/vals/prev/nxt) are slot-indexed arrays of length
// `cap`; `freelist` is a stack of unused slot indices.
: LruCache [V] {
    ( Box LruCtl ) meta
    i cap
    ( HashMap s i ) index
    ( Vec String ) keys
    ( Vec V ) vals
    ( Vec i ) prev
    ( Vec i ) nxt
    ( Vec i ) freelist
}

// The control words' address, fetched once an operation and handed to
// the helpers below.
@ __lru_ctl ( Box LruCtl ) m → *LruCtl { ^ ( box_ptr [LruCtl] m ) }

@ __lru_head * LruCtl ctl → i { ^ . ctl head }

@ __lru_tail * LruCtl ctl → i { ^ . ctl tail }

@ __lru_count * LruCtl ctl → i { ^ . ctl count }

@ __lru_set_head * LruCtl ctl i v → v { = . ctl head v }

@ __lru_set_tail * LruCtl ctl i v → v { = . ctl tail v }

@ __lru_set_count * LruCtl ctl i v → v { = . ctl count v }

@ __lru_gi ( Vec i ) v i idx → i {
    ^ ?? ( vec_get [i] v idx ) { T x → x F _ → -1 }
}

// ── index (HashMap) wrappers: the map key is the slot's owned-key
// bytes, hashed under the process's own key — what a cache is asked for is
// often a stranger's choice, and no order here follows the hash; hash/eq closures are non-capturing so creating them per call
// does not allocate. ──────────────────────────────────────────────────

@ __lru_idx_get ( HashMap s i ) index s key → ?i {
    : ( @ i s ) hf \ s str → i { ^ ( hash_untrusted str ) }
    : ( @ b s s ) ef \ s a s b → b { ^ ( eq_string a b ) }
    ^ ( map_get [s i] index key hf ef )
}

@ __lru_idx_set ( HashMap s i ) index s key i slot → v {
    : ( @ i s ) hf \ s str → i { ^ ( hash_untrusted str ) }
    : ( @ b s s ) ef \ s a s b → b { ^ ( eq_string a b ) }
    : ?i _old ( map_set [s i] index key slot hf ef )
    ?? _old { T _ → {} F _ → {} }
}

@ __lru_idx_remove ( HashMap s i ) index s key → v {
    : ( @ i s ) hf \ s str → i { ^ ( hash_untrusted str ) }
    : ( @ b s s ) ef \ s a s b → b { ^ ( eq_string a b ) }
    : ?i _old ( map_remove [s i] index key hf ef )
    ?? _old { T _ → {} F _ → {} }
}

// ── intrusive list ────────────────────────────────────────────────────

@ __lru_detach [V] ( LruCache V ) c * LruCtl ctl i slot → v {
    : i p ( __lru_gi . c prev slot )
    : i n ( __lru_gi . c nxt slot )
    ? >= p 0 { : b _a ( vec_set [i] . c nxt p n ) {} } { ( __lru_set_head ctl n ) }
    ? >= n 0 { : b _b ( vec_set [i] . c prev n p ) {} } { ( __lru_set_tail ctl p ) }
}

@ __lru_push_front [V] ( LruCache V ) c * LruCtl ctl i slot → v {
    : i h ( __lru_head ctl )
    : b _a ( vec_set [i] . c prev slot -1 )
    : b _b ( vec_set [i] . c nxt slot h )
    ? >= h 0 { : b _c ( vec_set [i] . c prev h slot ) {} } {}
    ( __lru_set_head ctl slot )
    ? < ( __lru_tail ctl ) 0 { ( __lru_set_tail ctl slot ) } {}
}

@ __lru_touch [V] ( LruCache V ) c i slot → v {
    : *LruCtl ctl ( __lru_ctl . c meta )
    ? == ( __lru_head ctl ) slot {} {
        ( __lru_detach [V] c ctl slot )
        ( __lru_push_front [V] c ctl slot )
    }
}

// ── construction / inspection ─────────────────────────────────────────

@ lru_new [V] i cap → ( LruCache V ) {
    : i c ? > cap 0 cap 1
    // The control words live in a Box the cache owns (dropped with it).
    : ( Box LruCtl ) meta ( box_new [LruCtl] @ LruCtl { -1 -1 0 } )
    // Key and value slots start empty (zero): storing into one drops what
    // it held, which for a never-used slot is nothing.
    : ( Vec String ) keys ( vec_zeroed [String] c )
    : ( Vec V ) vals ( vec_zeroed [V] c )
    : ( Vec i ) prev ( vec_with_cap [i] c )
    : ( Vec i ) nxt ( vec_with_cap [i] c )
    : b _p ( vec_set_len [i] prev c )
    : b _n ( vec_set_len [i] nxt c )
    : ( Vec i ) fl ( vec_with_cap [i] c )
    : ~ i k 0
    ~ < k c { ( vec_push [i] fl k ) = k + k 1 }
    : ( HashMap s i ) index ( map_new [s i] )
    ^ @ ( LruCache V ) { meta c index keys vals prev nxt fl }
}

@ lru_len [V] ( LruCache V ) c → i { ^ ( __lru_count ( __lru_ctl . c meta ) ) }

@ lru_cap [V] ( LruCache V ) c → i { ^ . c cap }

@ lru_is_empty [V] ( LruCache V ) c → b { ^ == ( __lru_count ( __lru_ctl . c meta ) ) 0 }

@ lru_contains [V] ( LruCache V ) c s key → b {
    ^ ?? ( __lru_idx_get . c index key ) { T _ → T F _ → F }
}

@ lru_peek [V] ( LruCache V ) c s key → ?V {
    ^ ?? ( __lru_idx_get . c index key ) {
        T slot → ( vec_get [V] . c vals slot )
        F _ → @ ?V { F }
    }
}

@ lru_get [V] ( LruCache V ) c s key → ?V {
    ^ ?? ( __lru_idx_get . c index key ) {
        T slot → {
            ( __lru_touch [V] c slot )
            ( vec_get [V] . c vals slot )
        }
        F _ → @ ?V { F }
    }
}

// Insert a brand-new key: evict the LRU entry first if at capacity,
// then claim a free slot. Returns the evicted value (owned) or None.
@ __lru_insert_new [V] ( LruCache V ) c s key V val → ?V {
    : *LruCtl ctl ( __lru_ctl . c meta )
    : ~ ? V evicted @ ?V { F }
    ? >= ( __lru_count ctl ) . c cap {
        : i t ( __lru_tail ctl )
        ? >= t 0 {
            // The slot gives its key and value up (it is reused below): taken
            // out, the slot left empty — the key is dropped here, the value
            // handed back.
            ?? ( vec_replace [String] . c keys t # String 0 ) {
                T tkey → ( __lru_idx_remove . c index ( string_data tkey ) )
                F _ → {}
            }
            = evicted ( vec_replace [V] . c vals t # V 0 )
            ( __lru_detach [V] c ctl t )
            ( vec_push [i] . c freelist t )
            ( __lru_set_count ctl - ( __lru_count ctl ) 1 )
        } {}
    } {}
    : i sl ?? ( vec_pop [i] . c freelist ) { T fs → fs F _ → -1 }
    ? >= sl 0 {
        : b _sk ( vec_set [String] . c keys sl ( string_from key ) )
        : b _sv ( vec_set [V] . c vals sl val )
        // The index's key is a view of the slot's own key string, taken
        // from the slot that owns it. It stays valid because an index
        // entry is always removed before its slot's key is replaced or the
        // cache released (__lru_insert_new's eviction, lru_remove).
        ?? ( vec_get [String] . c keys sl ) {
            T kc → { ( __lru_idx_set . c index ( string_data kc ) sl ) }
            F _ → {}
        }
        ( __lru_push_front [V] c ctl sl )
        ( __lru_set_count ctl + ( __lru_count ctl ) 1 )
    } {}
    ^ evicted
}

@ lru_put [V] ( LruCache V ) c s key V val → ?V {
    ^ ?? ( __lru_idx_get . c index key ) {
        T slot → {
            : ?V old ( vec_replace [V] . c vals slot val )
            ( __lru_touch [V] c slot )
            old
        }
        F _ → ( __lru_insert_new [V] c key val )
    }
}

@ lru_remove [V] ( LruCache V ) c s key → ?V {
    : *LruCtl ctl ( __lru_ctl . c meta )
    ^ ?? ( __lru_idx_get . c index key ) {
        T slot → {
            // The slot gives its key and value up, as an eviction does: the
            // key is dropped here, the value handed back.
            ?? ( vec_replace [String] . c keys slot # String 0 ) {
                T k → ( __lru_idx_remove . c index ( string_data k ) )
                F _ → {}
            }
            : ?V val ( vec_replace [V] . c vals slot # V 0 )
            ( __lru_detach [V] c ctl slot )
            ( vec_push [i] . c freelist slot )
            ( __lru_set_count ctl - ( __lru_count ctl ) 1 )
            val
        }
        F _ → @ ?V { F }
    }
}

// The least recently used entry, taken out (its value owned), or None
// when the cache is empty: for a cache that keeps a budget of its own (a
// byte count) beside the entry count, and evicts until it holds.
@ lru_pop_oldest [V] ( LruCache V ) c → ?V {
    : *LruCtl ctl ( __lru_ctl . c meta )
    : i t ( __lru_tail ctl )
    ? < t 0 { ^ @ ?V { F } } {}
    // (as an eviction: the key dropped here, the value handed back)
    ?? ( vec_replace [String] . c keys t # String 0 ) {
        T k → ( __lru_idx_remove . c index ( string_data k ) )
        F _ → {}
    }
    : ?V val ( vec_replace [V] . c vals t # V 0 )
    ( __lru_detach [V] c ctl t )
    ( vec_push [i] . c freelist t )
    ( __lru_set_count ctl - ( __lru_count ctl ) 1 )
    ^ val
}

// Visit live entries most-recent first.
@ lru_each [V] ( LruCache V ) c ( @ v s V ) f → v {
    : ~ i cur ( __lru_head ( __lru_ctl . c meta ) )
    ~ >= cur 0 {
        : i nextc ( __lru_gi . c nxt cur )
        ?? ( vec_get [String] . c keys cur ) {
            T k → {
                ?? ( vec_get [V] . c vals cur ) { T v → ( f ( string_data k ) v ) F _ → {} }
            }
            F _ → {}
        }
        = cur nextc
    }
}

// Early release: exactly what dropping `c` does — the key and value
// arrays drop their (live) entries.
@ lru_free [V] sink ( LruCache V ) c → v {}

// Early release with a last look at every live value (see vec_free_with);
// then `c` goes as `lru_free` releases it, values included.
@ lru_free_with [V] sink ( LruCache V ) c ( @ v V ) drop → v {
    : ~ i cur ( __lru_head ( __lru_ctl . c meta ) )
    ~ >= cur 0 {
        : i nx ( __lru_gi . c nxt cur )
        ?? ( vec_get [V] . c vals cur ) { T v → ( drop v ) F _ → {} }
        = cur nx
    }
}
