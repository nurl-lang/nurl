// stdlib/std/btree.nu — owned generic ordered map, B-tree backed.
//
// The write-optimized sibling of std/ordmap.nu: same comparator
// convention and API shape, but O(log n) insert/remove instead of the
// flat map's O(n) shifts. Use OrdMap for small/medium maps (simpler,
// cache-friendly); switch here when write volume on a large map is the
// bottleneck. Per-node subtree sizes give O(log n) `key_at`/`val_at`
// (order statistics), so ordered indexed iteration works exactly like
// OrdMap's.
//
// Classic B-tree of minimum degree t = 8: every node holds 7..15 keys
// (root 1..15) and leaf nodes sit at one depth. Insert splits full
// nodes on the way down; remove borrows/merges under-full nodes on the
// way down (CLRS shape), so neither ever backtracks.
//
// Ordering is decided by a key comparator `cmp : (@ i K K)` passed to
// every keyed call (sort_by convention): `cmp a b` < 0 / 0 / > 0. Use
// the SAME comparator for a map's whole lifetime.
//
//   ( btree_new       [K V] )              → ( BTree K V )
//   ( btree_len       [K V] m )            → i
//   ( btree_is_empty  [K V] m )            → b
//   ( btree_get       [K V] m k cmp )      → ? V
//   ( btree_set       [K V] m k v cmp )    → ? V   Some(prev) on replace
//   ( btree_remove    [K V] m k cmp )      → ? V   Some(val) if removed
//   ( btree_contains  [K V] m k cmp )      → b
//   ( btree_key_at    [K V] m i )          → ? K   i-th smallest key
//   ( btree_val_at    [K V] m i )          → ? V   its value
//   ( btree_min_key   [K V] m )            → ? K
//   ( btree_max_key   [K V] m )            → ? K
//   ( btree_key_from  [K V] m k cmp )      → ? K   the smallest key >= k
//   ( btree_each      [K V] m f )          → v     f:(@ v K V), in order
//   ( btree_free      [K V] m )            → v     drops every entry
//   ( btree_free_with [K V] m dk dv )      → v     dk:(@ v K) dv:(@ v V)
//
// Ownership: a tree owns its keys and values and is dropped with them by
// its owner at scope exit, like a Vec (docs/MEMORY.md §7.6); btree_free
// releases early. btree_set moves `k` and `v` in (on REPLACE the existing
// equal key stays and the passed-in `k` is dropped) and hands a replaced
// value back owned; btree_remove drops the key and hands the value back.
//
// Node layout (a BtNode in a Box, read as i64 words via nurl_peek/poke):
//   word 0: keys ptr   (*K, capacity 15)              — the keys block
//   word 2: vals ptr   (*V, capacity 15)              — the vals block
//   word 4: kids ptr   (16 ( Box BtNode ); leaf → none) — the kids block
//   word 6: nkeys
//   word 7: leaf flag  (1 = leaf)
//   word 8: size       (total entries in this subtree)
// Tree control block: the root node's box (null = empty) and len.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/box.nu`

: BtNode {
    RawBlock keys
    RawBlock vals
    RawBlock kids  // a leaf's is empty
    i nkeys
    i leaf
    i size
}

: BtCtl {
    ( Box BtNode ) root  // null in an empty tree
    i len
}

: BTree [K V] { ( Box BtCtl ) ctl }

: i BT_MAXK 15  // 2t-1 keys
: i BT_MINK 7  // t-1
: i BT_DEG 8  // t

// ── node primitives ─────────────────────────────────────────────────

// A node is a BtNode in a Box: its keys, values and kids are blocks of
// their own, so the node frees them when it goes. A kid slot holds the
// kid's Box: the root's box is the tree record's field and every other
// node is owned by its parent's slot, so a node a merge or a root shrink
// gives up is taken out of its slot and dropped like any value — nothing
// here releases memory by hand. Moving a kid between slots moves its box
// (the slot it left is dead). (Small separate blocks, not one per node:
// a node-sized block freed beside others coalesces into runs large
// enough that malloc then consolidates every small free chunk.)
@ __bt_node_new [K V] i leaf → ( Box BtNode ) {
    // (no slot is read before it is written: a node reads only its
    // first nkeys entries and nkeys + 1 kids)
    : RawBlock kb ( raw_block * Z K BT_MAXK )
    : RawBlock vb ( raw_block * Z V BT_MAXK )
    ? == leaf 1 { ^ ( box_new [BtNode] @ BtNode { kb vb @ RawBlock { # s 0 0 } 0 leaf 0 } ) } {}
    ^ ( box_new [BtNode] @ BtNode { kb vb ( raw_block * 8 + BT_MAXK 1 ) 0 leaf 0 } )
}

@ __bt_nkeys s n → i { ^ ( nurl_peek n 6 ) }

@ __bt_leaf s n → b { ^ == ( nurl_peek n 7 ) 1 }

@ __bt_size s n → i { ^ ( nurl_peek n 8 ) }

@ __bt_kid s n i idx → s {
    : *i kp # *i ( nurl_peek n 4 )
    ^ # s . kp idx
}

// Move the kid in slot si of `src` to slot di of `dst`.
@ __bt_move_kid s dst i di s src i si → v {
    : *i dp # *i ( nurl_peek dst 4 )
    : *i sp # *i ( nurl_peek src 4 )
    = . dp di . sp si
}

// Put a new node's block into slot idx of `n`.
@ __bt_put_kid s n i idx ( Box BtNode ) blk → v {
    : *( Box BtNode ) kp # *( Box BtNode ) ( nurl_peek n 4 )
    = . kp idx blk
}

// Take the block in slot idx of `n` out (the slot is left empty).
@ __bt_take_kid s n i idx → ( Box BtNode ) {
    : *( Box BtNode ) kp # *( Box BtNode ) ( nurl_peek n 4 )
    : ( Box BtNode ) blk . kp idx
    ( mem_take blk )
    ^ blk
}

// Recompute slot 5 from nkeys + child sizes (used after split/merge).
@ __bt_recount s n → v {
    : ~ i total ( __bt_nkeys n )
    ? ( __bt_leaf n ) {} {
        : i nk ( __bt_nkeys n )
        : ~ i c 0
        ~ <= c nk { = total + total ( __bt_size ( __bt_kid n c ) ) = c + c 1 }
    }
    ( nurl_poke n 8 total )
}

// ── construction / size ─────────────────────────────────────────────

@ btree_new [K V] → ( BTree K V ) {
    ^ @ ( BTree K V ) { ( box_new [BtCtl] @ BtCtl { ( box_null [BtNode] ) 0 } ) }
}

@ btree_len [K V] ( BTree K V ) m → i { ^ . ( box_ptr [BtCtl] . m ctl ) len }

@ btree_is_empty [K V] ( BTree K V ) m → b { ^ == ( btree_len [K V] m ) 0 }

// ── search ──────────────────────────────────────────────────────────

// Index of the first key in `n` that is >= k (0..nkeys).
@ __bt_lower [K V] s n K k ( @ i K K ) cmp → i {
    : *K kp # *K ( nurl_peek n 0 )
    : i nk ( __bt_nkeys n )
    : ~ i lo 0
    : ~ i hi nk
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( cmp . kp mid k ) 0 { = lo + mid 1 } { = hi mid }
    }
    ^ lo
}

@ btree_get [K V] ( BTree K V ) m K k ( @ i K K ) cmp → ?V {
    : ~ s n # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    ~ != 0 # i n {
        : i pos ( __bt_lower [K V] n k cmp )
        : *K kp # *K ( nurl_peek n 0 )
        ? & < pos ( __bt_nkeys n ) == ( cmp . kp pos k ) 0 {
            : *V vp # *V ( nurl_peek n 2 )
            ^ @ ?V { T . vp pos }
        } {}
        ? ( __bt_leaf n ) { ^ @ ?V { F } } {}
        = n ( __bt_kid n pos )
    }
    ^ @ ?V { F }
}

@ btree_contains [K V] ( BTree K V ) m K k ( @ i K K ) cmp → b {
    : ?V r ( btree_get [K V] m k cmp )
    ^ ?? r { T _ → T F → F }
}

// The smallest key that is not below `k`, whether `k` is there or not: where
// a walk over a range of keys starts, and the first of several that share a
// prefix.
@ btree_key_from [K V] ( BTree K V ) m K k ( @ i K K ) cmp → ?K {
    : ~ s n # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    : ~ s at # s 0  // the node of the best key so far, and its place there
    : ~ i best 0
    ~ != 0 # i n {
        : i pos ( __bt_lower [K V] n k cmp )
        ? < pos ( __bt_nkeys n ) { = at n = best pos } {}
        = n ? ( __bt_leaf n ) # s 0 ( __bt_kid n pos )
    }
    ? == 0 # i at { ^ @ ?K { F } } {}
    : *K kp # *K ( nurl_peek at 0 )
    ^ @ ?K { T . kp best }
}

// ── insert ──────────────────────────────────────────────────────────

// Split the full child `c` (at child index ci of parent `p`): median key
// moves up into p, right half moves into a fresh sibling.
@ __bt_split_child [K V] s p i ci s c → v {
    : i leaf ? ( __bt_leaf c ) 1 0
    : ( Box BtNode ) rblk ( __bt_node_new [K V] leaf )
    : s right # s ( box_ptr [BtNode] rblk )
    : *K ck # *K ( nurl_peek c 0 )
    : *V cv # *V ( nurl_peek c 2 )
    : *K rk # *K ( nurl_peek right 0 )
    : *V rv # *V ( nurl_peek right 2 )
    // right gets keys t..2t-2 (7 of them)
    : ~ i j 0
    ~ < j BT_MINK {
        = . rk j . ck + j BT_DEG
        = . rv j . cv + j BT_DEG
        = j + j 1
    }
    ? == leaf 1 {} {
        : ~ i j2 0
        ~ <= j2 BT_MINK {
            ( __bt_move_kid right j2 c + j2 BT_DEG )
            = j2 + j2 1
        }
    }
    ( nurl_poke right 6 BT_MINK )
    ( nurl_poke c 6 BT_MINK )
    // shift parent kids right of ci, insert `right` at ci+1
    : i pn ( __bt_nkeys p )
    : ~ i kk pn
    ~ > kk ci {
        ( __bt_move_kid p + kk 1 p kk )
        = kk - kk 1
    }
    ( __bt_put_kid p + ci 1 rblk )
    // shift parent keys/vals right of ci, lift c's median (index t-1)
    : *K pk # *K ( nurl_peek p 0 )
    : *V pv # *V ( nurl_peek p 2 )
    : ~ i mm pn
    ~ > mm ci {
        = . pk mm . pk - mm 1
        = . pv mm . pv - mm 1
        = mm - mm 1
    }
    = . pk ci . ck BT_MINK
    = . pv ci . cv BT_MINK
    ( nurl_poke p 6 + pn 1 )
    ( __bt_recount c )
    ( __bt_recount right )
}

// Insert into the non-full subtree rooted at `n`. Returns Some(prev) on
// replace, None on fresh insert (caller bumps len + path sizes).
@ __bt_insert_nonfull [K V] s n K k V v ( @ i K K ) cmp → ?V {
    : i pos ( __bt_lower [K V] n k cmp )
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    : i nk ( __bt_nkeys n )
    ? & < pos nk == ( cmp . kp pos k ) 0 {
        // The old value leaves the tree: the caller owns it. The stored
        // key stays; the passed one is dropped here (the block's end), with
        // the old value still this frame's own — a key whose destructor
        // panics leaves it to the unwind (agora #659).
        : V prev . vp pos
        ( mem_take prev )
        = . vp pos v
        { : K passed k }
        ^ @ ?V { T prev }
    } {}
    ? ( __bt_leaf n ) {
        : ~ i j nk
        ~ > j pos {
            = . kp j . kp - j 1
            = . vp j . vp - j 1
            = j - j 1
        }
        = . kp pos k
        = . vp pos v
        ( nurl_poke n 6 + nk 1 )
        ( nurl_poke n 8 + ( __bt_size n ) 1 )
        ^ @ ?V { F }
    } {}
    : ~ i ci pos
    : ~ s c ( __bt_kid n ci )
    ? == ( __bt_nkeys c ) BT_MAXK {
        ( __bt_split_child [K V] n ci c )
        // after the lift, re-test against the lifted key
        : *K kp2 # *K ( nurl_peek n 0 )
        : i cr ( cmp . kp2 ci k )
        ? == cr 0 {
            : *V vp2 # *V ( nurl_peek n 2 )
            : V prev . vp2 ci
            ( mem_take prev )
            = . vp2 ci v
            { : K passed k }
            ^ @ ?V { T prev }
        } {}
        ? < cr 0 { = ci + ci 1 } {}
        = c ( __bt_kid n ci )
    } {}
    : ?V r ( __bt_insert_nonfull [K V] c k v cmp )
    ?? r {
        T prev → { ^ @ ?V { T prev } }
        F _ → {
            ( nurl_poke n 8 + ( __bt_size n ) 1 )
            ^ @ ?V { F }
        }
    }
}

@ btree_set [K V] ( BTree K V ) m K k V v ( @ i K K ) cmp → ?V {
    : *BtCtl c ( box_ptr [BtCtl] . m ctl )
    : ~ s root # s ( box_ptr [BtNode] . c root )
    ? == 0 # i root {
        = . c root ( __bt_node_new [K V] 1 )
        = root # s ( box_ptr [BtNode] . c root )
    } {}
    ? == ( __bt_nkeys root ) BT_MAXK {
        : ( Box BtNode ) nrb ( __bt_node_new [K V] 0 )
        : s nr # s ( box_ptr [BtNode] nrb )
        : ( Box BtNode ) old . c root
        ( mem_take old )
        ( __bt_put_kid nr 0 old )
        = . c root nrb
        ( __bt_recount nr )
        ( __bt_split_child [K V] nr 0 root )
        = root nr
    } {}
    : ?V r ( __bt_insert_nonfull [K V] root k v cmp )
    ?? r {
        T prev → { ^ @ ?V { T prev } }
        F _ → {
            = . c len + . c len 1
            ^ @ ?V { F }
        }
    }
}

// ── order statistics / min / max ────────────────────────────────────

@ btree_key_at [K V] ( BTree K V ) m i want → ?K {
    ? | < want 0 >= want ( btree_len [K V] m ) { ^ @ ?K { F } } {}
    : ~ s n # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    : ~ i idx want
    : ~ b going T
    ~ going {
        : *K kp # *K ( nurl_peek n 0 )
        : i nk ( __bt_nkeys n )
        ? ( __bt_leaf n ) { ^ @ ?K { T . kp idx } } {}
        : ~ i c 0
        : ~ b stepped F
        ~ & <= c nk ! stepped {
            : i csz ( __bt_size ( __bt_kid n c ) )
            ? < idx csz { = n ( __bt_kid n c ) = stepped T } {
                = idx - idx csz
                ? & == stepped F < c nk {
                    ? == idx 0 { ^ @ ?K { T . kp c } } {}
                    = idx - idx 1
                } {}
                = c + c 1
            }
        }
    }
    ^ @ ?K { F }
}

@ btree_val_at [K V] ( BTree K V ) m i want → ?V {
    ? | < want 0 >= want ( btree_len [K V] m ) { ^ @ ?V { F } } {}
    : ~ s n # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    : ~ i idx want
    : ~ b going T
    ~ going {
        : *V vp # *V ( nurl_peek n 2 )
        : i nk ( __bt_nkeys n )
        ? ( __bt_leaf n ) { ^ @ ?V { T . vp idx } } {}
        : ~ i c 0
        : ~ b stepped F
        ~ & <= c nk ! stepped {
            : i csz ( __bt_size ( __bt_kid n c ) )
            ? < idx csz { = n ( __bt_kid n c ) = stepped T } {
                = idx - idx csz
                ? & == stepped F < c nk {
                    ? == idx 0 { ^ @ ?V { T . vp c } } {}
                    = idx - idx 1
                } {}
                = c + c 1
            }
        }
    }
    ^ @ ?V { F }
}

@ btree_min_key [K V] ( BTree K V ) m → ?K { ^ ( btree_key_at [K V] m 0 ) }

@ btree_max_key [K V] ( BTree K V ) m → ?K { ^ ( btree_key_at [K V] m - ( btree_len [K V] m ) 1 ) }

// ── in-order traversal ──────────────────────────────────────────────

@ __bt_each_node [K V] s n ( @ v K V ) f → v {
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    : i nk ( __bt_nkeys n )
    : ~ i j 0
    ~ < j nk {
        ? ( __bt_leaf n ) {} { ( __bt_each_node [K V] ( __bt_kid n j ) f ) }
        ( f . kp j . vp j )
        = j + j 1
    }
    ? ( __bt_leaf n ) {} { ( __bt_each_node [K V] ( __bt_kid n nk ) f ) }
}

@ btree_each [K V] ( BTree K V ) m ( @ v K V ) f → v {
    : s root # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    ? == 0 # i root { ^ v } {}
    ( __bt_each_node [K V] root f )
}

// ── remove (CLRS, proactive borrow/merge on the way down) ───────────

// Merge kids[ci] + parent key ci + kids[ci+1] into kids[ci]. Both kids
// hold exactly t-1 keys when called.
@ __bt_merge [K V] s n i ci → v {
    : s left ( __bt_kid n ci )
    : s right ( __bt_kid n + ci 1 )
    : *K lk # *K ( nurl_peek left 0 )
    : *V lv # *V ( nurl_peek left 2 )
    : *K rk # *K ( nurl_peek right 0 )
    : *V rv # *V ( nurl_peek right 2 )
    : *K nk2 # *K ( nurl_peek n 0 )
    : *V nv2 # *V ( nurl_peek n 2 )
    // parent separator drops into left[t-1]
    = . lk BT_MINK . nk2 ci
    = . lv BT_MINK . nv2 ci
    : ~ i j 0
    ~ < j BT_MINK {
        = . lk + BT_DEG j . rk j
        = . lv + BT_DEG j . rv j
        = j + j 1
    }
    ? ( __bt_leaf left ) {} {
        : ~ i j2 0
        ~ <= j2 BT_MINK {
            ( __bt_move_kid left + BT_DEG j2 right j2 )
            = j2 + j2 1
        }
    }
    ( nurl_poke left 6 BT_MAXK )
    // right is empty now: its block leaves its slot, dropped at the end
    : ( Box BtNode ) gone ( __bt_take_kid n + ci 1 )
    // close the gap in n
    : i pn ( __bt_nkeys n )
    : ~ i m ci
    ~ < m - pn 1 {
        = . nk2 m . nk2 + m 1
        = . nv2 m . nv2 + m 1
        ( __bt_move_kid n + m 1 n + m 2 )
        = m + m 1
    }
    ( nurl_poke n 6 - pn 1 )
    ( __bt_recount left )
}

// Ensure kids[ci] of `n` has at least t keys before descending: borrow
// from a sibling with spare keys, else merge. Returns the (possibly
// changed) child index to descend into. (A descent tests the kid itself
// first, which mostly finds it full enough, and calls this only when not.)
@ __bt_fixup [K V] s n i ci → i {
    : s c ( __bt_kid n ci )
    ? >= ( __bt_nkeys c ) BT_DEG { ^ ci } {}
    : *K nk2 # *K ( nurl_peek n 0 )
    : *V nv2 # *V ( nurl_peek n 2 )
    : *K ck # *K ( nurl_peek c 0 )
    : *V cv # *V ( nurl_peek c 2 )
    : i cn ( __bt_nkeys c )
    // borrow from left sibling
    ? > ci 0 {
        : s ls ( __bt_kid n - ci 1 )
        ? > ( __bt_nkeys ls ) BT_MINK {
            : *K lk # *K ( nurl_peek ls 0 )
            : *V lv # *V ( nurl_peek ls 2 )
            : i ln ( __bt_nkeys ls )
            // shift c right one
            : ~ i j cn
            ~ > j 0 {
                = . ck j . ck - j 1
                = . cv j . cv - j 1
                = j - j 1
            }
            ? ( __bt_leaf c ) {} {
                : ~ i j2 + cn 1
                ~ > j2 0 {
                    ( __bt_move_kid c j2 c - j2 1 )
                    = j2 - j2 1
                }
                ( __bt_move_kid c 0 ls ln )
            }
            = . ck 0 . nk2 - ci 1
            = . cv 0 . nv2 - ci 1
            = . nk2 - ci 1 . lk - ln 1
            = . nv2 - ci 1 . lv - ln 1
            ( nurl_poke c 6 + cn 1 )
            ( nurl_poke ls 6 - ln 1 )
            ( __bt_recount ls )
            ( __bt_recount c )
            ^ ci
        } {}
    } {}
    // borrow from right sibling
    ? < ci ( __bt_nkeys n ) {
        : s rs ( __bt_kid n + ci 1 )
        ? > ( __bt_nkeys rs ) BT_MINK {
            : *K rk # *K ( nurl_peek rs 0 )
            : *V rv # *V ( nurl_peek rs 2 )
            : i rn ( __bt_nkeys rs )
            = . ck cn . nk2 ci
            = . cv cn . nv2 ci
            ? ( __bt_leaf c ) {} {
                ( __bt_move_kid c + cn 1 rs 0 )
            }
            = . nk2 ci . rk 0
            = . nv2 ci . rv 0
            // shift rs left one
            : ~ i j 0
            ~ < j - rn 1 {
                = . rk j . rk + j 1
                = . rv j . rv + j 1
                = j + j 1
            }
            ? ( __bt_leaf rs ) {} {
                : ~ i j2 0
                ~ < j2 rn {
                    ( __bt_move_kid rs j2 rs + j2 1 )
                    = j2 + j2 1
                }
            }
            ( nurl_poke c 6 + cn 1 )
            ( nurl_poke rs 6 - rn 1 )
            ( __bt_recount rs )
            ( __bt_recount c )
            ^ ci
        } {}
    } {}
    // merge with a sibling
    ? > ci 0 {
        ( __bt_merge [K V] n - ci 1 )
        ^ - ci 1
    } {}
    ( __bt_merge [K V] n ci )
    ^ ci
}

// The stored key in slot `pos` leaves the tree (__bt_remove_rec's `kout`).
@ __bt_key_out [K] * K kp i pos * K kout → v {
    : K gone . kp pos
    ( mem_take gone )
    ? ( mem_drop_runs_code [K] ) { = . kout 0 gone } {}
}

// The largest entry of the subtree at `n` (which has ≥ t keys) moves into
// slot `dpos` of node `dst`, whose own entry there has left already. The
// largest key is the last of the rightmost leaf, and a fix-up on the way
// down (as __bt_remove_rec's) keeps it there, so the descent always takes
// the last kid and asks `cmp` nothing: the entry is in exactly one node at
// every call of the caller's code (AGORA-1063; it used to be copied up
// first and then removed from its leaf by a search on `cmp`, with a key in
// two nodes whenever the comparator ran — and a panic there left both for
// the tree's drop). The subtree sizes on the way go down by one.
@ __bt_pop_max [K V] s n s dst i dpos → v {
    ? ( __bt_leaf n ) {
        : *K kp # *K ( nurl_peek n 0 )
        : *V vp # *V ( nurl_peek n 2 )
        : *K dk # *K ( nurl_peek dst 0 )
        : *V dv # *V ( nurl_peek dst 2 )
        : i nk ( __bt_nkeys n )
        = . dk dpos . kp - nk 1
        = . dv dpos . vp - nk 1
        ( nurl_poke n 6 - nk 1 )
        ( nurl_poke n 8 - ( __bt_size n ) 1 )
        ^ v
    } {}
    : i last ( __bt_nkeys n )
    : i ci ? >= ( __bt_nkeys ( __bt_kid n last ) ) BT_DEG last ( __bt_fixup [K V] n last )
    ( __bt_pop_max [K V] ( __bt_kid n ci ) dst dpos )
    ( nurl_poke n 8 - ( __bt_size n ) 1 )
}

// The smallest entry of the subtree at `n` (≥ t keys) into slot `dpos` of
// `dst`, as __bt_pop_max: the first key of the leftmost leaf, reached
// through kid 0 (a fix-up of kid 0 borrows from, or merges with, its right
// sibling, and the child to descend stays kid 0).
@ __bt_pop_min [K V] s n s dst i dpos → v {
    ? ( __bt_leaf n ) {
        : *K kp # *K ( nurl_peek n 0 )
        : *V vp # *V ( nurl_peek n 2 )
        : *K dk # *K ( nurl_peek dst 0 )
        : *V dv # *V ( nurl_peek dst 2 )
        : i nk ( __bt_nkeys n )
        = . dk dpos . kp 0
        = . dv dpos . vp 0
        : ~ i j 0
        ~ < j - nk 1 {
            = . kp j . kp + j 1
            = . vp j . vp + j 1
            = j + j 1
        }
        ( nurl_poke n 6 - nk 1 )
        ( nurl_poke n 8 - ( __bt_size n ) 1 )
        ^ v
    } {}
    : i ci ? >= ( __bt_nkeys ( __bt_kid n 0 ) ) BT_DEG 0 ( __bt_fixup [K V] n 0 )
    ( __bt_pop_min [K V] ( __bt_kid n ci ) dst dpos )
    ( nurl_poke n 8 - ( __bt_size n ) 1 )
}

// Remove k from the subtree at `n` (which has ≥ t keys unless root).
// Returns Some(removed value). The entry's value is handed back owned and
// its stored key leaves the tree through `kout`: moved to `. kout 0` where
// dropping a K may run code of the program's own — a destructor that may
// panic, so btree_remove runs it once every node and count is final (agora
// #658) — and dropped on the spot otherwise. `cmp` is called only on the
// way down, before this level changes anything, and every fix-up leaves a
// tree that holds each entry once: a comparator that panics under a
// `recover` leaves the tree as it is, the entry still in it (AGORA-1063).
@ __bt_remove_rec [K V] s n K k ( @ i K K ) cmp * K kout → ?V {
    : i pos ( __bt_lower [K V] n k cmp )
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    : i nk ( __bt_nkeys n )
    : b here & < pos nk == ( cmp . kp pos k ) 0
    ? ( __bt_leaf n ) {
        ? here {} { ^ @ ?V { F } }
        : V out . vp pos
        ( mem_take out )
        ( __bt_key_out [K] kp pos kout )
        : ~ i j pos
        ~ < j - nk 1 {
            = . kp j . kp + j 1
            = . vp j . vp + j 1
            = j + j 1
        }
        ( nurl_poke n 6 - nk 1 )
        ( nurl_poke n 8 - ( __bt_size n ) 1 )
        ^ @ ?V { T out }
    } {}
    ? here {
        // The entry's value leaves (and its key is overwritten) only when a
        // predecessor or successor takes the slot; when the two kids merge,
        // the entry moves down whole and is removed there. Taking the value
        // out first emptied the slot the merge then moved down: the removal
        // below returned that empty value, and the real one was lost.
        : s lc ( __bt_kid n pos )
        ? >= ( __bt_nkeys lc ) BT_DEG {
            : V out . vp pos
            ( mem_take out )
            ( __bt_key_out [K] kp pos kout )
            // the predecessor (max of the left subtree) takes the slot
            ( __bt_pop_max [K V] lc n pos )
            ( nurl_poke n 8 - ( __bt_size n ) 1 )
            ^ @ ?V { T out }
        } {}
        : s rc ( __bt_kid n + pos 1 )
        ? >= ( __bt_nkeys rc ) BT_DEG {
            : V out . vp pos
            ( mem_take out )
            ( __bt_key_out [K] kp pos kout )
            // the successor (min of the right subtree) takes the slot
            ( __bt_pop_min [K V] rc n pos )
            ( nurl_poke n 8 - ( __bt_size n ) 1 )
            ^ @ ?V { T out }
        } {}
        // both kids minimal: merge them around the key, recurse into merge
        // (the entry moves down whole)
        ( __bt_merge [K V] n pos )
        : ?V sub ( __bt_remove_rec [K V] ( __bt_kid n pos ) k cmp kout )
        ?? sub {
            T got → {
                ( nurl_poke n 8 - ( __bt_size n ) 1 )
                ^ @ ?V { T got }
            }
            F _ → { ^ @ ?V { F } }
        }
    } {}
    // not in this node: descend (fix the child up first)
    : i ci ? >= ( __bt_nkeys ( __bt_kid n pos ) ) BT_DEG pos ( __bt_fixup [K V] n pos )
    : ?V sub ( __bt_remove_rec [K V] ( __bt_kid n ci ) k cmp kout )
    ?? sub {
        T got → {
            ( nurl_poke n 8 - ( __bt_size n ) 1 )
            ^ @ ?V { T got }
        }
        F _ → { ^ @ ?V { F } }
    }
}

// The removal whose stored key comes up into the caller's `gone`.
@ __bt_remove_into [K V] s root K k ( @ i K K ) cmp inout K gone → ?V {
    ^ ( __bt_remove_rec [K V] root k cmp ( mem_addr gone ) )
}

// An entry left the tree: the count, and a root left without keys — an
// inner one gives way to its only kid (replacing the root block drops the
// old one), an empty leaf goes.
@ __bt_removed * BtCtl c → v {
    = . c len - . c len 1
    : s root # s ( box_ptr [BtNode] . c root )
    ? & == ( __bt_nkeys root ) 0 ! ( __bt_leaf root ) {
        = . c root ( __bt_take_kid root 0 )
    } {
        ? & == ( __bt_nkeys root ) 0 ( __bt_leaf root ) {
            : ( Box BtNode ) gone . c root
            ( mem_take gone )
        } {}
    }
}

@ btree_remove [K V] ( BTree K V ) m K k ( @ i K K ) cmp → ?V {
    : *BtCtl c ( box_ptr [BtCtl] . m ctl )
    : s root # s ( box_ptr [BtNode] . c root )
    ? == 0 # i root { ^ @ ?V { F } } {}
    ? ( mem_drop_runs_code [K] ) {
        // The stored key comes up into this frame (empty until then: it
        // owns nothing to drop) and is dropped last — every node, every
        // count and the root are final, and the value is still this
        // frame's own. A destructor that panics there leaves a tree
        // without the entry and a value the unwind releases (agora #658).
        : ~ K gone # K 0
        ( mem_forget gone )
        : ?V r ( __bt_remove_into [K V] root k cmp gone )
        ?? r {
            T got → {
                ( mem_take gone )
                ( __bt_removed c )
                { : K last gone }
                ^ @ ?V { T got }
            }
            F _ → { ^ @ ?V { F } }
        }
    } {}
    // (A key whose drop runs no code of the program's own is dropped where
    // it is found: `kout` is then any pointer, and nothing is written to it.)
    : ?V r ( __bt_remove_rec [K V] root k cmp # *K root )
    ?? r {
        T got → {
            ( __bt_removed c )
            ^ @ ?V { T got }
        }
        F _ → { ^ @ ?V { F } }
    }
}

// ── teardown ────────────────────────────────────────────────────────

// Drop every entry of the subtree and every node below `n` (`n`'s own
// block goes with its slot).
@ __bt_drop_rec [K V] s n → v {
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    : i nk ( __bt_nkeys n )
    : ~ i j 0
    ~ < j nk {
        : K k . kp j
        ( mem_take k )
        : V v . vp j
        ( mem_take v )
        = j + j 1
    }
    ? ( __bt_leaf n ) {} {
        : ~ i ci 0
        ~ <= ci nk {
            ( __bt_drop_rec [K V] ( __bt_kid n ci ) )
            : ( Box BtNode ) kb ( __bt_take_kid n ci )
            = ci + ci 1
        }
    }
}

// Release everything in and below `n`, from the far end: the last kid, then
// the entry before it, and so on down to kid 0; a leaf's entries last
// first. Each leaves the node before it is dropped — a kid's node out of
// its slot once the kid is empty, an entry by the node's count going down
// past it (an inner node of k keys holds kids 0..k throughout; with its
// last kid gone it is an empty leaf) — so whenever a destructor runs the
// subtree holds exactly what is still to go, and calling this again
// releases that (stdlib/core/mem.nu, "A release a panic can go on with").
// The subtree sizes are not kept up: __bt_release_all empties the tree's
// count first.
@ __bt_release [K V] s n → v {
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    ? ( __bt_leaf n ) {} {
        ~ > ( __bt_nkeys n ) 0 {
            : i k - ( __bt_nkeys n ) 1
            ( __bt_release [K V] ( __bt_kid n + k 1 ) )
            : ( Box BtNode ) gone ( __bt_take_kid n + k 1 )
            ( nurl_poke n 6 k )
            : K key . kp k
            ( mem_take key )
            : V val . vp k
            ( mem_take val )
        }
        ( __bt_release [K V] ( __bt_kid n 0 ) )
        ( nurl_poke n 7 1 )
        : ( Box BtNode ) last ( __bt_take_kid n 0 )
    }
    ~ > ( __bt_nkeys n ) 0 {
        : i k - ( __bt_nkeys n ) 1
        ( nurl_poke n 6 k )
        : K key . kp k
        ( mem_take key )
        : V val . vp k
        ( mem_take val )
    }
}

// The whole tree: no entry is counted from here on (the order statistics
// answer "none" before they would read a subtree size), then every node
// below the root and the root's own entries.
@ __bt_release_all [K V] * BtCtl c → v {
    = . c len 0
    : s root # s ( box_ptr [BtNode] . c root )
    ? == 0 # i root {} { ( __bt_release [K V] root ) }
}

// A tree whose release is under way: what a panic out of a key's or a
// value's destructor finds in the journal, to go on with what is left.
: BtRelease [K V] { * BtCtl c }

@ BtRelease_drop [K V] sink ( BtRelease K V ) r → v {
    : *BtCtl c . r c
    ( mem_release_rest \ → v { ( __bt_release_all [K V] c ) } )
}

// What dropping a tree does (its owner does it at scope exit — docs/
// MEMORY.md §7.6): every key and value and every node below the root;
// the root block and the record go with the handle's field. Where
// dropping a key or a value may run code of the program's own, a
// destructor that panics does not end it: what is left is still dropped,
// each once (agora #659).
@ BTree_drop [K V] sink ( BTree K V ) m → v {
    ? ( box_is_null [BtCtl] . m ctl ) { ^ } {}
    : *BtCtl c ( box_ptr [BtCtl] . m ctl )
    : s root # s ( box_ptr [BtNode] . c root )
    ? == 0 # i root {} {
        ? ( mem_drop_runs_code [K V] ) {
            : ( BtRelease K V ) rest @ ( BtRelease K V ) { c }
            ( __bt_release_all [K V] c )
            ( mem_forget rest )
        } { ? == 0 ( nurl_exiting ) { ( __bt_drop_rec [K V] root ) } {} }
    }
}

// What the reference-count cycle collector sees in a tree (docs/MEMORY.md
// §7.7): every key and value.
@ BTree_trace [K V] ( BTree K V ) m s vis → v {
    ( btree_each [K V] m \ K k V x → v { ( mem_trace [K] k vis ) ( mem_trace [V] x vis ) } )
}

// The thread crossing's check (docs/MEMORY.md §6.5): every key and value.
// (A walk of its own, not btree_each: a closure the check panics through
// would leak its environment, agora #131.)
@ BTree_sendck [K V] ( BTree K V ) m s what → v {
    : s root # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    ? == 0 # i root { ^ v } {}
    ( __bt_sendck_node [K V] root what )
}

@ __bt_sendck_node [K V] s n s what → v {
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    : i nk ( __bt_nkeys n )
    : ~ i j 0
    ~ < j nk {
        ? ( __bt_leaf n ) {} { ( __bt_sendck_node [K V] ( __bt_kid n j ) what ) }
        ( mem_send_check [K] . kp j what )
        ( mem_send_check [V] . vp j what )
        = j + j 1
    }
    ? ( __bt_leaf n ) {} { ( __bt_sendck_node [K V] ( __bt_kid n nk ) what ) }
}

// A node-for-node copy of the subtree owning copies of its entries, built
// in place. A copy of a key or a value may run a library handle's own
// `_clone`, which may panic under a `recover`, and then the copy is a tree
// the unwind drops: so every node is in its slot (the tree's root, or its
// parent's kid slot) before it is filled, an entry is counted (`nkeys`)
// once both its copies are stored, and an inner node is a leaf by its flag
// until its kid 0 is in place (a node with no kid is an empty leaf, as
// __bt_release leaves one). Whenever a copy runs, the copy's drop takes
// exactly the entries copied, each once (AGORA-1083; built whole and
// installed after, a panic left every entry and node copied so far in
// blocks nothing dropped). The sizes are written once a node is full:
// nothing reads them before the copy is handed out.

// An empty node for a copy of `src`, put into kid slot `c` of `d`: a leaf
// by its flag until it is filled.
@ __bt_clone_slot [K V] s d i c s src → s {
    : ( Box BtNode ) b ( __bt_node_new [K V] ? ( __bt_leaf src ) 1 0 )
    : s p # s ( box_ptr [BtNode] b )
    ( nurl_poke p 7 1 )
    ( __bt_put_kid d c b )
    ^ p
}

// Fill `d` (empty, in its slot) with a copy of the subtree at `n`.
@ __bt_clone_into [K V] s n s d → v {
    : *K skp # *K ( nurl_peek n 0 )
    : *V svp # *V ( nurl_peek n 2 )
    : *K dkp # *K ( nurl_peek d 0 )
    : *V dvp # *V ( nurl_peek d 2 )
    : i nk ( __bt_nkeys n )
    : b leaf ( __bt_leaf n )
    ? leaf {} {
        : s k0 ( __bt_clone_slot [K V] d 0 ( __bt_kid n 0 ) )
        ( nurl_poke d 7 0 )
        ( __bt_clone_into [K V] ( __bt_kid n 0 ) k0 )
    }
    : ~ i j 0
    ~ < j nk {
        : K k . skp j
        : K ck ( mem_dup k )
        : V v . svp j
        : V cv ( mem_dup v )
        = . dkp j ck
        = . dvp j cv
        ? leaf { ( nurl_poke d 6 + j 1 ) } {
            : s kj ( __bt_clone_slot [K V] d + j 1 ( __bt_kid n + j 1 ) )
            ( nurl_poke d 6 + j 1 )
            ( __bt_clone_into [K V] ( __bt_kid n + j 1 ) kj )
        }
        = j + j 1
    }
    ( nurl_poke d 8 ( __bt_size n ) )
}

@ BTree_clone [K V] ( BTree K V ) m → ( BTree K V ) {
    : *BtCtl sc ( box_ptr [BtCtl] . m ctl )
    : ( BTree K V ) out ( btree_new [K V] )
    : *BtCtl dc ( box_ptr [BtCtl] . out ctl )
    : s root # s ( box_ptr [BtNode] . sc root )
    ? != 0 # i root {
        : ( Box BtNode ) rb ( __bt_node_new [K V] ? ( __bt_leaf root ) 1 0 )
        : s rp # s ( box_ptr [BtNode] rb )
        ( nurl_poke rp 7 1 )
        = . dc root rb
        ( __bt_clone_into [K V] root rp )
    } {}
    = . dc len . sc len
    ^ out
}

// Early release: exactly what dropping `m` does (BTree_drop).
@ btree_free [K V] sink ( BTree K V ) m → v {}

@ __bt_look_rec [K V] s n ( @ v K ) dk ( @ v V ) dv → v {
    : *K kp # *K ( nurl_peek n 0 )
    : *V vp # *V ( nurl_peek n 2 )
    : i nk ( __bt_nkeys n )
    : ~ i j 0
    ~ < j nk {
        ( dk . kp j )
        ( dv . vp j )
        = j + j 1
    }
    ? ( __bt_leaf n ) {} {
        : ~ i c 0
        ~ <= c nk { ( __bt_look_rec [K V] ( __bt_kid n c ) dk dv ) = c + c 1 }
    }
}

@ btree_free_with [K V] sink ( BTree K V ) m ( @ v K ) dk ( @ v V ) dv → v {
    : s root # s ( box_ptr [BtNode] . ( box_ptr [BtCtl] . m ctl ) root )
    ? == 0 # i root {} { ( __bt_look_rec [K V] root dk dv ) }
}
