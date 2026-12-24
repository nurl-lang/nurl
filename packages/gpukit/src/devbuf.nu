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
// holds at least 4 bytes (gk_bbuf_of refuses anything else).
raw : GkBBuf {
    i dptr
    i n
    ? GkMem mem
}

// Bytes in pieces: page-locked memory of the host in parts that come and go,
// one after another for the kernels that read them (dev.nu: gk_pieces;
// checked.nu: gk_call_pieces_in). `tab` is what a kernel finds them by: the
// shift from a byte to its piece, then each one's address and length (0: it
// is not there).
raw : GkPiecesImpl { GpuKit kit GkBuf tab i n i shift ( Vec GpuPinned ) held }

: GkPieces { ( Arc GkPiecesImpl ) a }

@ GkPieces_share GkPieces t → GkPieces { ^ @ GkPieces { ( arc_clone [GkPiecesImpl] . t a ) } }

// The owner of one pooled block: its device pointer and the kit whose
// pool it came from (held, so the kit — and its device — outlive it).
// A census kit's block is `host` itself — bytes this owner holds, given
// back to no pool — and a gk_pinned_buf's the page-locked memory `pin`.
raw : GkMemImpl { i dptr GpuKit kit ( Vec u ) host GpuPinned pin }

% Drop GkMemImpl {
    @ drop GkMemImpl x → v { ? & == 0 ( vec_len [u] . x host ) ! ( gpu_pinned_ok . x pin ) { ( _gk_pool_give . x kit . x dptr ) } {} }
}

: GkMem { ( Arc GkMemImpl ) a }

@ GkMem_share GkMem h → GkMem { ^ @ GkMem { ( arc_clone [GkMemImpl] . h a ) } }

@ GkMem_drop sink GkMem h → v {}

// The device a buffer lives on: its block's kit's — the kit it was
// allocated through — or, for a buffer over memory something else owns (a
// gk_buf_wrap: no block), `kit`'s, which its wrapper vouched for. Every
// transfer goes through this device's context, whatever kit it is asked
// of, and a checked launch refuses a buffer of another device than its own.
@ _gk_mem_gpu ? GkMem m GpuKit kit → Gpu {
    ?? m {
        T x → { ^ ( gk_gpu . ( arc_get [GkMemImpl] . x a ) kit ) }
        F → { ^ ( gk_gpu kit ) }
    }
}

// Does it lie in the host's page-locked memory (gk_pinned_buf)?
@ _gk_mem_pinned ? GkMem m → b { ?? m { T x → { ^ ( gpu_pinned_ok . ( arc_get [GkMemImpl] . x a ) pin ) } F → { ^ F } } }

@ _gk_buf_gpu GkBuf b GpuKit kit → Gpu { ^ ( _gk_mem_gpu . b mem kit ) }

@ _gk_hbuf_gpu GkHBuf b GpuKit kit → Gpu { ^ ( _gk_mem_gpu . b mem kit ) }

@ _gk_bbuf_gpu GkBBuf b GpuKit kit → Gpu { ^ ( _gk_mem_gpu . b mem kit ) }
