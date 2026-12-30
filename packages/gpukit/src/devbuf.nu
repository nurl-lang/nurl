// gpukit/devbuf.nu — the device buffer type (GkBuf) and the owner of its
// block, on their own so that dev.nu and checked.nu can both name them
// before either's functions (dev.nu's ops run as checked kernels, and a
// checked call binds GkBufs).

$ `stdlib/std/arc.nu`
$ `gpukit.nu`

: i GK_F64 0
: i GK_F32 1
: i GK_I64 2

// An element-typed device allocation: `dptr`, `n` and `dtype` are plain
// fields (read them freely), `mem` owns the block. dptr 0 = failed or
// empty. Every copy of a GkBuf — a struct field, a Vec element, a view
// into it — holds the block, and its LAST owner hands it back to the
// kit's pool (gpukit.nu): nothing is freed by hand. gk_dbuf_free is an
// optional early release of one owner.
raw : GkBuf {
    i dptr
    i n
    i dtype
    ? GkMem mem
}

// A device buffer of 16-bit floats — IEEE half (`bf` F) or bfloat16 (`bf`
// T) — that a checked kernel reads as floats (gk_call_half_in). A model's
// weights stay half in device memory: half the bytes is half the traffic
// of a memory-bound matvec. Its own type rather than a GkBuf dtype, so none
// of gpukit's ops — every one of them written for 8- and 4-byte elements —
// can be handed one. `mem` holds the block it lives in.
raw : GkHBuf {
    i dptr
    i n
    b bf
    ? GkMem mem
}

// A device buffer of BYTES that a checked kernel only reads — a quantised
// weight's blocks, kept as the file stores them (gk_call_bytes_in). In the
// kernel `LD(q, i)` is byte i (0–255), and `LD16(q, i)` / `LD32(q, i)` the
// little-endian 16- / 32-bit word holding byte i — the word starting at
// i rounded down to a multiple of 2 / 4, so a word load never straddles an
// alignment the device would fault on. Its start is 4-byte aligned and it
// holds at least 4 bytes (gk_bbuf_of refuses anything else). `tab`: it is a
// table of addresses (GkPieces), which only gk_pieces_put writes: no upload
// and no kernel does.
raw : GkBBuf {
    i dptr
    i n
    b tab
    ? GkMem mem
}

// Bytes in pieces: page-locked memory of the host in parts that come and go,
// one after another for the kernels that read them (dev.nu: gk_pieces;
// checked.nu: gk_call_pieces_in). `tab` is what a kernel finds them by: the
// shift from a byte to its piece, then each one's address and length (0: it
// is not there).
raw : GkPiecesImpl { GpuKit kit GkBBuf tab i n i shift ( Vec GpuPinned ) held }

: GkPieces { ( Arc GkPiecesImpl ) a }

@ GkPieces_share GkPieces t → GkPieces { ^ @ GkPieces { ( arc_clone [GkPiecesImpl] . t a ) } }

// The owner of one block of device memory, and the kit it was made on (held, so
// the kit — and its device — outlive it). `buf` is a block of the kit's pool,
// and goes back there. One of no pool holds what it is itself: a census
// kit's `host` bytes, a gk_pinned_buf's page-locked memory `pin`, a table's
// (GkPieces) own block `own`.
raw : GkMemImpl { GpuBuffer buf GpuKit kit ( Vec u ) host GpuPinned pin ? GpuRes own }

% Drop GkMemImpl {
    @ drop GkMemImpl x → v { ? != 0 . . x buf dptr { ( _gk_pool_give . x kit . x buf ) } {} }
}

: GkMem { ( Arc GkMemImpl ) a }

@ GkMem_share GkMem h → GkMem { ^ @ GkMem { ( arc_clone [GkMemImpl] . h a ) } }

@ GkMem_drop sink GkMem h → v {}

// The driver context a buffer lives in: its block's — or, for a buffer over
// memory something else owns (a gk_buf_wrap: no block), `kit`'s, which its
// wrapper vouched for. Every transfer goes through this context, whatever kit
// it is asked of, and a checked launch refuses a buffer of another one than
// its kit's.
@ _gk_mem_ctx ? GkMem m GpuKit kit → i {
    ?? m {
        T x → {
            : GkMemImpl b ( arc_get [GkMemImpl] . x a )
            ^ ? != 0 . . b buf dptr . . b buf ctx . ( gk_gpu . b kit ) ctx
        }
        F → { ^ . ( gk_gpu kit ) ctx }
    }
}

// Does it lie in the host's page-locked memory (gk_pinned_buf)?
@ _gk_mem_pinned ? GkMem m → b { ?? m { T x → { ^ ( gpu_pinned_ok . ( arc_get [GkMemImpl] . x a ) pin ) } F → { ^ F } } }

// What a graph that reads or writes the buffer holds (gpu_launch_held).
@ _gk_mem_keep ? GkMem m inout ( Vec GpuRes ) keep → v {
    ?? m {
        T x → {
            : GkMemImpl b ( arc_get [GkMemImpl] . x a )
            ?? . . b buf own { T r → { ( vec_push [GpuRes] keep ( GpuRes_share r ) ) } F → {} }
            ?? . . b pin own { T r → { ( vec_push [GpuRes] keep ( GpuRes_share r ) ) } F → {} }
            ?? . b own { T r → { ( vec_push [GpuRes] keep ( GpuRes_share r ) ) } F → {} }
        }
        F → {}
    }
}
