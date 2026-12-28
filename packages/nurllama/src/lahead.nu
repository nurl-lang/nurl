// packages/nurllama/src/lahead.nu — what a load needs next, made ready beside
// it.
//
// The thread that loads a model copies tensors to the device one after
// another. Left to itself it also reads the file, a page fault at a time,
// and finds, zeroes and locks the memory of the matrices that stay in RAM
// (wstream.nu): a third of its time each, on one processor, while the disk
// and the others wait. Here a few threads touch the pages of the tensors to
// come, and one takes the memory.
//
//   ( la_none )                       → LoadAhead   nothing ahead
//   ( la_start kit gg mems bytes )    → LoadAhead   threads for a load of `gg`,
//                                                   `mems` pieces of locked
//                                                   memory of `bytes` each
//   ( la_at a gg ti )                               tensor ti is taken now: those
//                                                   behind it in the file, LA_BYTES
//                                                   of them, are asked for
//   ( la_mem a kit bytes )            → GpuPinned   the next piece (one made here
//                                                   when none is ahead of its size)
//
// Dropped, its threads end with the piece they are at.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`

// How far ahead of the load the file is read.
: i LA_BYTES 805306368

// The threads that read it, and what each takes at once: several page
// faults at a time are what makes a disk fast.
: i LA_READERS 4

: i LA_PIECE 8388608

: LaPart { i ti i off i n }

: LoadAhead {
    i mems  // the pieces of memory still to come
    i bytes  // … of this size
    ( Vec u ) asked  // 1: the tensor's pages are asked for
    ( Channel LaPart ) parts
    ( Channel GpuPinned ) mem
}

% Drop LoadAhead {
    @ drop LoadAhead a → v {
        ( chan_close [LaPart] . a parts )
        ( chan_close [GpuPinned] . a mem )
    }
}

@ la_none → LoadAhead { ^ @ LoadAhead { 0 0 ( vec_new [u] ) ( chan_new [LaPart] ) ( chan_new [GpuPinned] ) } }

// One byte of every page of bytes [off, off + n) of `b`: their sum.
@ __la_touch ( Slice u ) b i off i n → i {
    : ~ i sum 0
    : ~ i k off
    : i end ? < + off n ( slice_len [u] b ) + off n ( slice_len [u] b )
    ~ < k end {
        = sum + sum ( slice_byte b k )
        = k + k 4096
    }
    ^ sum
}

@ __la_read Gguf gg ( Channel LaPart ) parts → v {
    : ~ i sum 0
    : ~ b more T
    ~ more {
        ?? ( chan_recv [LaPart] parts ) {
            T p → {
                ?? ( gguf_tensor_at gg . p ti ) {
                    T t → { = sum + sum ( __la_touch ( gguf_tensor_bytes gg t ) . p off . p n ) }
                    F → {}
                }
            }
            F → { = more F }
        }
    }
    // (the sum is of no use but to be used: the reads have to happen)
    ? < sum 0 { ( nurl_eprint `` ) } {}
}

@ __la_lock GpuKit kit ( Channel GpuPinned ) mem i mems i bytes → v {
    : ~ i k 0
    ~ & < k mems ! ( chan_is_closed [GpuPinned] mem ) {
        : b _s ( chan_send [GpuPinned] mem ( gk_pinned kit bytes ) )
        = k + k 1
    }
}

@ la_start GpuKit kit Gguf gg i mems i bytes → LoadAhead {
    : ~ LoadAhead a ( la_none )
    ( __la_zeros . a asked ( gguf_n_tensors gg ) )
    : ~ i k 0
    ~ < k LA_READERS {
        : Gguf g ( Gguf_share gg )
        : ( Channel LaPart ) c ( Channel_share [LaPart] . a parts )
        ?? ( thread_spawn_owned \ → v { ( __la_read g c ) } ) { T t → { ( thread_detach t ) } F _ → {} }
        = k + k 1
    }
    ? > mems 0 {
        : GpuKit mk ( GpuKit_share kit )
        : ( Channel GpuPinned ) mc ( Channel_share [GpuPinned] . a mem )
        ?? ( thread_spawn_owned \ → v { ( __la_lock mk mc mems bytes ) } ) {
            T t → { ( thread_detach t ) = . a mems mems = . a bytes bytes }
            F _ → {}
        }
    } {}
    ^ a
}

@ __la_zeros ( Vec u ) v i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u 0 ) = k + k 1 }
}

// (Not the routed experts, which a load may leave in the file, nor a table
// longer than the whole stretch.)
@ la_at LoadAhead a Gguf gg i ti → v {
    : i nt ( vec_len [u] . a asked )
    ? | < ti 0 >= ti nt { ^ } {}
    : ~ i n 0
    : ~ i j ti
    ~ & < j nt < n LA_BYTES {
        ?? ( gguf_tensor_at gg j ) {
            T t → {
                ? | > . t nbytes LA_BYTES >= ( nurl_str_find ( string_data . t name ) `_exps.` ) 0 {} {
                    // (the one taken now is the loader's own to read)
                    ? & > j ti == ( vec_at [u] . a asked j ) # u 0 {
                        : ~ i off 0
                        ~ < off . t nbytes {
                            : b _s ( chan_send [LaPart] . a parts @ LaPart { j off LA_PIECE } )
                            = off + off LA_PIECE
                        }
                    } {}
                    ( vec_set [u] . a asked j # u 1 )
                    = n + n . t nbytes
                }
            }
            F → {}
        }
        = j + j 1
    }
}

@ la_mem inout LoadAhead a GpuKit kit i bytes → GpuPinned {
    ? & > . a mems 0 == bytes . a bytes {
        = . a mems - . a mems 1
        ?? ( chan_recv [GpuPinned] . a mem ) { T p → { ? ( gpu_pinned_ok p ) { ^ p } {} } F → {} }
    } {}
    ^ ( gk_pinned kit bytes )
}
