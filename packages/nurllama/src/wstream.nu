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

$ `stdlib/core/vec.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`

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
: WsUnit { i L i k i nb i gt GpuPinned mem GkBuf aux GkBuf starts }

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
    b graphs  // what reads them next is a graph (gk_graph_behind)
    i sent  // bytes copied so far
}

@ ws_none → WStream {
    ^ @ WStream { F 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [WsUnit] ) ( vec_new [GkBuf] ) ( vec_new [i] ) ( vec_new [GkXfer] ) F F F 0 }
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

// Unit u on its way to its slot, behind the mark `m`.
@ __ws_load GpuKit kit inout WStream w i u GpuMark m → b {
    : i s % u ( vec_len [GkBuf] . w slot )
    : WsUnit x ( vec_at [WsUnit] . w units u )
    : ~ ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] ups @ GkPinCopy { ( gk_buf_view ( vec_at [GkBuf] . w slot s ) 0 ( ws_words . x nb ) ) ( gpu_pinned_share . x mem ) 0 } )
    // (the handle it replaces waits for its copy: the slot's last one, two
    // or more before this one — the bus has those between to go on with)
    ( vec_set [GkXfer] . w way s ( gk_xfer_after kit m ups ( vec_new [GkPinCopy] ) ) )
    ( vec_set [i] . w held s u )
    = . w sent + . w sent . x nb
    ^ T
}

// The launches from here on read unit u: they begin when it is there. (Not on
// its way — the first evaluation, or one after another that stopped: it and
// what follows it leave now.)
@ ws_use GpuKit kit inout WStream w i u → b {
    : i ns ( vec_len [GkBuf] . w slot )
    : i s % u ns
    ? == ( vec_at [i] . w held s ) u {} {
        : GpuMark m ( gk_mark kit )
        : i n ( vec_len [WsUnit] . w units )
        // (a slot takes one: the units after the last begin again at slot 0)
        : ~ i taken 0
        : ~ i j 0
        ~ & < j ns < j n {
            : i v ? < + u j n + u j - + u j n
            : i bit << 1 % v ns
            ? != 0 & taken bit {} { ? ( __ws_load kit w v m ) {} { ^ F } }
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
@ ws_done GpuKit kit inout WStream w i u → b {
    ? . w hold { ^ T } {}
    : i v ( ws_next w u )
    ? == v u { ^ T } {}
    ^ ( __ws_load kit w v ( gk_mark kit ) )
}
