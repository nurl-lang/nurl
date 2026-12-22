// packages/nurllama/src/experts.nu — a Mixture of Experts' routed experts
// streamed from where they are stored, on demand (Agora #521).
//
// A model whose routed experts do not fit the device keeps `slots` of them
// there — a device cache, least recently used out first — and loads the
// ones a layer's router picks out of their file when they are not in it: a
// GGUF stack's range, a safetensors tensor, an EXL3 tensor group (whole or
// in tensor-parallel shares). Between the two, where the device copies to
// and from page-locked memory (CUDA), is a second level in RAM ("the
// second level" below); elsewhere the bytes come out of the file's mapping
// and the host's page cache is that level. A slot holds an expert exactly as the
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
//   ( xc_victims c n )              → Vec i     n slots to load into at once
//   ( xc_ram_* )                                the second level's tables

$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/pfile.nu`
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
    XcRam ram  // the second level
    ( Vec i ) vq  // a decode step's victims, coldest last (xc_step_queues) …
    ( Vec i ) dq  // … and its coldest slots without a copy in RAM
    i qtick  // the step they are of
    i stick  // the step being run: the tick the device marks its uses with
    XcDirect xd  // the file read past the page cache
}

// The experts' file read straight into page-locked memory, where the page
// cache cannot hold them anyway: `files` per part of a split model (none:
// they are read through the mapping), and the buffers a batch of
// `piece`-byte places is read into, some filling while one goes to the
// device.
: XcDirect {
    ( Vec PFile ) files
    ( Vec GpuPinned ) buf
    i piece
    i queued  // experts a layer-major prefill's queue read (__lm_xd_want)
}

// Experts `es` of layer L being read into buffer `h`, `need` bytes of each
// read being theirs.
: XcRead { i L i h ( Vec i ) es ( Vec i ) need GpuReading r }

// … and on their way into slots `ss`, which hold nothing meanwhile: `rp`,
// the repacks into them from the device's stage.
: XcLand { i L ( Vec i ) es ( Vec i ) ss ( Vec GkLaunch ) rp }

@ xc_direct_none → XcDirect { ^ @ XcDirect { ( vec_new [PFile] ) ( vec_new [GpuPinned] ) 0 0 } }

// ── the second level: page-locked RAM ────────────────────────────────
//
// The page cache makes a poor second level: it keeps what was read last,
// which is what the device holds, so an expert the device gives up is in
// neither and its next use reads the disk. This level is ours: `nmax`
// places, each an expert's bytes as a slot holds them, in memory the device
// copies from at the bus's rate. A slot whose expert has a copy here is
// CLEAN — it can be given to another expert with nothing to save first —
// and a load from here leaves its slot clean. A miss therefore takes the
// coldest clean slot; and as the newly loaded expert is now the last one to
// be given up, its place in RAM goes to the coldest slot without a copy,
// copied out beside the kernels. Where RAM has room for every expert the
// device does not hold, the disk is read once an expert.
: XcRam {
    i per  // bytes an expert takes: its projections' strides, one after another
    i nmax  // the most experts it may hold (0: there is no such level)
    i grain  // places a chunk of its memory has
    ( Vec GpuPinned ) mem
    ( Vec XcFill ) fill  // the thread readying more of it, if one is
    ( Vec i ) key  // per place: the expert whose copy it holds, -1 = none
    ( Vec i ) at  // per key: the place of its copy, -1 = none, XC_LEAVING
    ( Vec i ) cold  // per key: when it was last used, as it left the device
    ( Vec i ) free  // the places that hold nothing
    // copies out of the device under way: the transfers, and what each
    // place will hold once they are done
    ( Vec GkXfer ) wb
    ( Vec i ) wbk
    ( Vec i ) wbp
    i ins  // experts it gave the device, took from it, and dropped
    i outs
    i drops
}

// `at` of an expert whose copy is being written: its slot is neither clean
// nor anybody's victim until the transfer is done.
: i XC_LEAVING -2

// Chunks of memory readied by a thread of their own: putting 16 GiB of
// pages in place takes seconds, which a prompt does not wait for. Dropped,
// it ends: the chunk being readied is its last, waited for.
: XcFill { ( Locked XcReady ) box }

// What that thread and the model share: the device its chunks are for (the
// thread takes it, and has let go of it once it is done), the chunks ready
// to be taken, and whether it is to stop, or has.
: XcReady { ( Vec GpuKit ) kit ( Vec GpuPinned ) got b stop b done }

% Drop XcFill {
    @ drop XcFill f → v {
        ( locked_update [XcReady] . f box \ inout XcReady r → v { = . r stop T } )
        : i _d ( locked_await [XcReady i] . f box \ inout XcReady r → ?i { ^ ? . r done @ ?i { T 0 } @ ?i { F 0 } } )
    }
}

// `n` chunks of `bytes` readied, one after another, while the machine keeps
// `keep` available: the thread's work, `box` its half.
@ xc_fill_run ( Locked XcReady ) box i n i bytes i keep → v {
    ?? ( locked_apply [XcReady ? GpuKit] box \ inout XcReady r → ?GpuKit { ^ ( vec_pop [GpuKit] . r kit ) } ) {
        T kit → {
            : ~ i k 0
            : ~ b go T
            ~ & go < k n {
                : i avail ?? ( sys_mem_available ) { T x → x F → 0 }
                ? < - avail bytes keep { = go F } {
                    : GpuPinned mem ( gk_pinned kit bytes )
                    ? ( gpu_pinned_ok mem ) {
                        = go ( locked_apply [XcReady b] box \ inout XcReady r → b {
                            ( vec_push [GpuPinned] . r got mem )
                            ^ ! . r stop
                        } )
                    } { = go F }
                }
                = k + k 1
            }
        }
        F → {}
    }
}

// Is it at work still, or are there chunks of its to take?
@ xc_fill_busy XcFill f → b {
    ^ ( locked_apply [XcReady b] . f box \ inout XcReady r → b { ^ | ! . r done > ( vec_len [GpuPinned] . r got ) 0 } )
}

// A chunk that is ready, if one is.
@ xc_fill_take XcFill f → ?GpuPinned {
    ^ ( locked_apply [XcReady ? GpuPinned] . f box \ inout XcReady r → ?GpuPinned { ^ ( vec_pop [GpuPinned] . r got ) } )
}

@ xc_ram_none → XcRam {
    ^ @ XcRam { 0 0 1 ( vec_new [GpuPinned] ) ( vec_new [XcFill] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [GkXfer] ) ( vec_new [i] ) ( vec_new [i] ) 0 0 0 }
}

// At most `nmax` places of `per` bytes for `nkeys` keys, their memory
// taken `grain` places at a time (xc_ram_chunk).
@ xc_ram_tables inout LmExp c i per i nmax i grain i nkeys → v {
    = . . c ram per per
    = . . c ram nmax nmax
    = . . c ram grain ? < grain 1 1 grain
    ( vec_clear [i] . . c ram at )
    ( vec_clear [i] . . c ram cold )
    : ~ i k 0
    ~ < k nkeys {
        ( vec_push [i] . . c ram at -1 )
        ( vec_push [i] . . c ram cold 0 )
        = k + k 1
    }
}

// A chunk of memory more: its places hold nothing yet.
@ xc_ram_chunk inout LmExp c sink GpuPinned mem → v {
    : i p0 ( vec_len [i] . . c ram key )
    ( vec_push [GpuPinned] . . c ram mem mem )
    : ~ i k - . . c ram grain 1
    ~ < ( vec_len [i] . . c ram key ) + p0 . . c ram grain { ( vec_push [i] . . c ram key -1 ) }
    ~ >= k 0 { ( vec_push [i] . . c ram free + p0 k ) = k - k 1 }
}

// The last chunk's memory given back (none under way into it: the caller
// joins them first): the copies it held are gone.
@ xc_ram_unchunk inout LmExp c → v {
    : i n ( vec_len [i] . . c ram key )
    ? == n 0 { ^ } {}
    : i p0 - n . . c ram grain
    : ~ i p p0
    ~ < p n {
        : i k ( vec_at [i] . . c ram key p )
        ? >= k 0 {
            : b _a ( vec_set [i] . . c ram at k -1 )
            = . . c ram drops + . . c ram drops 1
        } {}
        = p + p 1
    }
    : b _t ( vec_truncate [i] . . c ram key p0 )
    : ( Vec i ) keep ( vec_new [i] )
    : ~ i j 0
    ~ < j ( vec_len [i] . . c ram free ) {
        : i q ( vec_at [i] . . c ram free j )
        ? < q p0 { ( vec_push [i] keep q ) } {}
        = j + j 1
    }
    = . . c ram free keep
    : ?GpuPinned _m ( vec_pop [GpuPinned] . . c ram mem )
}

// Expert `key`'s place in RAM, or -1.
@ xc_ram_at LmExp c i key → i {
    ? | == . . c ram nmax 0 < key 0 { ^ -1 } {}
    ^ ( vec_at [i] . . c ram at key )
}

// Place `p` holds nothing any more.
@ __xc_ram_void inout LmExp c i p → v {
    : i k ( vec_at [i] . . c ram key p )
    ? >= k 0 {
        : b _a ( vec_set [i] . . c ram at k -1 )
        : b _b ( vec_set [i] . . c ram key p -1 )
    } {}
}

// Expert `key`'s copy is going to place `p` (which holds nothing): until
// xc_ram_kept says it arrived it is neither here nor clean.
@ xc_ram_leaving inout LmExp c i key i p → v {
    : b _a ( vec_set [i] . . c ram at key XC_LEAVING )
    ( vec_push [i] . . c ram wbk key )
    ( vec_push [i] . . c ram wbp p )
}

// The copies under way have ended: `ok`, and each is where it was going —
// or failed, and its place is free.
@ xc_ram_kept inout LmExp c b ok → v {
    : ~ i j 0
    ~ < j ( vec_len [i] . . c ram wbk ) {
        : i k ( vec_at [i] . . c ram wbk j )
        : i p ( vec_at [i] . . c ram wbp j )
        : b _a ( vec_set [i] . . c ram at k ? ok p -1 )
        ? ok {
            : b _b ( vec_set [i] . . c ram key p k )
            = . . c ram outs + . . c ram outs 1
        } { ( vec_push [i] . . c ram free p ) }
        = j + j 1
    }
    ( vec_clear [i] . . c ram wbk )
    ( vec_clear [i] . . c ram wbp )
}

// The experts copied to RAM since the model loaded, those on their way
// included: a copy counts for the request that made it, not for the one that
// comes to wait for it.
@ xc_ram_saved LmExp c → i { ^ + . . c ram outs ( vec_len [i] . . c ram wbk ) }

// Keep in rk / id the `n` smallest ranks seen, in order.
@ __xc_keep inout ( Vec i ) rk inout ( Vec i ) id i n i r i v → v {
    : i len ( vec_len [i] rk )
    ? >= len n { ? | < n 1 >= r ( vec_at [i] rk - len 1 ) { ^ } {} } {
        ( vec_push [i] rk r )
        ( vec_push [i] id v )
    }
    : ~ i j - ( vec_len [i] rk ) 1
    ~ & > j 0 > ( vec_at [i] rk - j 1 ) r {
        : b _a ( vec_set [i] rk j ( vec_at [i] rk - j 1 ) )
        : b _b ( vec_set [i] id j ( vec_at [i] id - j 1 ) )
        = j - j 1
    }
    : b _c ( vec_set [i] rk j r )
    : b _d ( vec_set [i] id j v )
}

// `n` slots to load into at once, none used by the pass being recorded:
// empty ones, then clean ones, then — a layer-major prefill's — those of
// the layers it has run beyond their share, least routed first, then the
// least recently used. Fewer when there are not so many.
@ xc_victims LmExp c i n → ( Vec i ) {
    : ~ ( Vec i ) rk ( vec_new [i] )
    : ~ ( Vec i ) out ( vec_new [i] )
    ? < n 1 { ^ out } {}
    : ~ i s 0
    ~ < s . c slots {
        ? != ( vec_at [i] . c pin s ) . c pass {
            : i k ( vec_at [i] . c key s )
            ? < k 0 { ( __xc_keep rk out n -1 s ) } {
                ? >= ( xc_ram_at c k ) 0 { ( __xc_keep rk out n ( vec_at [i] . c last s ) s ) } {}
            }
        } {}
        = s + s 1
    }
    ? < ( vec_len [i] out ) n { ( __xc_dirty_victims c n out ) } {}
    ^ out
}

// … and up to `n` in `out` with slots whose expert has no copy in RAM.
@ __xc_dirty_victims LmExp c i n ( Vec i ) out → v {
    : i nl ( vec_len [i] . c lres )
    : i share ? > nl 0 / . c slots nl 0
    : ( Vec i ) over ( vec_new [i] )
    : ~ i L 0
    ~ < L nl { ( vec_push [i] over - ( vec_at [i] . c lres L ) share ) = L + L 1 }
    : ~ ( Vec i ) rd ( vec_new [i] )  // the done layers', least routed first
    : ~ ( Vec i ) dn ( vec_new [i] )
    : ~ ( Vec i ) ro ( vec_new [i] )  // any, least recently used first (some of them the same)
    : ~ ( Vec i ) ot ( vec_new [i] )
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? & & >= k 0 != ( vec_at [i] . c pin s ) . c pass == ( xc_ram_at c k ) -1 {
            ? & < k . c done > ( vec_at [i] over / k . c nexp ) 0 { ( __xc_keep rd dn n ( vec_at [i] . c cnt k ) s ) } {}
            ( __xc_keep ro ot * 2 n ( vec_at [i] . c last s ) s )
        } {}
        = s + s 1
    }
    : ( Vec i ) took ( vec_zeroed [i] . c slots )
    : ~ i j 0
    ~ & < j ( vec_len [i] dn ) < ( vec_len [i] out ) n {
        : i v ( vec_at [i] dn j )
        : i Lv / ( vec_at [i] . c key v ) . c nexp
        : i o ( vec_at [i] over Lv )
        ? > o 0 {
            : b _o ( vec_set [i] over Lv - o 1 )
            : b _t ( vec_set [i] took v 1 )
            ( vec_push [i] out v )
        } {}
        = j + j 1
    }
    = j 0
    ~ & < j ( vec_len [i] ot ) < ( vec_len [i] out ) n {
        : i v ( vec_at [i] ot j )
        ? == ( vec_at [i] took v ) 0 { ( vec_push [i] out v ) } {}
        = j + j 1
    }
}

// A decode step's queues, once a step (its first miss; `last` merged with
// the device's uses before): the clean slots coldest first, and the coldest
// without a copy — both popped from their ends.
: i XC_QUEUE 64

@ xc_step_queues inout LmExp c → v {
    : ~ ( Vec i ) rk ( vec_new [i] )
    : ~ ( Vec i ) id ( vec_new [i] )
    : ~ ( Vec i ) dk ( vec_new [i] )
    : ~ ( Vec i ) dd ( vec_new [i] )
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        : i h ( xc_ram_at c k )
        : i l ( vec_at [i] . c last s )
        ? | < k 0 >= h 0 { ( __xc_keep rk id XC_QUEUE ? < k 0 -1 l s ) } {
            ? == h XC_LEAVING {} { ( __xc_keep dk dd XC_QUEUE l s ) }
        }
        = s + s 1
    }
    ( vec_reverse [i] id )
    ( vec_reverse [i] dd )
    = . c vq id
    = . c dq dd
    = . c qtick . c stick
}

// The step's next victim: the coldest clean slot (or an empty one) no
// assignment of the layer being run uses, -1 when the queue has run out.
@ xc_step_victim inout LmExp c → i {
    ~ > ( vec_len [i] . c vq ) 0 {
        : i s ?? ( vec_pop [i] . c vq ) { T x → x F → -1 }
        // (one an earlier layer of the step filled is not the coldest now)
        ? & >= s 0 & != ( vec_at [i] . c pin s ) . c pass < ( vec_at [i] . c last s ) . c qtick {
            : i k ( vec_at [i] . c key s )
            ? | < k 0 >= ( xc_ram_at c k ) 0 { ^ s } {}
        } {}
    }
    ^ -1
}

// The coldest slot without a copy in RAM, -1 when the queue has run out:
// the place of the expert just loaded into `hot` becomes its.
@ xc_step_dirty inout LmExp c → i {
    ~ > ( vec_len [i] . c dq ) 0 {
        : i s ?? ( vec_pop [i] . c dq ) { T x → x F → -1 }
        ? & >= s 0 & != ( vec_at [i] . c pin s ) . c pass < ( vec_at [i] . c last s ) . c qtick {
            : i k ( vec_at [i] . c key s )
            ? & >= k 0 == ( xc_ram_at c k ) -1 { ^ s } {}
        } {}
    }
    ^ -1
}

// Expert `key` is about to be loaded from its copy: xc_ram_places leaves it
// alone.
@ xc_ram_wanted inout LmExp c i key → v { ( __xc_ram_cold c key 4611686018427387904 ) }

// The place of expert `key`, taken from it for another's copy (the device
// holds it: it is only no longer clean). -1 when it has none.
@ xc_ram_take inout LmExp c i key → i {
    : i p ( xc_ram_at c key )
    ? >= p 0 { ( __xc_ram_void c p ) } {}
    ^ p
}

// Up to `n` places for the copies of experts about to be overwritten on the
// device, last used at `l` or later: ones that hold nothing, then copies of
// experts the device holds (the most recently used first), then the ones
// not used for longer than `l`. Each holds nothing when this returns.
@ xc_ram_places inout LmExp c i n i l → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ~ & < ( vec_len [i] out ) n > ( vec_len [i] . . c ram free ) 0 {
        ?? ( vec_pop [i] . . c ram free ) { T p → { ( vec_push [i] out p ) } F → {} }
    }
    : i more - n ( vec_len [i] out )
    ? < more 1 { ^ out } {}
    : i cls 72057594037927936
    : ~ ( Vec i ) rk ( vec_new [i] )
    : ~ ( Vec i ) id ( vec_new [i] )
    : ~ i p 0
    ~ < p ( vec_len [i] . . c ram key ) {
        : i k ( vec_at [i] . . c ram key p )
        ? >= k 0 {
            : i s ( vec_at [i] . c at k )
            ? >= s 0 {
                // (one the pass uses, or a victim-to-be, is left clean)
                ? != ( vec_at [i] . c pin s ) . c pass { ( __xc_keep rk id more - cls ( vec_at [i] . c last s ) p ) } {}
            } {
                : i u ( vec_at [i] . . c ram cold k )
                ? < u l { ( __xc_keep rk id more + cls u p ) } {}
            }
        } {}
        = p + p 1
    }
    : ~ i j 0
    ~ < j ( vec_len [i] id ) {
        : i q ( vec_at [i] id j )
        ? < ( vec_at [i] . c at ( vec_at [i] . . c ram key q ) ) 0 { = . . c ram drops + . . c ram drops 1 } {}
        ( __xc_ram_void c q )
        ( vec_push [i] out q )
        = j + j 1
    }
    ^ out
}

@ xc_none → LmExp {
    ^ @ LmExp { F XC_GGUF F 0 ( vec_new [GkBuf] ) ( vec_new [LkW] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [i] ) ( vec_new [LkW] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 1
        ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) T -1 ( vec_new [i] ) ( vec_new [i] ) 1 0 0 0 0 0 ( xc_ram_none ) ( vec_new [i] ) ( vec_new [i] ) -1 0 ( xc_direct_none ) }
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
        ( __xc_ram_cold c old ( vec_at [i] . c last s ) )
    } {}
    ( __xc_lres c key 1 )
    : b _b ( vec_set [i] . c key s key )
    : b _c ( vec_set [i] . c at key s )
    = . c dirty T
    = . c loads + . c loads 1
    ( __xc_use c s )
}

@ __xc_ram_cold inout LmExp c i key i t → v {
    ? < key ( vec_len [i] . . c ram cold ) { : b _a ( vec_set [i] . . c ram cold key t ) } {}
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

// Slot `s` given up for an expert still on its way: it holds nothing until
// that one is bound.
@ xc_vacate inout LmExp c i s → v {
    : i old ( vec_at [i] . c key s )
    ? >= old 0 { ( __xc_ram_cold c old ( vec_at [i] . c last s ) ) } {}
    ( xc_unbind c s )
}

// The cache made anew for `slots` slots and `nkeys` keys, nothing on it (a
// growing context gave its memory away and takes what is left: model.nu,
// __lm_ctx_ensure). The device's copy of `at` is stale until written.
@ xc_reset inout LmExp c i slots i nkeys → v {
    : ~ i s0 0
    ~ < s0 ( vec_len [i] . c key ) {
        : i k0 ( vec_at [i] . c key s0 )
        ? >= k0 0 { ( __xc_ram_cold c k0 ( vec_at [i] . c last s0 ) ) } {}
        = s0 + s0 1
    }
    ( vec_clear [i] . c vq )
    ( vec_clear [i] . c dq )
    = . c qtick -1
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
