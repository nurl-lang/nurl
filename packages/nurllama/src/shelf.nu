// packages/nurllama/src/shelf.nu — a second card's experts (AGORA-2042).
//
// A Mixture of Experts whose experts do not all fit the card has some of them
// come over the bus in every step (experts.nu). A second card in the machine,
// a small and old one included, holds more of them — the shelf — and computes
// an expert where it lies: the input's row there and the output's back are a
// few KB, the expert is megabytes. The kernels are those the first card runs,
// so the bits are; its output takes its place in the sum of the experts, so
// the sum's order is too.
//
// What the first card gives up in a decode step goes to the shelf, what a
// step finds on the shelf goes to the first card for the steps after, both
// beside the kernels, out of the copies in RAM: the two are one cache, the
// least recently used of both leaving it. An expert's weights never change,
// so nothing on the shelf is ever out of date, whatever a prompt does.
//
//   ( shelf_none )                      → XcShelf   there is none
//   ( shelf_new near far … )            → XcShelf   n slots on kit `far`
//   ( shelf_at h key )                  → i         its slot there, or -1
//   ( shelf_run h slots pos )           → b         start: slot[j]'s expert on
//                                                   row pos[j] of the input
//   ( shelf_done h )                    → b         … and it is in row j of yh
//   ( shelf_victim h )                  → i         a slot to load into, or -1
//   ( shelf_void h s ) ( shelf_put h s key )        what a slot holds
//
// model.nu ("the second card's experts") moves the experts.

$ `stdlib/core/vec.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `kernels.nu`

// An expert on its way: from its copy in RAM (`place`) to a slot, since the
// host's `turn`; `there`: it came, or (place -1) will not.
: XcMove { ( Vec GkXfer ) x i key i slot i place i turn b there }

// The launches for n assignments, kept.
: XcShelfPlan { i n ( Vec GkLaunch ) l }

: XcShelf {
    b on
    ( Vec GpuKit ) kit  // the second card (one, or none)
    i n
    i d  // an expert's input and output
    i ff
    i nrow  // rows of input a step may have
    i nasn  // assignments
    ( Vec GkBuf ) pool  // gate, up, down: n experts each
    ( Vec i ) stride
    ( Vec LkW ) w
    ( Vec i ) key  // per slot, -1: empty
    ( Vec i ) last
    ( Vec i ) at  // per key: its slot, or -1
    i tick
    // in memory both cards see: the input's rows, what is asked (slot and row
    // of each assignment), the outputs' rows
    GpuPinned mem
    GkBuf xh  // … as the first card's kernels write
    GkBuf yh  // … and read them
    GkBuf xf  // … and as the second's
    GkBuf qf
    GkBuf yf
    GkBuf xd  // on the second card
    GkBuf ed
    GkBuf hd
    ( Vec XcShelfPlan ) plans
    ( Vec GpuMark ) mark  // the run under way (one at most)
    // experts on their way, one at most each: here, and to the first card
    ( Vec XcMove ) in
    ( Vec XcMove ) out
    i turn  // the host's turns so far
    b quiet  // the last one loaded nothing
    ( Vec i ) rose_k  // keys that rose, their places in RAM still theirs
    ( Vec i ) want  // keys to bring here, the next at the end
    ( Vec i ) rise  // keys a step found here, to go to the first card
    ( Vec b ) told  // per layer: its answer names rows of yh
    i hits
    i came
    i rose
}

@ shelf_none → XcShelf {
    ^ @ XcShelf { F ( vec_new [GpuKit] ) 0 0 0 0 0 ( vec_new [GkBuf] ) ( vec_new [i] ) ( vec_new [LkW] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0
        ( gpu_pinned_none ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) ( vec_new [XcShelfPlan] ) ( vec_new [GpuMark] ) ( vec_new [XcMove] ) ( vec_new [XcMove] )
        0 F ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [b] ) 0 0 0 }
}

// `n` slots on kit `far` for experts of type `gt`, `stride` bytes a
// projection, `nkeys` keys of `nl` layers; a step has `nrow` rows of input and
// `nasn` assignments at most. Not `on` when the card has no room for it.
@ shelf_new GpuKit near GpuKit far i gt i n ( Vec i ) stride i d i ff i nrow i nasn i nkeys i nl → XcShelf {
    : ~ XcShelf h ( shelf_none )
    ( vec_push [GpuKit] . h kit ( GpuKit_share far ) )
    = . h n n
    = . h d d
    = . h ff ff
    = . h nrow nrow
    = . h nasn nasn
    : ~ b ok T
    : ~ i p 0
    ~ < p ( vec_len [i] stride ) {
        : i sb ( vec_at [i] stride p )
        : GkBuf b ( gk_dbuf_new far / + * n sb 3 4 GK_F32 )
        = ok & ok ( gk_buf_ok b )
        ( vec_push [i] . h stride sb )
        ( vec_push [LkW] . h w @ LkW { gt ( gk_bbuf_of b 0 * n sb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) } )
        ( vec_push [GkBuf] . h pool b )
        = p + p 1
    }
    : i xb * * 4 nrow d
    : i qb * 16 nasn
    : i yb * * 4 nasn d
    = . h mem ( gk_pinned near + + xb qb yb )
    ? & ok ( gpu_pinned_ok . h mem ) {} { ^ ( shelf_none ) }
    = . h xh ( gk_pinned_buf near . h mem 0 * nrow d GK_F32 )
    = . h yh ( gk_pinned_buf near . h mem + xb qb * nasn d GK_F32 )
    = . h xf ( gk_pinned_buf far . h mem 0 * nrow d GK_F32 )
    = . h qf ( gk_pinned_buf far . h mem xb * 2 nasn GK_I64 )
    = . h yf ( gk_pinned_buf far . h mem + xb qb * nasn d GK_F32 )
    = . h xd ( gk_dbuf_new far * nasn d GK_F32 )
    = . h ed ( gk_dbuf_new far nasn GK_I64 )
    = . h hd ( gk_dbuf_new far * nasn ff GK_F32 )
    = ok & & & & ( gk_buf_ok . h xh ) ( gk_buf_ok . h yh ) ( gk_buf_ok . h xf ) ( gk_buf_ok . h qf ) ( gk_buf_ok . h yf )
    = ok & & & ok ( gk_buf_ok . h xd ) ( gk_buf_ok . h ed ) ( gk_buf_ok . h hd )
    ? ok {} { ^ ( shelf_none ) }
    : ~ i s 0
    ~ < s n { ( vec_push [i] . h key -1 ) ( vec_push [i] . h last 0 ) = s + s 1 }
    = s 0
    ~ < s nkeys { ( vec_push [i] . h at -1 ) = s + s 1 }
    = s 0
    ~ < s nl { ( vec_push [b] . h told F ) = s + s 1 }
    = . h on T
    ^ h
}

@ shelf_at XcShelf h i key → i { ^ ? . h on ( vec_at [i] . h at key ) -1 }

// The launches for `n` assignments; none when the card has no kernel for them.
@ __shelf_plan XcShelf h i n → ( Vec GkLaunch ) {
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    ?? ( vec_get [GpuKit] . h kit 0 ) {
        T kit → {
            : ~ b ok ( lk_shelf_in kit . h xf . h qf . h xd . h ed . h d . h nasn n p )
            = ok & ok ( lk_experts_glu kit ( vec_at [LkW] . h w 0 ) 0 ( vec_at [LkW] . h w 1 ) 0 . h xd . h hd . h ed . h ff . h ff . h d 1 n p )
            = ok & ok ( lk_experts_down kit ( vec_at [LkW] . h w 2 ) . h hd . h yf . h ed . h d . h ff n p )
            ? ok {} { ^ ( vec_new [GkLaunch] ) }
        }
        F → {}
    }
    ^ p
}

// Start: assignment j is the expert in slot `ss[j]` on row `pos[j]` of xh.
@ shelf_run inout XcShelf h ( Vec i ) ss ( Vec i ) pos → b {
    : i n ( vec_len [i] ss )
    ? | < n 1 > n . h nasn { ^ F } {}
    : i q0 * * 4 . h nrow . h d
    : ~ i j 0
    ~ < j n {
        ( gpu_pinned_put_i64 . h mem + q0 * 8 j ( vec_at [i] ss j ) )
        ( gpu_pinned_put_i64 . h mem + q0 * 8 + . h nasn j ( vec_at [i] pos j ) )
        = j + j 1
    }
    : ~ i at -1
    = j 0
    ~ < j ( vec_len [XcShelfPlan] . h plans ) {
        ? == . ( vec_at [XcShelfPlan] . h plans j ) n n { = at j } {}
        = j + j 1
    }
    ? < at 0 {
        : ( Vec GkLaunch ) l ( __shelf_plan h n )
        ? == ( vec_len [GkLaunch] l ) 0 { ^ F } {}
        = at ( vec_len [XcShelfPlan] . h plans )
        ( vec_push [XcShelfPlan] . h plans @ XcShelfPlan { n l } )
    } {}
    ( vec_clear [GpuMark] . h mark )
    ? ( lk_run . ( vec_at [XcShelfPlan] . h plans at ) l ) {} { ^ F }
    ?? ( vec_get [GpuKit] . h kit 0 ) { T kit → { ( vec_push [GpuMark] . h mark ( gk_mark kit ) ) } F → {} }
    ^ T
}

@ shelf_done inout XcShelf h → b {
    : b ok ?? ( vec_get [GpuMark] . h mark 0 ) { T k → ( gpu_mark_wait k ) F → F }
    ( vec_clear [GpuMark] . h mark )
    ^ ok
}

// Slot `s` was asked for, now.
@ shelf_use inout XcShelf h i s → v {
    = . h tick + . h tick 1
    : b _a ( vec_set [i] . h last s . h tick )
}

@ shelf_void inout XcShelf h i s → v {
    : i k ( vec_at [i] . h key s )
    ? >= k 0 { : b _a ( vec_set [i] . h at k -1 ) } {}
    : b _b ( vec_set [i] . h key s -1 )
}

@ shelf_put inout XcShelf h i s i key → v {
    ( shelf_void h s )
    : b _a ( vec_set [i] . h key s key )
    : b _b ( vec_set [i] . h at key s )
    ( shelf_use h s )
}

// The first card has `key` too now: here it is the next to go.
@ shelf_doubled inout XcShelf h i key → v {
    : i s ( vec_at [i] . h at key )
    ? >= s 0 { : b _a ( vec_set [i] . h last s 0 ) } {}
}

// The least recently used slot, no expert on its way to it.
@ shelf_victim XcShelf h → i {
    : i busy ?? ( vec_get [XcMove] . h in 0 ) { T m → . m slot F → -1 }
    : ~ i best -1
    : ~ i bl 0
    : ~ i s 0
    ~ < s . h n {
        : i l ? < ( vec_at [i] . h key s ) 0 -1 ( vec_at [i] . h last s )
        ? & != s busy | < best 0 < l bl {
            = best s
            = bl l
        } {}
        = s + s 1
    }
    ^ best
}

// Key `k` is worth having here; the last one told of is the next to come.
@ shelf_want inout XcShelf h i k → v {
    ? > ( vec_len [i] . h want ) * 4 . h n { ( vec_clear [i] . h want ) } {}
    ( vec_push [i] . h want k )
}

@ shelf_rise inout XcShelf h i k → v {
    ? > ( vec_len [i] . h rise ) 64 { ( vec_clear [i] . h rise ) } {}
    ( vec_push [i] . h rise k )
}
