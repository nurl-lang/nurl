// stdlib/fs/blkdev_file.nu — a block device that is a file on a host.
//
// One of the three providers of the `nurl_blk_*` seam declared in
// `stdlib/hal/blockdev.nu`; the other two live in `unikernel/fs/`. This
// one exists so the filesystem above it can be developed, tested and
// fuzzed where `mkfs.vfat` and `fsck.vfat` are — an image built by the
// system's own tools, written by ours, and validated by theirs is a
// real oracle, which a filesystem checking its own work is not.
//
// It is also how a disk image gets BUILT for a guest: the same code
// that mounts a virtio device in the unikernel formats and fills a file
// here, so the image handed to `-drive` was written by the reader that
// will read it.
//
// `nurl_pread`/`nurl_pwrite`/`nurl_fd_sync` rather than the POSIX names:
// the offset is part of the call, so there is no file position to get
// out of step with a caller that interleaved two requests — and the
// MSVC CRT has none of `pread`, `pwrite` or `fsync`, so spelling them
// directly links everywhere except Windows. The shims are in
// `stdlib/runtime_core.c`, beside `nurl_file_sync`, which exists for
// the same reason.
//
// O_BINARY is ORed in unconditionally. It is 0 on every platform that
// has no text mode, and on the one that does, a device image read in
// text mode has its 0x0A bytes mangled — which is not a filesystem bug
// anyone would find by reading filesystem code.
$ `stdlib/core/vec.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/hal/blockdev.nu`

& `c` @ nurl_pread i32 fd *u buf i n i off → i

& `c` @ nurl_pwrite i32 fd in *u buf i n i off → i

& `c` @ nurl_fd_sync i32 fd → i

// The attached files, by device number. Eight is more images than any
// test opens at once; a ninth `blkfile_open` is refused rather than
// silently closing one somebody else is using.
@ blkfile_max → i { ^ 8 }

// A power cut, for crash tests: after `n` more sector-run writes (to any
// device) every write and flush is DROPPED while reporting success —
// what a machine that loses power mid-transaction looks like to the
// filesystem above. -1 (the default) never cuts.
: ~ i g_blk_cut_left - 0 1

@ blkfile_cut_after i n → v { = g_blk_cut_left n }

// How many sector-run writes reached (or, after a cut, would have
// reached) any device so far: where a crash test can place its cuts.
: ~ i g_blk_writes 0

@ blkfile_write_count → i { ^ g_blk_writes }

@ __blkf_cut → b {
    ? < g_blk_cut_left 0 { ^ F } {}
    ? == g_blk_cut_left 0 { ^ T } {}
    = g_blk_cut_left - g_blk_cut_left 1
    ^ F
}

: ~ ( Vec i ) g_blkfd 0  // -1 = slot free
: ~ ( Vec i ) g_blksectors 0
: ~ ( Vec i ) g_blkro 0
: ~ b g_blk_made F

@ __blkf_init → v {
    ? g_blk_made { ^ } {}
    = g_blk_made T
    = g_blkfd ( vec_new [i] )
    = g_blksectors ( vec_new [i] )
    = g_blkro ( vec_new [i] )
    : ~ i k 0
    ~ < k ( blkfile_max ) {
        ( vec_push [i] g_blkfd - 0 1 )
        ( vec_push [i] g_blksectors 0 )
        ( vec_push [i] g_blkro 0 )
        = k + k 1
    }
}

@ __blkf_get ( Vec i ) v i dev → i {
    ? | < dev 0 >= dev ( blkfile_max ) { ^ - 0 1 } {}
    ^ ?? ( vec_get [i] v dev ) { T x → x F → - 0 1 }
}

@ __blkf_fd i dev → i {
    ? ! g_blk_made { ^ - 0 1 } {}
    ^ ( __blkf_get g_blkfd dev )
}

@ __blkf_free_slot → i {
    ( __blkf_init )
    : ~ i k 0
    ~ < k ( blkfile_max ) {
        ? < ( __blkf_get g_blkfd k ) 0 { ^ k } {}
        = k + k 1
    }
    ^ - 0 1
}

@ __blkf_attach i fd i sectors b ro → i {
    : i dev ( __blkf_free_slot )
    ? < dev 0 { : i32 _c ( close # i32 fd ) ^ - 0 1 } {}
    : b _a ( vec_set [i] g_blkfd dev fd )
    : b _b ( vec_set [i] g_blksectors dev sectors )
    : b _c ( vec_set [i] g_blkro dev ? ro 1 0 )
    ^ dev
}

// Attach to `path` and answer its device number, or -1. `writable`
// false opens it read-only, which is what a checker wants and what stops
// a test from editing its own fixture. The size is measured, not asked
// for: a device is as many whole sectors as the file holds, and a
// trailing partial sector is not one.
@ blkfile_open s path b writable → i {
    : i o_rdonly ( posix_const `O_RDONLY` )
    : i o_rdwr ( posix_const `O_RDWR` )
    : i fd # i ( open path # i32 | ( posix_const `O_BINARY` ) ? writable o_rdwr o_rdonly )
    ? < fd 0 { ^ - 0 1 } {}
    : i size ( lseek # i32 fd 0 # i32 2 )
    ? < size 0 { : i32 _c ( close # i32 fd ) ^ - 0 1 } {}
    : i secs / size ( blk_sector_size )
    ? <= secs 0 { : i32 _c2 ( close # i32 fd ) ^ - 0 1 } {}
    ^ ( __blkf_attach fd secs ! writable )
}

// Create (or re-create) a file of exactly `sectors` sectors and attach
// to it, writable; its device number, or -1. The file is TRUNCATED: a
// formatter that reused the tail of a bigger image would leave
// structures the new one never wrote and cannot explain.
@ blkfile_create s path i sectors → i {
    ? <= sectors 0 { ^ - 0 1 } {}
    : i flags | | | ( posix_const `O_RDWR` ) ( posix_const `O_CREAT` ) ( posix_const `O_TRUNC` ) ( posix_const `O_BINARY` )
    : i fd # i ( open path # i32 flags # i32 420 )
    ? < fd 0 { ^ - 0 1 } {}
    // One zero sector written at the very end gives the file its full
    // length; the holes in between read as zeros, which is what a fresh
    // device gives you anyway.
    : ( Vec u ) z ( vec_with_cap [u] ( blk_sector_size ) )
    : ~ i k 0
    ~ < k ( blk_sector_size ) { ( vec_push [u] z # u 0 ) = k + k 1 }
    : i want ( blk_sector_size )
    : i wrote ( nurl_pwrite # i32 fd # *u ( vec_data [u] z ) want * - sectors 1 want )
    ? != wrote want { : i32 _c ( close # i32 fd ) ^ - 0 1 } {}
    ^ ( __blkf_attach fd sectors F )
}

@ blkfile_close i dev → v {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ } {}
    : i _s ( nurl_fd_sync # i32 fd )
    : i32 _c ( close # i32 fd )
    : b _a ( vec_set [i] g_blkfd dev - 0 1 )
    : b _b ( vec_set [i] g_blksectors dev 0 )
    : b _r ( vec_set [i] g_blkro dev 0 )
}

// ── the seam ────────────────────────────────────────────────────────

@ nurl_blk_sector_count i dev → i {
    ? < ( __blkf_fd dev ) 0 { ^ 0 } {}
    ^ ( __blkf_get g_blksectors dev )
}

@ nurl_blk_read i dev i lba * u buf i nsec → i {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ - 0 1 } {}
    : i want * nsec ( blk_sector_size )
    : i got ( nurl_pread # i32 fd # *u buf want * lba ( blk_sector_size ) )
    ? != got want { ^ - 0 1 } {}
    ^ nsec
}

@ nurl_blk_write i dev i lba * u buf i nsec → i {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ - 0 1 } {}
    ? == ( __blkf_get g_blkro dev ) 1 { ^ - 0 1 } {}
    = g_blk_writes + g_blk_writes 1
    ? ( __blkf_cut ) { ^ nsec } {}
    : i want * nsec ( blk_sector_size )
    : i put ( nurl_pwrite # i32 fd # *u buf want * lba ( blk_sector_size ) )
    ? != put want { ^ - 0 1 } {}
    ^ nsec
}

@ nurl_blk_flush i dev → i {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ - 0 1 } {}
    ? == ( __blkf_get g_blkro dev ) 1 { ^ 0 } {}
    ? == g_blk_cut_left 0 { ^ 0 } {}
    ^ ( nurl_fd_sync # i32 fd )
}
