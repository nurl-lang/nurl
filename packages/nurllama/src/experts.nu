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
//   ( xc_mark c s )                             a decode step's hit, in the LRU
//   ( xc_unbind c s )                           a failed load: s holds nothing
//   ( xc_room c )                   → i         the slots experts have
//   ( xc_moves c a b )              → Vec i     slots a … b emptied: from, to
//   ( xc_lend c a b ) ( xc_return c a b )       … and somebody else's memory
//   ( xc_victims c n )              → Vec i     n slots to load into at once
//   ( xc_ram_* )                                the second level's tables

$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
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
    // what a decode step's kernels and the host tell each other in the host's
    // memory (kernels.nu: lk_moe_slotmap): `at` as the kernels read it (i64,
    // one entry a key), and a layer's assignments and their slots, a row of
    // (LM_MTP_MAX + 1) · n_expert_used a layer; `slotd` the row being run, on
    // the device. `chg`: the keys whose slot changed since `atd` was written,
    // `dirty`: all of it to be written again
    GkBuf atd
    GkBuf idsh
    GkBuf sloth
    GkBuf dtd  // per key as `atd`: where its down projection is (xc_down_of)
    GpuPinned askh  // … the memory of these three
    GkBuf slotd
    ( Vec GpuMark ) ask  // where the device answered last (one at most: __lm_xc_ask)
    b beside  // the host's turn under way runs beside kernels (__lm_xc_step, asked)
    b gated  // … and a graph is what comes after it: it can wait for the turn's uploads, not the host
    ( Vec GkXfer ) arr  // those uploads (one at most): over before the next turn's answer is
    ( Vec i ) arrs  // … and the slots they fill: bound already, empty again if the uploads fail
    GkBuf esld  // a prefill chunk's layer: each expert's slot (the grouped GEMM's XSLOT)
    b dirty
    ( Vec i ) chg
    // the first key of the layer a layer-major prefill runs (model.nu:
    // __lm_lm_layers): it will not read the experts of those before it
    // again (__xc_pass_victims); -1: none runs, plain LRU
    i done
    // per key: its picks in the prompts so far, half as much for every 512
    // positions since (xc_count) — what a decode after them is most likely
    // to ask for; per layer: the slots it holds
    ( Vec i ) cnt
    ( Vec i ) lres
    // per layer: the MoE layers before it (and their number, past the last)
    ( Vec i ) lmoe
    i nexp
    i sst  // the device staging block's bytes a projection (`stage` holds LM_XC_STAGE)
    // what it did (NURLLAMA_PROF / NURLLAMA_VERBOSE)
    i loads
    i hits
    i asks  // how often the host waited for a routing
    i early  // experts a prompt sent for before a routing asked for them (__lm_flow_early)
    i tiles  // the grouped GEMM's tiles of a prompt's rounds (XcFlow): how often it decoded an expert
    i load_ns
    i load_bytes
    XcRam ram  // the second level
    // slots lent as memory to others: the first `head`, to a context that
    // grew; the last `tail`, to a layer-major prefill (xc_lend)
    i head
    i tail
    ( Vec i ) vq  // a decode step's victims, coldest last (xc_step_queues) …
    ( Vec i ) dq  // … and its coldest slots without a copy in RAM
    i qtick  // the step they are of
    i stick  // the step being run: the tick its uses are marked with
    XcDirect xd  // the file read past the page cache
    XcFlow flow  // a layer's experts for a whole prompt
    ( Vec i ) todo  // keys the cache is to be filled with, the next at the end (xc_fill_plan)
    b planned
    XcLate late  // slots whose down projection is still to come
    b counted  // a prompt was counted since a second card's experts were chosen (xc_absent)
}

// A decode step waits for the up projections of the experts it loads and
// reads the few columns it needs of their down projections (downkern.nu) from
// their copies in RAM, over the bus. Those come to the slots later, while the
// bus has nothing better to do; until then a slot is `late`, and its expert's
// copy stays where it is. Everything but a decode step needs whole slots
// (model.nu: __lm_late_all).
: XcLate {
    b on  // the kernels know where the copies are (`pcs`) and the host keeps the tables
    ( Vec GkPieces ) pcs  // the RAM level's chunks as kernels read them (one, or none)
    ( Vec i ) at  // per slot: the place its down projection is read from, -1: it is whole
    ( Vec b ) fly  // … it is on its way: nobody's victim
    ( Vec i ) q  // the late slots, the oldest first, from `qh` on (and some that are not any more)
    i qh
    i n  // how many are late
    ( Vec GkXfer ) x  // what is on its way: transfers, the oldest first,
    ( Vec i ) xn  // … how many slots each fills,
    ( Vec i ) xs  // … which,
    ( Vec i ) xt  // … and the host's turn it began in
    i turn
    b half  // the turn's loads were up projections alone
    b shut  // no more of them: a chunk's copies are not to be found
    i far  // down projections read from RAM, since the model loaded
}

@ xc_late_none → XcLate {
    ^ @ XcLate { F ( vec_new [GkPieces] ) ( vec_new [i] ) ( vec_new [b] ) ( vec_new [i] ) 0 0 ( vec_new [GkXfer] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 F F 0 }
}

// From here on slots may be late, their copies found through `pcs`.
@ xc_late_on inout LmExp c sink GkPieces pcs → v {
    ( vec_push [GkPieces] . . c late pcs pcs )
    : ~ i s 0
    ~ < s . c slots { ( vec_push [i] . . c late at -1 ) ( vec_push [b] . . c late fly F ) = s + s 1 }
    = . . c late on T
}

// The queue without what is not late any more, or stands there twice (a slot
// given to one expert after another, and none sent for): its last place counts.
@ __xc_late_tidy inout LmExp c → v {
    : ( Vec b ) seen ( vec_new [b] )
    : ~ i s 0
    ~ < s . c slots { ( vec_push [b] seen F ) = s + s 1 }
    : ( Vec i ) back ( vec_new [i] )
    : ~ i j - ( vec_len [i] . . c late q ) 1
    ~ >= j . . c late qh {
        = s ( vec_at [i] . . c late q j )
        ? | | ( vec_at [b] seen s ) < ( vec_at [i] . . c late at s ) 0 ( vec_at [b] . . c late fly s ) {} { ( vec_push [i] back s ) }
        ( vec_set [b] seen s T )
        = j - j 1
    }
    ( vec_clear [i] . . c late q )
    = . . c late qh 0
    = j - ( vec_len [i] back ) 1
    ~ >= j 0 { ( vec_push [i] . . c late q ( vec_at [i] back j ) ) = j - j 1 }
}

// Slot `s`, just bound, has its up projection only.
@ xc_late_add inout LmExp c i s i place → v {
    ( vec_set [i] . . c late at s place )
    ? > ( vec_len [i] . . c late q ) + 16 * 2 . c slots { ( __xc_late_tidy c ) } {}
    ( vec_push [i] . . c late q s )
    = . . c late n + . . c late n 1
    ( __xc_chg c ( vec_at [i] . c key s ) )
}

// Slot `s` is whole, or not its expert's any more.
@ xc_late_whole inout LmExp c i s → v {
    ? . . c late on {} { ^ }
    ? < ( vec_at [i] . . c late at s ) 0 { ^ } {}
    ( vec_set [i] . . c late at s -1 )
    ( vec_set [b] . . c late fly s F )
    = . . c late n - . . c late n 1
    ( __xc_chg c ( vec_at [i] . c key s ) )
}

// Up to `n` late slots, the oldest first: on their way from here on.
@ xc_late_next inout LmExp c i n → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ~ & < ( vec_len [i] out ) n < . . c late qh ( vec_len [i] . . c late q ) {
        : i s ( vec_at [i] . . c late q . . c late qh )
        = . . c late qh + . . c late qh 1
        ? & >= ( vec_at [i] . . c late at s ) 0 ! ( vec_at [b] . . c late fly s ) {
            ( vec_set [b] . . c late fly s T )
            ( vec_push [i] out s )
        } {}
    }
    // (what has been handed out goes, once it is the most of it)
    : i nq ( vec_len [i] . . c late q )
    ? & > . . c late qh 0 >= * 2 . . c late qh nq {
        : ( Vec i ) rest ( vec_new [i] )
        : ~ i j . . c late qh
        ~ < j nq { ( vec_push [i] rest ( vec_at [i] . . c late q j ) ) = j + j 1 }
        = . . c late q rest
        = . . c late qh 0
    } {}
    ^ out
}

// Slot `s` waits for its turn again: what was on its way did not come.
@ xc_late_again inout LmExp c i s → v {
    ? < ( vec_at [i] . . c late at s ) 0 { ^ } {}
    ( vec_set [b] . . c late fly s F )
    ( vec_push [i] . . c late q s )
}

@ xc_is_late LmExp c i s → b { ^ & . . c late on >= ( vec_at [i] . . c late at s ) 0 }

@ xc_flying LmExp c i s → b { ^ & . . c late on ( vec_at [b] . . c late fly s ) }

// Where a kernel finds the down projection of expert `key`: its slot, below
// -1 the place of its copy (-2 - place), -1 nowhere.
@ xc_down_of LmExp c i key → i {
    : i s ( vec_at [i] . c at key )
    ? | < s 0 ! . . c late on { ^ s } {}
    : i p ( vec_at [i] . . c late at s )
    ^ ? < p 0 s - -2 p
}

// The experts' file read straight into page-locked memory, where the page
// cache cannot hold them anyway: `files` per part of a split model (none:
// they are read through the mapping), and the buffers a batch of
// `piece`-byte places is read into, some filling while one goes to the
// device. `short`: there are none because the machine has not had the memory
// to spare for them.
: XcDirect {
    ( Vec PFile ) files
    ( Vec GpuPinned ) buf
    i piece
    b short
    i queued  // experts a layer-major prefill's queue read (__lm_xd_want)
}

// Experts `es` of layer L being read into buffer `h`, `need` bytes of each
// read being theirs.
: XcRead { i L i h ( Vec i ) es ( Vec i ) need GpuReading r }

// … and on their way into slots `ss`, which hold nothing meanwhile: `rp`,
// the repacks into them from the device's stage.
: XcLand { i L ( Vec i ) es ( Vec i ) ss ( Vec GkLaunch ) rp }

// ── a layer's experts for a whole prompt ─────────────────────────────
//
// Where a layer's router reads the residual as it is before the layer's
// mixer, a layer-major prefill knows the picks of every chunk before it runs
// one. What the layer's chunks want and the device has not got is then given
// slots at once and comes in the order the chunks need it: read from the
// file, copied up, what it replaces copied out, all at the same time and
// beside the kernels: the mixers, which need none of them, run first — of
// `win` chunks at a time.
//
// And the experts run for `grp` chunks at a time: to run one is to decode its
// weights, whether for the dozen positions of a chunk that picked it or for
// the 64 a tile of the GEMM takes. They go in rounds of as many picks as there
// is room for hidden rows, each when its experts are in their slots: those the
// device had at once, the others as they come (model.nu: __lm_flow_begin).
: XcFlow {
    b on
    b ok
    i why  // what failed first, when not ok: XC_BAD_…
    i L
    i part  // of the layer: 1 its mixer, 2 its experts and the FFN beside them; 0: all of it.
    // Where the router reads what the mixer leaves (__lm_flow_behind), 3 the mixer and the
    // router, 4 the experts and the FFN beside them
    i chunk  // the one being run, …
    i base  // … counted from this one of the pass's: the first the picks are of
    ( Vec i ) es  // from RAM: the experts, …
    ( Vec i ) ss  // … their slots, …
    ( Vec i ) sv  // … and how many batches of copies out must be over before each slot is written
    ( Vec i ) fe  // from the file, the same
    ( Vec i ) fs
    ( Vec i ) fv
    ( Vec i ) need  // per chunk: how many of `es` its kernels wait for, how many of `fe`
    i sent  // of `es`: on their way or there
    i got  // … there
    i asked  // of `fe`: being read, or further
    i left  // … on their way or there
    i read  // … there
    ( Vec XcRead ) rd
    ( Vec XcLand ) up  // the file's batch on its way (one: they share the stage)
    ( Vec GkXfer ) fx  // what is on its way, the oldest first; …
    ( Vec i ) fn  // … its experts from RAM, or 0: `up`
    ( Vec GpuMark ) from  // what the copies start behind: the routing; the stage's last repacks
    GkBuf ids  // the picks of the pass's positions, …
    GkBuf wts  // … and their weights
    GkBuf lat  // the experts' input of `win` chunks, a chunk's at its number mod `win`
    GkBuf inj  // the weights their output goes back into the streams with, the same (qwen4exp)
    i win
    GkBuf map  // a short chunk's picks as slots
    ( Vec GkBuf ) mem  // what these are views of, when not of lent slots
    i grp  // chunks that share their rounds (0: there is no room for a flow)
    GkBuf perm  // the rounds' picks, an expert's together: each its number in its group
    GkBuf tab  // per round: its experts' segments, tiles and slots (lk_gemm_experts_rd)
    GkBuf down  // a group's picks' outputs
    ( Vec i ) rnd  // XC_RND numbers a round: see there
    ( Vec i ) rnd0  // per group its first round, and the end
}

: i XC_BAD_UP 0  // a copy onto the device

: i XC_BAD_OUT 1  // a copy out, to RAM

: i XC_BAD_FILE 2  // a read of the file

: i XC_BAD_LOAD 3  // the load through its mapping (__lm_xp_fill)

// A round: where its picks start in `perm`, their number, where its tables
// start in `tab`, its experts, its tiles, how many of `es` and of `fe` it
// waits for.
: i XC_RND 7

@ xc_flow_none → XcFlow {
    ^ @ XcFlow { F T 0 0 0 0 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 0 0 0 0
        ( vec_new [XcRead] ) ( vec_new [XcLand] ) ( vec_new [GkXfer] ) ( vec_new [i] ) ( vec_new [GpuMark] ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) 1 ( gk_buf_none GK_I64 )
        ( vec_new [GkBuf] ) 0 ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( vec_new [i] ) }
}

@ xc_direct_none → XcDirect { ^ @ XcDirect { ( vec_new [PFile] ) ( vec_new [GpuPinned] ) 0 F 0 } }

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

// The pass a lent slot is pinned in: one that never ends (xc_lend).
: i XC_LENT 4611686018427387904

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
    // (counted here: for the request that asks for it, not the one that
    // comes to wait for it)
    = . . c ram outs + . . c ram outs 1
}

// The copies under way have ended: `ok`, and each is where it was going —
// or failed, and its place is free.
@ xc_ram_kept inout LmExp c b ok → v {
    : ~ i j 0
    ~ < j ( vec_len [i] . . c ram wbk ) {
        : i k ( vec_at [i] . . c ram wbk j )
        : i p ( vec_at [i] . . c ram wbp j )
        : b _a ( vec_set [i] . . c ram at k ? ok p -1 )
        ? ok { : b _b ( vec_set [i] . . c ram key p k ) } { ( vec_push [i] . . c ram free p ) }
        = j + j 1
    }
    ( vec_clear [i] . . c ram wbk )
    ( vec_clear [i] . . c ram wbp )
}

// What lies between two classes of victims: more than any clock or count.
: i XC_CLASS 72057594037927936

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
// empty ones, then clean ones, then the others, each least recently used
// first; in a layer-major prefill by when their experts are read again
// (__xc_pass_victims). Fewer when there are not so many.
@ xc_victims LmExp c i n → ( Vec i ) {
    : ~ ( Vec i ) rk ( vec_new [i] )
    : ~ ( Vec i ) out ( vec_new [i] )
    ? < n 1 { ^ out } {}
    ? >= . c done 0 { ^ ( __xc_pass_victims c n ) } {}
    : ~ i s 0
    ~ < s . c slots {
        ? & < ( vec_at [i] . c pin s ) . c pass ! ( xc_flying c s ) {
            : i k ( vec_at [i] . c key s )
            : i h ( xc_ram_at c k )
            ? < k 0 { ( __xc_keep rk out n -1 s ) } {
                ? == h XC_LEAVING {} { ( __xc_keep rk out n + ( vec_at [i] . c last s ) ? >= h 0 0 XC_CLASS s ) }
            }
        } {}
        = s + s 1
    }
    ^ out
}

// A layer-major prefill's victims while it runs layer `done` / nexp. It will
// not read the experts of the layers before that one again, and the decode
// after it wants the most used of all layers: those layers keep together the
// share of the slots that is theirs by number, their best. So: empty slots;
// what they hold beyond the share — first what RAM has a copy of, since
// copying the others out takes RAM bandwidth from the loads (keeping the
// more used at that price made prompt and reply slower) — the least used
// first; the experts of the layers ahead, the last layer's first — each is
// one load more in this pass, that of the layer farthest away last of all;
// then the share; and only then this layer's own, which the next chunk reads.
@ __xc_pass_victims LmExp c i n → ( Vec i ) {
    : i nl ( vec_len [i] . c lres )
    : i now / . c done . c nexp
    : i nmoe ( vec_at [i] . c lmoe nl )
    : ~ i over - 0 ? > nmoe 0 / * ( xc_room c ) ( vec_at [i] . c lmoe ? < now nl now nl ) nmoe 0
    : ~ i L 0
    ~ < L now { = over + over ( vec_at [i] . c lres L ) = L + L 1 }
    : ~ ( Vec i ) rd ( vec_new [i] )  // empty slots and the layers run
    : ~ ( Vec i ) dn ( vec_new [i] )
    : ~ ( Vec i ) ro ( vec_new [i] )  // the others
    : ~ ( Vec i ) ot ( vec_new [i] )
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? & < ( vec_at [i] . c pin s ) . c pass != ( xc_ram_at c k ) XC_LEAVING {
            ? < k . c done { ( __xc_keep rd dn n ? < k 0 -1 + ( vec_at [i] . c cnt k ) ? >= ( xc_ram_at c k ) 0 0 XC_CLASS s ) } { ( __xc_keep ro ot n ( __xc_worth c k ( vec_at [i] . c last s ) ) s ) }
        } {}
        = s + s 1
    }
    : ( Vec i ) out ( vec_new [i] )
    : ~ i a 0
    ~ & & < a ( vec_len [i] dn ) < ( vec_len [i] out ) n | < ( vec_at [i] rd a ) 0 > over 0 {
        ? < ( vec_at [i] rd a ) 0 {} { = over - over 1 }
        ( vec_push [i] out ( vec_at [i] dn a ) )
        = a + a 1
    }
    : ~ i b 0
    ~ & & < b ( vec_len [i] ot ) < ( vec_len [i] out ) n < ( vec_at [i] ro b ) * 2 XC_CLASS {
        ( vec_push [i] out ( vec_at [i] ot b ) )
        = b + b 1
    }
    ~ & < a ( vec_len [i] dn ) < ( vec_len [i] out ) n { ( vec_push [i] out ( vec_at [i] dn a ) ) = a + a 1 }
    ~ & < b ( vec_len [i] ot ) < ( vec_len [i] out ) n { ( vec_push [i] out ( vec_at [i] ot b ) ) = b + b 1 }
    ^ out
}

// The slots a layer-major prefill's next layer takes for `n` experts, as far
// as that can be told while this one runs, and what each was pinned at: slot,
// pin, slot, pin … Until xc_ahead_over the tables are as in that layer: the
// slots are pinned as its pass will pin them, so that xc_ram_saves gives up
// no copy of theirs for another's; those the running kernels read count as
// any other (such a slot may be copied out, and a copy of what it holds may
// go); and what a copy is worth is what it is to that layer. No kernel is
// recorded in between.
@ xc_ahead inout LmExp c i n → ( Vec i ) {
    = . c done + . c done . c nexp
    = . c pass + . c pass 1
    : ( Vec i ) v ( xc_victims c n )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i j 0
    ~ < j ( vec_len [i] v ) {
        : i s ( vec_at [i] v j )
        ( vec_push [i] out s )
        ( vec_push [i] out ( vec_at [i] . c pin s ) )
        ( xc_pin c s )
        = j + j 1
    }
    ^ out
}

// Slots `v`, those with nothing to copy out first.
@ xc_clean_first LmExp c ( Vec i ) v → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec i ) dirty ( vec_new [i] )
    : ~ i j 0
    ~ < j ( vec_len [i] v ) {
        : i s ( vec_at [i] v j )
        : i k ( vec_at [i] . c key s )
        ( vec_push [i] ? & >= k 0 == ( xc_ram_at c k ) -1 dirty out s )
        = j + j 1
    }
    ( vec_extend [i] out dirty )
    ^ out
}

@ xc_ahead_over inout LmExp c ( Vec i ) sp → v {
    = . c done - . c done . c nexp
    = . c pass - . c pass 1
    : ~ i j 0
    ~ < j ( vec_len [i] sp ) {
        : b _p ( vec_set [i] . c pin ( vec_at [i] sp j ) ( vec_at [i] sp + j 1 ) )
        = j + j 2
    }
}

// What it is worth to have expert `key`, last used at `t`, at hand — the
// least goes first. Outside a layer-major prefill, how lately it was used.
// In one, of the layers it has run how much it was used in the prompt; of
// those ahead more, the nearer the layer; most of all the layer it runs.
@ __xc_worth LmExp c i key i t → i {
    ? < . c done 0 { ^ t } {}
    : i L / key . c nexp
    : i now / . c done . c nexp
    ? < L now { ^ ( vec_at [i] . c cnt key ) } {}
    ^ ? == L now + * 2 XC_CLASS t + XC_CLASS - ( vec_len [i] . c lres ) L
}

// `picks` of each expert of layer L in a chunk of `n` positions, on the
// running count of them (. c cnt): 512 positions halve what it had.
@ xc_count inout LmExp c i L ( Vec i ) picks i n → v {
    = . c counted T
    : i w ? < n 512 n 512
    : ~ i e 0
    ~ < e ( vec_len [i] picks ) {
        : i k + * L . c nexp e
        : i o ( vec_at [i] . c cnt k )
        : b _a ( vec_set [i] . c cnt k + - o / * o w 1024 * 1024 ( vec_at [i] picks e ) )
        = e + e 1
    }
}

// Layer L's experts that `n` positions to come will most likely want and only
// RAM has: those the prompts so far picked so often that they can expect
// XC_SURE picks at least, the most wanted first.
: i XC_SURE 3

@ xc_expected LmExp c i L i n → ( Vec i ) {
    : ( Vec i ) ord ( vec_new [i] )
    : ~ i e 0
    ~ < e . c nexp {
        : i k + * L . c nexp e
        // (`cnt` settles at 2 · 1024 times the picks in 512 positions)
        : i want / * ( vec_at [i] . c cnt k ) n 1048576
        ? & & >= want XC_SURE < ( vec_at [i] . c at k ) 0 >= ( xc_ram_at c k ) 0 { ( vec_push [i] ord + * want . c nexp e ) } {}
        = e + e 1
    }
    ( sort_by [i] ord \ i a i b → i { ^ ? > a b -1 ? < a b 1 0 } )
    : ( Vec i ) out ( vec_new [i] )
    = e 0
    ~ < e ( vec_len [i] ord ) { ( vec_push [i] out % ( vec_at [i] ord e ) . c nexp ) = e + e 1 }
    ^ out
}

// A layer-major prefill is over. It went through the layers in turn, and
// the order of their last uses says nothing to the decode after it: the
// experts on the device and in RAM get theirs by how much the prompt used
// them, its end above all.
@ xc_pass_over inout LmExp c → v {
    = . c done -1
    : i keys 16777216
    : ( Vec i ) ord ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [i] . c cnt ) {
        ? | >= ( vec_at [i] . c at k ) 0 >= ( xc_ram_at c k ) 0 { ( vec_push [i] ord + * ( vec_at [i] . c cnt k ) keys k ) } {}
        = k + k 1
    }
    ( sort_by [i] ord \ i a i b → i { ^ ? < a b -1 ? > a b 1 0 } )
    : ~ i j 0
    ~ < j ( vec_len [i] ord ) {
        : i q % ( vec_at [i] ord j ) keys
        : i s ( vec_at [i] . c at q )
        = . c tick + . c tick 1
        ? >= s 0 { : b _a ( vec_set [i] . c last s . c tick ) } {}
        ( __xc_ram_cold c q . c tick )
        = j + j 1
    }
}

// What the cache is to hold before anybody asks (llm_warm): as many experts
// as the device's slots and the RAM level take, the most picked in the
// prompts so far (`cnt`; the counts of an earlier run: llm_heat_load), and
// those first: whoever asks before it is done finds the best of them. In
// parts of XC_FILL_PART, layer by layer within one, for the file's sake.
// `todo` has the next one last.
: i XC_FILL_PART 2048

@ xc_fill_plan inout LmExp c → v {
    ? . c planned { ^ } {}
    = . c planned T
    : i nk ( vec_len [i] . c cnt )
    : i keys 16777216
    : ( Vec i ) ord ( vec_new [i] )
    : ~ i k 0
    ~ < k nk {
        : i L / k . c nexp
        ? > ( vec_at [i] . c lmoe + L 1 ) ( vec_at [i] . c lmoe L ) { ( vec_push [i] ord + * ( vec_at [i] . c cnt k ) keys k ) } {}
        = k + k 1
    }
    ( sort_by [i] ord \ i a i b → i { ^ ? > a b -1 ? < a b 1 0 } )
    : i room + ( xc_room c ) . . c ram nmax
    : i all ? < room ( vec_len [i] ord ) room ( vec_len [i] ord )
    // (its part and its key: the last of the last part first)
    : ( Vec i ) at ( vec_new [i] )
    : ~ i j 0
    ~ < j all { ( vec_push [i] at + * / j XC_FILL_PART keys % ( vec_at [i] ord j ) keys ) = j + j 1 }
    ( sort_by [i] at \ i a i b → i { ^ ? > a b -1 ? < a b 1 0 } )
    ( vec_clear [i] . c todo )
    = j 0
    ~ < j all { ( vec_push [i] . c todo % ( vec_at [i] at j ) keys ) = j + j 1 }
}

// `n` slots for them: empty ones, then those whose experts the prompts picked
// least — the ones that came last, on their way to RAM.
@ xc_fill_victims LmExp c i n → ( Vec i ) {
    : ~ ( Vec i ) rk ( vec_new [i] )
    : ~ ( Vec i ) out ( vec_new [i] )
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? & < ( vec_at [i] . c pin s ) . c pass != ( xc_ram_at c k ) XC_LEAVING { ( __xc_keep rk out n ? < k 0 -1 ( vec_at [i] . c cnt k ) s ) } {}
        = s + s 1
    }
    ^ out
}

// Somebody asked (__lm_eval_core): what the cache was to be filled with is no
// plan any more, nor will there be one. What a prompt uses comes by itself,
// and goes before what others used once.
@ xc_plan_over inout LmExp c → v {
    = . c planned T
    ? > ( vec_len [i] . c todo ) 0 { ( vec_clear [i] . c todo ) } {}
}

// The next experts of the plan to load, all of one layer: at most `n` that
// neither level has. Empty: the plan is done.
@ xc_fill_next inout LmExp c i n → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i L -1
    : ~ b go T
    ~ & go < ( vec_len [i] out ) n {
        : i at - ( vec_len [i] . c todo ) 1
        ? < at 0 { = go F } {
            : i k ( vec_at [i] . c todo at )
            ? | >= ( vec_at [i] . c at k ) 0 != ( xc_ram_at c k ) -1 { : ?i _d ( vec_pop [i] . c todo ) } {
                ? & >= L 0 != / k . c nexp L { = go F } {
                    = L / k . c nexp
                    ( vec_push [i] out k )
                    : ?i _t ( vec_pop [i] . c todo )
                }
            }
        }
    }
    ^ out
}

// A decode step's queues, once a step (its first miss): the clean slots coldest first, and the coldest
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
        ? | == ( vec_at [i] . c pin s ) XC_LENT == h XC_LEAVING {} { ? | < k 0 >= h 0 { ( __xc_keep rk id XC_QUEUE ? < k 0 -1 l s ) } {
                ( __xc_keep dk dd XC_QUEUE l s )
            } }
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
        ? & & >= s 0 ! ( xc_flying c s ) & < ( vec_at [i] . c pin s ) . c pass < ( vec_at [i] . c last s ) . c qtick {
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
        ? & >= s 0 & < ( vec_at [i] . c pin s ) . c pass < ( vec_at [i] . c last s ) . c qtick {
            : i k ( vec_at [i] . c key s )
            ? & >= k 0 == ( xc_ram_at c k ) -1 { ^ s } {}
        } {}
    }
    ^ -1
}

: i XC_WANTED 4611686018427387904

// Expert `key` is about to be loaded from its copy: xc_ram_saves leaves it
// alone.
@ xc_ram_wanted inout LmExp c i key → v { ( __xc_ram_cold c key XC_WANTED ) }

// The place of expert `key`, taken from it for another's copy (the device
// holds it: it is only no longer clean). -1 when it has none.
@ xc_ram_take inout LmExp c i key → i {
    : i p ( xc_ram_at c key )
    ? >= p 0 { ( __xc_ram_void c p ) } {}
    ^ p
}

// The slots of `dirty`, experts about to be overwritten on the device
// without a copy, that are worth one, each followed by its place: slot,
// place, slot, place … Places that hold nothing go first, then those of
// experts the device holds (the most recently used first), then those of
// experts worth less than the one that comes (__xc_worth) — not those when
// the slots are not given up yet (`spare`: a copy made early is not worth
// the only one of another). Each holds nothing when this returns.
@ xc_ram_saves inout LmExp c ( Vec i ) dirty b spare → ( Vec i ) {
    : i nd ( vec_len [i] dirty )
    // the dirty, the most worth first
    : ~ ( Vec i ) dw ( vec_new [i] )
    : ~ ( Vec i ) ds ( vec_new [i] )
    : ~ i j 0
    ~ < j nd {
        : i s ( vec_at [i] dirty j )
        ( __xc_keep dw ds nd - 0 ( __xc_worth c ( vec_at [i] . c key s ) ( vec_at [i] . c last s ) ) s )
        = j + j 1
    }
    : i more - nd ( vec_len [i] . . c ram free )
    : ~ ( Vec i ) rk ( vec_new [i] )
    : ~ ( Vec i ) id ( vec_new [i] )
    : ~ i p 0
    ~ & > more 0 < p ( vec_len [i] . . c ram key ) {
        : i k ( vec_at [i] . . c ram key p )
        ? >= k 0 {
            : i s ( vec_at [i] . c at k )
            ? >= s 0 {
                // (one the pass uses, or a victim-to-be, is left clean; a
                // late slot's is what its kernels read)
                ? & < ( vec_at [i] . c pin s ) . c pass ! ( xc_is_late c s ) { ( __xc_keep rk id more - - 0 XC_CLASS ( vec_at [i] . c last s ) p ) } {}
            } {
                // (one about to be loaded stays until it is on the device)
                : i cd ( vec_at [i] . . c ram cold k )
                ? & ! spare < cd XC_WANTED { ( __xc_keep rk id more ( __xc_worth c k cd ) p ) } {}
            }
        } {}
        = p + p 1
    }
    : ( Vec i ) out ( vec_new [i] )
    : ~ i q 0
    : ~ b go T
    = j 0
    ~ & go < j nd {
        : ~ i pl ?? ( vec_pop [i] . . c ram free ) { T x → x F → -1 }
        ? & < pl 0 < q ( vec_len [i] id ) {
            ? < ( vec_at [i] rk q ) - 0 ( vec_at [i] dw j ) {
                = pl ( vec_at [i] id q )
                ? < ( vec_at [i] . c at ( vec_at [i] . . c ram key pl ) ) 0 { = . . c ram drops + . . c ram drops 1 } {}
                ( __xc_ram_void c pl )
                = q + q 1
            } {}
        } {}
        ? < pl 0 { = go F } {
            ( vec_push [i] out ( vec_at [i] ds j ) )
            ( vec_push [i] out pl )
            = j + j 1
        }
    }
    ^ out
}

@ xc_none → LmExp {
    ^ @ LmExp { F XC_GGUF F 0 ( vec_new [GkBuf] ) ( vec_new [LkW] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [i] ) ( vec_new [LkW] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 1
        ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gpu_pinned_none ) ( gk_buf_none GK_I64 ) ( vec_new [GpuMark] ) F F ( vec_new [GkXfer] ) ( vec_new [i] ) ( gk_buf_none GK_I64 ) T ( vec_new [i] ) -1 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 1 0 0 0 0 0 0 0 0 ( xc_ram_none ) 0 0 ( vec_new [i] ) ( vec_new [i] ) -1 0 ( xc_direct_none ) ( xc_flow_none ) ( vec_new [i] ) F ( xc_late_none ) T }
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
    ~ < L nlayer { ( vec_push [i] . c lres 0 ) ( vec_push [i] . c lmoe 0 ) = L + L 1 }
    ( vec_push [i] . c lmoe 0 )
}

// Layer L has experts (told of each such layer once).
@ xc_moe_layer inout LmExp c i L → v {
    : ~ i k + L 1
    ~ < k ( vec_len [i] . c lmoe ) {
        : b _a ( vec_set [i] . c lmoe k + ( vec_at [i] . c lmoe k ) 1 )
        = k + k 1
    }
}

// Slot `s` is used now, by the pass being recorded.
@ _xc_use inout LmExp c i s → v {
    = . c tick + . c tick 1
    : b _a ( vec_set [i] . c last s . c tick )
    : b _b ( vec_set [i] . c pin s . c pass )
}

// The slot holding `key` (marked used), or -1.
@ xc_find inout LmExp c i key → i {
    : i s ?? ( vec_get [i] . c at key ) { T x → x F → -1 }
    ? >= s 0 {
        ( _xc_use c s )
        = . c hits + . c hits 1
    } {}
    ^ s
}

@ __xc_lres inout LmExp c i key i d → v {
    : i L / key . c nexp
    ? & >= key 0 < L ( vec_len [i] . c lres ) { : b _a ( vec_set [i] . c lres L + ( vec_at [i] . c lres L ) d ) } {}
}

// A slot to load into (xc_victims); -1 when the pass being recorded uses
// them all (run what is recorded, xc_next_pass, ask again).
@ xc_victim LmExp c → i { ^ ?? ( vec_get [i] ( xc_victims c 1 ) 0 ) { T s → s F → -1 } }

// The keys told one by one (__xc_chg); more than these, and the whole table
// goes to the device.
: i XC_CHG 256

@ __xc_chg inout LmExp c i key → v {
    ? | . c dirty < key 0 { ^ } {}
    ? >= ( vec_len [i] . c chg ) XC_CHG { = . c dirty T } { ( vec_push [i] . c chg key ) }
}

// Slot `s` now holds `key` — whatever it held is gone — marked used.
@ xc_bind inout LmExp c i s i key → v {
    ( xc_late_whole c s )
    : i old ( vec_at [i] . c key s )
    ? >= old 0 {
        : b _a ( vec_set [i] . c at old -1 )
        ( __xc_lres c old -1 )
        ( __xc_ram_cold c old ( vec_at [i] . c last s ) )
    } {}
    ( __xc_lres c key 1 )
    : b _b ( vec_set [i] . c key s key )
    : b _c ( vec_set [i] . c at key s )
    ( __xc_chg c old )
    ( __xc_chg c key )
    = . c loads + . c loads 1
    ( _xc_use c s )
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

// Slot `s` is nobody's victim while an expert is on its way to it.
@ xc_hold inout LmExp c i s b on → v { : b _a ( vec_set [i] . c pin s ? on XC_LENT 0 ) }

// … by the decode step being run: used now, for the LRU too.
@ xc_mark inout LmExp c i s → v {
    ( xc_pin c s )
    : b _a ( vec_set [i] . c last s . c stick )
}

// Slot `s` holds nothing any more (a load into it failed part way: its
// bytes are no longer what its key says) — that key not on the device.
@ xc_unbind inout LmExp c i s → v {
    ( xc_late_whole c s )
    : i old ( vec_at [i] . c key s )
    ? >= old 0 {
        : b _a ( vec_set [i] . c at old -1 )
        ( __xc_lres c old -1 )
        : b _b ( vec_set [i] . c key s -1 )
        ( __xc_chg c old )
    } {}
}

// Slot `s` given up for an expert still on its way: it holds nothing until
// that one is bound.
@ xc_vacate inout LmExp c i s → v {
    : i old ( vec_at [i] . c key s )
    ? >= old 0 { ( __xc_ram_cold c old ( vec_at [i] . c last s ) ) } {}
    ( xc_unbind c s )
}

// Up to `n` experts a prompt used lately that are in RAM and not on the
// device, the most used first.
@ xc_absent LmExp c i n → ( Vec i ) {
    : i keys 16777216
    : ( Vec i ) ord ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [i] . c cnt ) {
        ? & & < ( vec_at [i] . c at k ) 0 >= ( xc_ram_at c k ) 0 >= ( vec_at [i] . c cnt k ) 512 { ( vec_push [i] ord + * ( vec_at [i] . c cnt k ) keys k ) } {}
        = k + k 1
    }
    ( sort_by [i] ord \ i a i b → i { ^ ? > a b -1 ? < a b 1 0 } )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i j 0
    ~ & < j ( vec_len [i] ord ) < j n { ( vec_push [i] out % ( vec_at [i] ord j ) keys ) = j + j 1 }
    ^ out
}

// Expert `key` came to slot `s` before it was asked for: its last use is
// the one its copy has.
@ xc_bring inout LmExp c i s i key → v {
    ( xc_bind c s key )
    = . c loads - . c loads 1
    : b _a ( vec_set [i] . c last s ( vec_at [i] . . c ram cold key ) )
}

// ── slots lent ───────────────────────────────────────────────────────
//
// The cache holds what the device has left, so whoever needs memory for a
// while takes it from there: a context that grows, a prompt's residuals. The
// slots are one block a projection, so a range of them at either end is
// memory in one piece in each of the three. A lent slot holds no expert and
// is pinned (XC_LENT) until it is returned, which every search for a victim
// respects.

// The slots that hold experts, or may.
@ xc_room LmExp c → i { ^ - - . c slots . c head . c tail }

// What emptying slots a … b − 1 asks for: from, to, from, to … — the experts
// in them, last used first, each into the least recently used slot of the
// others. One used no later than the experts in all of those stays, and is
// gone when its slot is lent. (No pass is being recorded.)
@ xc_moves LmExp c i a i b → ( Vec i ) {
    : i n . c slots
    : ( Vec i ) from ( vec_new [i] )
    : ( Vec i ) to ( vec_new [i] )
    : ~ i s 0
    ~ < s n {
        : i u ? < ( vec_at [i] . c key s ) 0 -1 ( vec_at [i] . c last s )
        ? != ( vec_at [i] . c pin s ) XC_LENT {
            ? & >= s a < s b { ? >= u 0 { ( vec_push [i] from + * u n s ) } {} } { ( vec_push [i] to + * + u 1 n s ) }
        } {}
        = s + s 1
    }
    ( sort_by [i] from \ i x i y → i { ^ - y x } )
    ( sort_by [i] to \ i x i y → i { ^ - x y } )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i j 0
    ~ & & < j ( vec_len [i] from ) < j ( vec_len [i] to ) > / ( vec_at [i] from j ) n - / ( vec_at [i] to j ) n 1 {
        ( vec_push [i] out % ( vec_at [i] from j ) n )
        ( vec_push [i] out % ( vec_at [i] to j ) n )
        = j + j 1
    }
    ^ out
}

// The slots whose experts such a move leaves without one.
@ xc_gone LmExp c i a i b ( Vec i ) mv → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec i ) moves ( vec_zeroed [i] . c slots )
    : ~ i j 0
    ~ < j ( vec_len [i] mv ) {
        : i t ( vec_at [i] mv + j 1 )
        ? >= ( vec_at [i] . c key t ) 0 { ( vec_push [i] out t ) } {}
        : b _m ( vec_set [i] moves ( vec_at [i] mv j ) 1 )
        = j + j 2
    }
    : ~ i s a
    ~ < s b {
        ? & >= ( vec_at [i] . c key s ) 0 == ( vec_at [i] moves s ) 0 { ( vec_push [i] out s ) } {}
        = s + s 1
    }
    ^ out
}

// Slot `s`'s expert is in slot `t` now, and what `t` held is gone.
@ xc_moved inout LmExp c i s i t → v {
    : i k ( vec_at [i] . c key s )
    ( xc_vacate c t )
    : b _a ( vec_set [i] . c key s -1 )
    : b _b ( vec_set [i] . c key t k )
    : b _c ( vec_set [i] . c at k t )
    : b _d ( vec_set [i] . c last t ( vec_at [i] . c last s ) )
    ( __xc_chg c k )
}

// Slots a … b − 1 are somebody else's until they are returned.
@ xc_lend inout LmExp c i a i b → v {
    : ~ i s a
    ~ < s b {
        ( xc_vacate c s )
        : b _p ( vec_set [i] . c pin s XC_LENT )
        = s + s 1
    }
}

// … and the cache's again: they hold nothing.
@ xc_return inout LmExp c i a i b → v {
    : ~ i s a
    ~ < s b {
        : b _p ( vec_set [i] . c pin s 0 )
        : b _l ( vec_set [i] . c last s 0 )
        = s + s 1
    }
}
