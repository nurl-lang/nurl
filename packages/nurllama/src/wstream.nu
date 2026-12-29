// packages/nurllama/src/wstream.nu — weights that do not fit the device.
//
// A dense model larger than the device keeps some of its FFN matrices in
// page-locked RAM, as the kernels read them, and copies each to the device
// for the launches that read it. Every evaluation reads every matrix, in the
// same order: what is copied is the same whatever is kept, so the kept ones
// stay for good and the others pass, one after another, through a few slots
// (two, or as many as one layer has of them) — a cache that keeps the latest would miss every time. The bus
// is what an evaluation waits for, so it never rests: a slot takes its next
// matrix as soon as the kernels that read the last one are over, while those
// of the layers between run, and past the end of an evaluation the first ones
// of the next. The device waits for a copy; the
// host only when it is two copies ahead of the bus, which has the next one then.
//
//   ( ws_pick sizes need n )     → ( Vec i )   which of the matrices, in the
//                                              order they are read, to stream so
//                                              that `need` bytes come free:
//                                              evenly among them, n slots paid
//   ( ws_next w u )              → i           the unit that follows u in its slot
//
// The bus does not take all the memory gives. For a few positions (a reply's
// step, a draft's verification) the CPU multiplies the last rows of each q8_0
// matrix in RAM (wscpu.nu) while the others cross the bus: `cpu` sixteenths of
// them, as many as makes both end together, measured at the end of the load.
//
//   ( ws_gpu_rows w u )          → i           the rows of unit u that go to the
//                                              device then

$ `stdlib/core/vec.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/sysinfo.nu`
$ `wscpu.nu`

// One is read while the next arrives.
: i WS_SLOTS 2

// The slots a choice of matrices (their layer · 3 + k) needs: a prompt's pass
// reads those of one layer again and again, and they stay for it.
@ ws_slots ( Vec i ) pick → i {
    : ~ i most WS_SLOTS
    : ~ i k 0
    ~ < k ( vec_len [i] pick ) {
        : ~ i n 0
        : ~ i j 0
        ~ < j ( vec_len [i] pick ) { ? == / ( vec_at [i] pick j ) 3 / ( vec_at [i] pick k ) 3 { = n + n 1 } {} = j + j 1 }
        ? > n most { = most n } {}
        = k + k 1
    }
    ^ most
}

// The chunks a prompt's pass over the layers takes at most: a layer's
// matrices cross the bus once for all of them.
: i WS_CHUNKS 8

: i WS_GATE 0
: i WS_UP 1
: i WS_DOWN 2

// A matrix that streams: its layer, which of the three, its bytes and type
// on the device, and its copy in RAM.
: WsUnit { i L i k i nb i gt i rows GpuPinned mem GkBuf aux GkBuf starts }

: WStream {
    b on
    i cap  // a slot's bytes
    ( Vec i ) want  // while loading: 1 for each (layer · 3 + k) to stream
    ( Vec i ) at  // … and its unit from then on, -1: on the device
    ( Vec WsUnit ) units
    ( Vec GkBuf ) slot
    ( Vec i ) held  // the unit in a slot, or on its way there; -1: none
    ( Vec GkXfer ) way  // … and its copy
    b asked  // the caller said how much: none of it comes back to the device
    b hold  // a prompt's pass reads the layer again: its matrices stay
    ( Vec i ) whole  // 1: all rows of the slot's unit are there
    i mems  // the matrices that will stream, all of `cap` bytes (0: not so)
    i cpu  // the CPU's sixteenths of a matrix's rows (0: it takes no part)
    ( Vec WcPool ) pool  // its threads
    ( Vec GpuPinned ) host  // … their input and their answers …
    ( Vec GkBuf ) dev  // … on the device: the input by columns, the two parts
    b graphs  // what reads them next is a graph (gk_graph_behind)
    i sent  // bytes copied so far
}

@ ws_none → WStream {
    ^ @ WStream { F 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [WsUnit] ) ( vec_new [GkBuf] ) ( vec_new [i] ) ( vec_new [GkXfer] ) F F ( vec_new [i] ) 0 0 ( vec_new [WcPool] ) ( vec_new [GpuPinned] ) ( vec_new [GkBuf] ) F 0 }
}

// A matrix's bytes in the words it is copied by.
@ ws_words i nb → i { ^ / + nb 3 4 }

// n of m, evenly: the j-th.
@ ws_even i j i n i m → i { ^ / * + * 2 j 1 m * 2 n }

// The matrices of one size class (up to `cap` bytes, more than half of it).
@ __ws_class ( Vec i ) sizes i cap → ( Vec i ) {
    : ( Vec i ) e ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [i] sizes ) {
        : i z ( vec_at [i] sizes k )
        ? & <= z cap > * 2 z cap { ( vec_push [i] e k ) } {}
        = k + k 1
    }
    ^ e
}

@ __ws_sum ( Vec i ) sizes ( Vec i ) e i n → i {
    : ~ i t 0
    : ~ i j 0
    ~ < j n { = t + t ( vec_at [i] sizes ( vec_at [i] e ( ws_even j n ( vec_len [i] e ) ) ) ) = j + j 1 }
    ^ t
}

// (`sizes`: 0 for one that has to stay.) Empty: they do not free as much.
// The sizes with each layer's smallest of three left out.
@ ws_two ( Vec i ) sizes → ( Vec i ) {
    : ( Vec i ) out ( vec_clone [i] sizes )
    : ~ i L 0
    ~ < + * L 3 2 ( vec_len [i] out ) {
        : ~ i least * L 3
        : ~ i k 1
        ~ < k 3 { ? < ( vec_at [i] out + * L 3 k ) ( vec_at [i] out least ) { = least + * L 3 k } {} = k + k 1 }
        ( vec_set [i] out least 0 )
        = L + L 1
    }
    ^ out
}

@ ws_pick ( Vec i ) sizes i need i slots → ( Vec i ) {
    : ~ ( Vec i ) best ( vec_new [i] )
    : ~ i least 0
    : ~ i c 0
    ~ < c ( vec_len [i] sizes ) {
        : i cap ( vec_at [i] sizes c )
        // (each size once: where it first stands)
        : ~ b seen < cap 1
        : ~ i k 0
        ~ & ! seen < k c { = seen == ( vec_at [i] sizes k ) cap = k + k 1 }
        ? seen {} {
            : ( Vec i ) e ( __ws_class sizes cap )
            : i m ( vec_len [i] e )
            : i goal + need * slots cap
            ? >= ( __ws_sum sizes e m ) goal {
                // (the fewest that free enough; more never free less by
                // more than a matrix, so from below)
                : ~ i n / goal cap
                ? < n 1 { = n 1 } {}
                ~ & < n m < ( __ws_sum sizes e n ) goal { = n + n 1 }
                : i t ( __ws_sum sizes e n )
                ? | == ( vec_len [i] best ) 0 < t least {
                    = least t
                    = best ( vec_new [i] )
                    : ~ i j 0
                    ~ < j n { ( vec_push [i] best ( vec_at [i] e ( ws_even j n m ) ) ) = j + j 1 }
                } {}
            } {}
        }
        = c + c 1
    }
    ^ best
}

@ ws_next WStream w i u → i {
    : i n ( vec_len [GkBuf] . w slot )
    ^ ? < + u n ( vec_len [WsUnit] . w units ) + u n % u n
}

@ ws_gpu_rows WStream w i u → i {
    : WsUnit x ( vec_at [WsUnit] . w units u )
    // (whole tiles of the kernels')
    ^ ? != . x gt 8 . x rows - . x rows * 64 / * . x rows . w cpu 1024
}

// Unit u on its way to its slot, behind the mark `m`: all of it, or (`part`)
// the device's rows.
@ __ws_load GpuKit kit inout WStream w i u GpuMark m b part → b {
    : i s % u ( vec_len [GkBuf] . w slot )
    : WsUnit x ( vec_at [WsUnit] . w units u )
    : i nb ? part * ( ws_gpu_rows w u ) / . x nb . x rows . x nb
    : ~ ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] ups @ GkPinCopy { ( gk_buf_view ( vec_at [GkBuf] . w slot s ) 0 ( ws_words nb ) ) ( gpu_pinned_share . x mem ) 0 } )
    // (the handle it replaces waits for its copy: the slot's last one, two
    // or more before this one — the bus has those between to go on with)
    ( vec_set [GkXfer] . w way s ( gk_xfer_after kit m ups ( vec_new [GkPinCopy] ) ) )
    ( vec_set [i] . w held s u )
    ( vec_set [i] . w whole s ? == nb . x nb 1 0 )
    = . w sent + . w sent nb
    ^ T
}

// The launches from here on read unit u: they begin when it is there. (Not on
// its way — the first evaluation, or one after another that stopped: it and
// what follows it leave now.)
@ ws_use GpuKit kit inout WStream w i u b part → b {
    : i ns ( vec_len [GkBuf] . w slot )
    : i s % u ns
    ? & == ( vec_at [i] . w held s ) u | part == 1 ( vec_at [i] . w whole s ) {} {
        : GpuMark m ( gk_mark kit )
        : i n ( vec_len [WsUnit] . w units )
        // (a slot takes one: the units after the last begin again at slot 0)
        : ~ i taken 0
        : ~ i j 0
        ~ & < j ns < j n {
            : i v ? < + u j n + u j - + u j n
            : i bit << 1 % v ns
            ? != 0 & taken bit {} { ? ( __ws_load kit w v m part ) {} { ^ F } }
            = taken | taken bit
            = j + j 1
        }
    }
    ? ? . w graphs ( gk_graph_behind kit ( vec_at [GkXfer] . w way s ) ) ( gk_launch_behind kit ( vec_at [GkXfer] . w way s ) ) { ^ T } {}
    // (a copy that did not start: the next evaluation sends it again)
    ( vec_set [i] . w held s -1 )
    ^ F
}

// The launches that read unit u are out: its slot's next one follows them.
@ ws_done GpuKit kit inout WStream w i u b part → b {
    ? . w hold { ^ T } {}
    : i v ( ws_next w u )
    ? == v u { ^ T } {}
    ^ ( __ws_load kit w v ( gk_mark kit ) part )
}

// ── the CPU's part ──────────────────────────────────────────────────────

// The CPU's rows of unit u, sent to its threads: their input is what the
// launches so far leave in dev[0] (by columns, WC_POS positions each), `cols`
// of them.
@ ws_ask GpuKit kit inout WStream w i u → b {
    : WsUnit x ( vec_at [WsUnit] . w units u )
    : i cols * 32 / / . x nb . x rows 34
    : i g ( ws_gpu_rows w u )
    : GpuPinned hx ( vec_at [GpuPinned] . w host 0 )
    ( wc_drain ( vec_at [WcPool] . w pool 0 ) )
    : ~ ( Vec GkPinCopy ) dn ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] dn @ GkPinCopy { ( gk_buf_view ( vec_at [GkBuf] . w dev 0 ) 0 * cols WC_POS ) ( gpu_pinned_share hx ) 0 } )
    ? ( gk_xfer_wait ( gk_xfer kit ( vec_new [GkPinCopy] ) dn ) ) {} { ^ F }
    ( wc_send ( vec_at [WcPool] . w pool 0 ) . x mem hx g - . x rows g cols )
    ^ T
}

// … and their products on their way to dev[2], which the launches from here on
// read.
@ ws_get GpuKit kit inout WStream w i u → b {
    : WsUnit x ( vec_at [WsUnit] . w units u )
    : i g ( ws_gpu_rows w u )
    : GpuPinned ho ( vec_at [GpuPinned] . w host 1 )
    ? ( wc_wait ( vec_at [WcPool] . w pool 0 ) ho g ) {} { ^ F }
    : ~ ( Vec GkPinCopy ) up ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] up @ GkPinCopy { ( gk_buf_view ( vec_at [GkBuf] . w dev 2 ) 0 * - . x rows g WC_POS ) ( gpu_pinned_share ho ) 0 } )
    ^ ( gk_xfer_wait ( gk_xfer_after kit ( gk_mark kit ) up ( vec_new [GkPinCopy] ) ) )
}

// The CPU's share, by a trial: some units over the bus while the threads
// multiply rows of others. `ask`: sixteenths, not to be tried (-1: try).
@ ws_trial GpuKit kit inout WStream w i ask → v {
    : i n ( vec_len [WsUnit] . w units )
    : ~ i rows 0
    : ~ i cols 0
    : ~ i k 0
    : ~ i q8 0
    ~ < k n {
        : WsUnit x ( vec_at [WsUnit] . w units k )
        ? == . x gt 8 {
            : i c * 32 / / . x nb . x rows 34
            ? > c cols { = cols c } {}
            ? > . x rows rows { = rows . x rows } {}
            = q8 + q8 1
        } {}
        = k + k 1
    }
    ? | == ask 0 | == q8 0 != 0 ( nurl_str_eq ( gk_backend kit ) `cpu` ) { ^ } {}
    ( vec_push [GpuPinned] . w host ( gk_pinned kit * * cols WC_POS 4 ) )
    ( vec_push [GpuPinned] . w host ( gk_pinned kit * * rows WC_POS 4 ) )
    ( vec_push [GkBuf] . w dev ( gk_dbuf_new kit * cols WC_POS GK_F32 ) )
    ( vec_push [GkBuf] . w dev ( gk_dbuf_new kit * rows WC_POS GK_F32 ) )
    ( vec_push [GkBuf] . w dev ( gk_dbuf_new kit * rows WC_POS GK_F32 ) )
    ? & & & & ( gpu_pinned_ok ( vec_at [GpuPinned] . w host 0 ) ) ( gpu_pinned_ok ( vec_at [GpuPinned] . w host 1 ) )
    ( gk_buf_ok ( vec_at [GkBuf] . w dev 0 ) ) ( gk_buf_ok ( vec_at [GkBuf] . w dev 1 ) ) ( gk_buf_ok ( vec_at [GkBuf] . w dev 2 ) ) {} { ^ }
    : i cores ( sys_cpu_count )
    : WcPool pool ( wc_pool ? > cores 3 - cores 2 1 )
    // (no thread started: the bus takes all the rows)
    ? == . pool nt 0 { ^ } {}
    ( vec_push [WcPool] . w pool pool )
    ? >= ask 0 { = . w cpu ? > ask 12 12 ask ^ } {}
    // (zeros: the arithmetic takes as long over them)
    : GpuPinned hx ( vec_at [GpuPinned] . w host 0 )
    ( wc_zero hx )
    // (rows of units none of which is copied here, once a pass: what the
    // caches hold would flatter the threads)
    : ~ ( Vec i ) shares ( vec_new [i] )
    : ~ i turn 0
    ~ < turn 5 {
        : ~ i cb 0
        : i t0 ( monotonic_ns )
        : ~ ( Vec GkXfer ) xf ( vec_new [GkXfer] )
        : ~ i bb 0
        = k 0
        ~ < k 4 {
            : i u % + * turn 8 k n
            : WsUnit x ( vec_at [WsUnit] . w units u )
            : ~ ( Vec GkPinCopy ) up ( vec_new [GkPinCopy] )
            ( vec_push [GkPinCopy] up @ GkPinCopy { ( gk_buf_view ( vec_at [GkBuf] . w slot 0 ) 0 ( ws_words . x nb ) ) ( gpu_pinned_share . x mem ) 0 } )
            ( vec_push [GkXfer] xf ( gk_xfer kit up ( vec_new [GkPinCopy] ) ) )
            = bb + bb . x nb
            : WsUnit y ( vec_at [WsUnit] . w units % + + * turn 8 k 4 n )
            ? == . y gt 8 {
                : i r / . y rows 3
                ( wc_send ( vec_at [WcPool] . w pool 0 ) . y mem hx 0 r * 32 / / . y nb . y rows 34 )
                = cb + cb * r / . y nb . y rows
            } {}
            = k + k 1
        }
        : b _w ( wc_wait ( vec_at [WcPool] . w pool 0 ) ( vec_at [GpuPinned] . w host 1 ) 0 )
        : i tc - ( monotonic_ns ) t0
        = k 0
        ~ < k 4 { : b _x ( gk_xfer_wait ( vec_at [GkXfer] xf k ) ) = k + k 1 }
        : i tb - ( monotonic_ns ) t0
        // (bytes a microsecond, each)
        : i rc / * cb 1000 ? > tc 0 tc 1
        : i rb / * bb 1000 ? > tb 0 tb 1
        // (to the nearest: a floor would leave the bus the longer part)
        : i sh ? > + rc rb 0 / + * 32 rc + rc rb * 2 + rc rb 0
        ( vec_push [i] shares sh )
        = turn + turn 1
    }
    // (the middle one: other work on the machine makes single turns slower)
    ( sort_by [i] shares \ i a i b → i { ^ - a b } )
    : i mid ( vec_at [i] shares 2 )
    = . w cpu ? > mid 12 12 mid
}
