// packages/nurllama/src/experts.nu — a Mixture of Experts' routed experts
// streamed from where they are stored, on demand (Agora #521).
//
// A model whose routed experts do not fit the device keeps `slots` of them
// there — a device cache, least recently used out first — and loads the
// ones a layer's router picks out of their file when they are not in it: a
// GGUF stack's range, a safetensors tensor, an EXL3 tensor group (whole or
// in tensor-parallel shares). The bytes come out of the file's mapping, so
// the host's page cache is the second level: RAM holds the experts it has
// room for, the disk the rest. A slot holds an expert exactly as the
// all-resident stack holds it, and the same kernels run over the slots —
// only the expert table changes, expert → slot — so the logits are the
// all-resident run's.
//
// This file is the bookkeeping: which (layer, expert) each slot holds, the
// LRU order, and the pass a slot is pinned in — a slot that launches
// recorded but not yet run read from is not given to another expert before
// they run. model.nu ("routed experts streamed") loads and computes.
//
//   ( xc_none )                     → LmExp     no cache: experts resident
//   ( xc_tables c slots nkeys )                 size the slot / key tables
//   ( xc_find c key )               → i         its slot (used now), or -1
//   ( xc_victim c )                 → i         a slot to load into, or -1
//   ( xc_bind c slot key )                      the slot now holds key
//   ( xc_next_pass c )                          what was recorded has run
//   ( xc_layers c nexp nlayer )                 the per-layer tables
//   ( xc_pin c s )                              a device-side hit: kept
//   ( xc_merge_last c dl )                      the device's uses, in the LRU
//   ( xc_unbind c s )                           a failed load: s holds nothing
//   ( xc_reset c slots nkeys )                  made anew, nothing on it

$ `stdlib/core/vec.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `kernels.nu`

// Where the experts come from: a GGUF's stacks (each expert a range of
// one, in the GGUF's type, or as f32 when that type has no device kernel),
// a checkpoint's tensors (as f32), or a checkpoint's EXL3 tensor groups.
: i XC_GGUF 0

: i XC_ST 1

: i XC_EXL3 2

: LmExp {
    b on  // the routed experts go through the cache
    i src  // XC_GGUF, XC_ST or XC_EXL3
    // every layer's projection has one type the batched expert matvec
    // reads (f32, q8_0): a layer runs as five launches over the slots
    // (`poolw`); otherwise one matvec per (position, expert) (`slotw`)
    b batched
    i slots
    // per projection (gate, up, down): a block of slots · stride bytes —
    // the stack's layout, or the trellises — and, batched, its weight
    ( Vec GkBuf ) pool
    ( Vec LkW ) poolw
    ( Vec i ) pgt  // per projection: poolw's type (kept while the pools are let go)
    ( Vec i ) stride
    // XC_EXL3: per projection, slots · sstride halves (suh | svh)
    ( Vec GkBuf ) spool
    ( Vec i ) sstride
    ( Vec LkW ) slotw  // slot · 3 + projection → the weight in that slot
    GkBuf stage  // q8_0: one expert before its repack into a slot
    GkBuf aux  // XC_EXL3: the scratch its matvecs rotate through
    ( Vec i ) key  // per slot: L · n_expert + e, -1 = empty
    ( Vec i ) last  // per slot: the tick it was last used
    ( Vec i ) pin  // per slot: the pass that may not lose it
    ( Vec i ) at  // per L · n_expert + e: its slot, -1 = not on the device
    i tick
    i pass
    // the device's copy of `at` (i64, one entry a key) and the decode
    // step's slot mapping (kernels.nu: lk_moe_slotmap): each slot's last
    // use on the device, the assignments' slots, the misses a layer; `dirty`
    // when `at` changed since the device's copy was written
    GkBuf atd
    GkBuf lastd
    GkBuf slotd
    GkBuf missd
    GkBuf esld  // a prefill chunk's layer: each expert's slot (the grouped GEMM's XSLOT)
    b dirty
    // a layer-major prefill's victims (model.nu: __lm_lm_layers): the slots
    // of keys below `done` first — the layers it has run, whose experts it
    // will not read again — and the layers ahead keep theirs (-1: plain LRU)
    i done
    // per key: how often it was routed (a done layer gives up its least used
    // first); per layer: the slots it holds, and the fair share of them
    // (slots / layers) a done layer keeps for the decode that follows
    ( Vec i ) cnt
    ( Vec i ) lres
    i nexp
    i sst  // the device staging block's bytes a projection (`stage` holds LM_XC_STAGE)
    // what it did (NURLLAMA_PROF / NURLLAMA_VERBOSE)
    i loads
    i hits
    i load_ns
    i load_bytes
}

@ xc_none → LmExp {
    ^ @ LmExp { F XC_GGUF F 0 ( vec_new [GkBuf] ) ( vec_new [LkW] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [i] ) ( vec_new [LkW] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 1
        ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) T -1 ( vec_new [i] ) ( vec_new [i] ) 1 0 0 0 0 0 }
}

// `slots` empty slots, and no key (of nkeys) on the device.
@ xc_tables inout LmExp c i slots i nkeys → v {
    = . c slots slots
    : ~ i s 0
    ~ < s slots {
        ( vec_push [LkW] . c slotw ( lk_w_none ) )
        ( vec_push [LkW] . c slotw ( lk_w_none ) )
        ( vec_push [LkW] . c slotw ( lk_w_none ) )
        ( vec_push [i] . c key -1 )
        ( vec_push [i] . c last 0 )
        ( vec_push [i] . c pin 0 )
        = s + s 1
    }
    : ~ i k 0
    ~ < k nkeys {
        ( vec_push [i] . c at -1 )
        ( vec_push [i] . c cnt 0 )
        = k + k 1
    }
}

// Keys are layer · nexp + expert: the per-layer tables (xc_tables first).
@ xc_layers inout LmExp c i nexp i nlayer → v {
    = . c nexp ? < nexp 1 1 nexp
    : ~ i L 0
    ~ < L nlayer { ( vec_push [i] . c lres 0 ) = L + L 1 }
}

// Slot `s` is used now, by the pass being recorded.
@ __xc_use inout LmExp c i s → v {
    = . c tick + . c tick 1
    : b _a ( vec_set [i] . c last s . c tick )
    : b _b ( vec_set [i] . c pin s . c pass )
}

// The slot holding `key` (marked used), or -1.
@ xc_find inout LmExp c i key → i {
    : i s ?? ( vec_get [i] . c at key ) { T x → x F → -1 }
    ? >= s 0 {
        ( __xc_use c s )
        = . c hits + . c hits 1
    } {}
    ( __xc_count c key )
    ^ s
}

@ __xc_count inout LmExp c i key → v {
    ? < key ( vec_len [i] . c cnt ) { : b _a ( vec_set [i] . c cnt key + ( vec_at [i] . c cnt key ) 1 ) } {}
}

@ __xc_lres inout LmExp c i key i d → v {
    : i L / key . c nexp
    ? & >= key 0 < L ( vec_len [i] . c lres ) { : b _a ( vec_set [i] . c lres L + ( vec_at [i] . c lres L ) d ) } {}
}

// A slot to load into: an empty one, else the least recently used one the
// pass being recorded has not used; -1 when it has used them all (run what
// is recorded, xc_next_pass, ask again).
@ xc_victim LmExp c → i {
    ? >= . c done 0 {
        : i v ( __xc_victim_done c )
        ? >= v 0 { ^ v } {}
    } {}
    ^ ( __xc_victim_lru c )
}

// A layer-major prefill's victim: an empty slot, else of the layers it has
// run (keys below `done`) one holding more than its share, its least routed
// expert — the layers ahead keep theirs, and each one run keeps its most
// used for the decode after. -1 when none qualifies.
@ __xc_victim_done LmExp c → i {
    : i nl ( vec_len [i] . c lres )
    : i share ? > nl 0 / . c slots nl 0
    : ~ i best -1
    : ~ i bc 0
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? & < k 0 != ( vec_at [i] . c pin s ) . c pass { ^ s } {}
        ? & & < k . c done != ( vec_at [i] . c pin s ) . c pass > ( vec_at [i] . c lres / k . c nexp ) share {
            : i u ( vec_at [i] . c cnt k )
            ? | < best 0 < u bc {
                = best s
                = bc u
            } {}
        } {}
        = s + s 1
    }
    ^ best
}

// An empty slot, else the least recently used one — of those the pass has
// not used (pinned: a slot chosen for a load is pinned until it is bound).
@ __xc_victim_lru LmExp c → i {
    : ~ i best -1
    : ~ i bl 0
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? & < k 0 != ( vec_at [i] . c pin s ) . c pass { ^ s } {}
        ? != ( vec_at [i] . c pin s ) . c pass {
            : i l ( vec_at [i] . c last s )
            ? | < best 0 < l bl {
                = best s
                = bl l
            } {}
        } {}
        = s + s 1
    }
    ^ best
}

// Slot `s` now holds `key` — whatever it held is gone — marked used.
@ xc_bind inout LmExp c i s i key → v {
    : i old ( vec_at [i] . c key s )
    ? >= old 0 {
        : b _a ( vec_set [i] . c at old -1 )
        ( __xc_lres c old -1 )
    } {}
    ( __xc_lres c key 1 )
    : b _b ( vec_set [i] . c key s key )
    : b _c ( vec_set [i] . c at key s )
    = . c dirty T
    = . c loads + . c loads 1
    ( __xc_use c s )
}

// Every launch recorded so far has run: no slot is pinned any more.
@ xc_next_pass inout LmExp c → v { = . c pass + . c pass 1 }

// Slot `s` is used by the pass being recorded (a device-side hit the host
// learnt of): it is not given to another expert before the pass has run.
@ xc_pin inout LmExp c i s → v {
    : b _a ( vec_set [i] . c pin s . c pass )
}

// The device's uses (lastd, in the same clock) merged into the LRU order.
@ xc_merge_last inout LmExp c ( Vec i ) dl → v {
    : ~ i s 0
    ~ < s . c slots {
        : i d ( vec_at [i] dl s )
        ? > d ( vec_at [i] . c last s ) { : b _a ( vec_set [i] . c last s d ) } {}
        = s + s 1
    }
}

// Slot `s` holds nothing any more (a load into it failed part way: its
// bytes are no longer what its key says) — that key not on the device.
@ xc_unbind inout LmExp c i s → v {
    : i old ( vec_at [i] . c key s )
    ? >= old 0 {
        : b _a ( vec_set [i] . c at old -1 )
        ( __xc_lres c old -1 )
        : b _b ( vec_set [i] . c key s -1 )
        = . c dirty T
    } {}
}

// The cache made anew for `slots` slots and `nkeys` keys, nothing on it (a
// growing context gave its memory away and takes what is left: model.nu,
// __lm_ctx_ensure). The device's copy of `at` is stale until written.
@ xc_reset inout LmExp c i slots i nkeys → v {
    ( vec_clear [LkW] . c slotw )
    ( vec_clear [i] . c key )
    ( vec_clear [i] . c last )
    ( vec_clear [i] . c pin )
    ( vec_clear [i] . c at )
    ( vec_clear [i] . c cnt )
    : ~ i L 0
    ~ < L ( vec_len [i] . c lres ) { : b _z ( vec_set [i] . c lres L 0 ) = L + L 1 }
    = . c pass + . c pass 1
    = . c dirty T
    ( xc_tables c slots nkeys )
}
