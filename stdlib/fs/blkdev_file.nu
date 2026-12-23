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

& `c` @ nurl_fd_open in s path i32 flags i32 mode → i32

// The attached files, by device number. Four is more images than any
// test opens at once; a fifth `blkfile_open` is refused rather than
// silently closing one somebody else is using.
@ blkfile_max → i { ^ 4 }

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

// How many writes a cut has dropped (a test proves its cut happened).
: ~ i g_blk_dropped 0

@ blkfile_cut_dropped → i { ^ g_blk_dropped }

@ __blkf_cut → b {
    ? < g_blk_cut_left 0 { ^ F } {}
    ? == g_blk_cut_left 0 { = g_blk_dropped + g_blk_dropped 1 ^ T } {}
    = g_blk_cut_left - g_blk_cut_left 1
    ^ F
}

// Per device number: the fd + 1 (0 = no file attached) and the sector
// count, in plain words (a table this small needs no Vec), and a
// read-only bit per device.
: ~ i g_blk_fd0 0
: ~ i g_blk_fd1 0
: ~ i g_blk_fd2 0
: ~ i g_blk_fd3 0
: ~ i g_blk_ns0 0
: ~ i g_blk_ns1 0
: ~ i g_blk_ns2 0
: ~ i g_blk_ns3 0
: ~ i g_blk_ro 0

@ __blkf_fd i dev → i {
    ? == dev 0 { ^ - g_blk_fd0 1 } {}
    ? == dev 1 { ^ - g_blk_fd1 1 } {}
    ? == dev 2 { ^ - g_blk_fd2 1 } {}
    ? == dev 3 { ^ - g_blk_fd3 1 } {}
    ^ - 0 1
}

@ __blkf_ns i dev → i {
    ? == dev 0 { ^ g_blk_ns0 } {}
    ? == dev 1 { ^ g_blk_ns1 } {}
    ? == dev 2 { ^ g_blk_ns2 } {}
    ? == dev 3 { ^ g_blk_ns3 } {}
    ^ 0
}

@ __blkf_ro i dev → b { ^ && >= dev 0 != 0 & >> g_blk_ro dev 1 }

@ __blkf_set i dev i fdp1 i ns b ro → v {
    ? == dev 0 { = g_blk_fd0 fdp1 = g_blk_ns0 ns } {}
    ? == dev 1 { = g_blk_fd1 fdp1 = g_blk_ns1 ns } {}
    ? == dev 2 { = g_blk_fd2 fdp1 = g_blk_ns2 ns } {}
    ? == dev 3 { = g_blk_fd3 fdp1 = g_blk_ns3 ns } {}
    = g_blk_ro ? ro | g_blk_ro << 1 dev & g_blk_ro ^^ << 1 dev 255
}

@ __blkf_attach i fd i sectors b ro → i {
    : ~ i dev 0
    ~ & < dev ( blkfile_max ) >= ( __blkf_fd dev ) 0 { = dev + dev 1 }
    ? >= dev ( blkfile_max ) { : i32 _c ( close # i32 fd ) ^ - 0 1 } {}
    ( __blkf_set dev + fd 1 sectors ro )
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
    : i fd # i ( nurl_fd_open path # i32 | ( posix_const `O_BINARY` ) ? writable o_rdwr o_rdonly # i32 0 )
    ? < fd 0 { ^ - 0 1 } {}
    : i size ( lseek # i32 fd 0 # i32 2 )
    ? < size 0 { : i32 _c ( close # i32 fd ) ^ - 0 1 } {}
    : i secs / size ( blk_sector_size )
    ? <= secs 0 { : i32 _c2 ( close # i32 fd ) ^ - 0 1 } {}
    ^ ( __blkf_attach fd secs ! writable )
}

// All `n` bytes of `p` to the file at `off`; F when the file took no more.
@ __blkf_put i fd * u p i n i off → b {
    : ~ i put 0
    ~ < put n {
        : i w ( nurl_pwrite # i32 fd # *u + # i p put - n put + off put )
        ? <= w 0 { ^ F } {}
        = put + put w
    }
    ^ T
}

// Create (or re-create) a file of exactly `sectors` sectors and attach
// to it, writable; its device number, or -1. The file is TRUNCATED: a
// formatter that reused the tail of a bigger image would leave
// structures the new one never wrote and cannot explain.
@ blkfile_create s path i sectors → i {
    ? <= sectors 0 { ^ - 0 1 } {}
    // A slot first: refusing AFTER the truncate would have destroyed the
    // file for nothing.
    : ~ i free 0
    ~ & < free ( blkfile_max ) >= ( __blkf_fd free ) 0 { = free + free 1 }
    ? >= free ( blkfile_max ) { ^ - 0 1 } {}
    : i flags | | | ( posix_const `O_RDWR` ) ( posix_const `O_CREAT` ) ( posix_const `O_TRUNC` ) ( posix_const `O_BINARY` )
    : i fd # i ( nurl_fd_open path # i32 flags # i32 420 )
    ? < fd 0 { ^ - 0 1 } {}
    // One zero sector written at the very end gives the file its full
    // length; the holes in between read as zeros, which is what a fresh
    // device gives you anyway.
    : ( Vec u ) z ( vec_with_cap [u] ( blk_sector_size ) )
    : ~ i k 0
    ~ < k ( blk_sector_size ) { ( vec_push [u] z # u 0 ) = k + k 1 }
    : i want ( blk_sector_size )
    ? ! ( __blkf_put fd # *u ( vec_data [u] z ) want * - sectors 1 want ) { : i32 _c ( close # i32 fd ) ^ - 0 1 } {}
    ^ ( __blkf_attach fd sectors F )
}

@ blkfile_close i dev → v {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ } {}
    : i _s ( nurl_fd_sync # i32 fd )
    : i32 _c ( close # i32 fd )
    ( __blkf_set dev 0 0 F )
}

// ── the seam ────────────────────────────────────────────────────────

@ nurl_blk_sector_count i dev → i {
    ^ ( __blkf_ns dev )
}

@ nurl_blk_read i dev i lba * u buf i nsec → i {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ - 0 1 } {}
    : i want * nsec ( blk_sector_size )
    : ~ i got 0
    ~ < got want {
        : i r ( nurl_pread # i32 fd # *u + # i buf got - want got + * lba ( blk_sector_size ) got )
        // (0: past the end of the file, which the device does not have)
        ? <= r 0 { ^ - 0 1 } {}
        = got + got r
    }
    ^ nsec
}

@ nurl_blk_write i dev i lba * u buf i nsec → i {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ - 0 1 } {}
    ? ( __blkf_ro dev ) { ^ - 0 1 } {}
    = g_blk_writes + g_blk_writes 1
    ? ( __blkf_cut ) { ^ nsec } {}
    : i want * nsec ( blk_sector_size )
    ? ! ( __blkf_put fd # *u buf want * lba ( blk_sector_size ) ) { ^ - 0 1 } {}
    ^ nsec
}

@ nurl_blk_flush i dev → i {
    : i fd ( __blkf_fd dev )
    ? < fd 0 { ^ - 0 1 } {}
    ? ( __blkf_ro dev ) { ^ 0 } {}
    ? == g_blk_cut_left 0 { ^ 0 } {}
    ^ ( nurl_fd_sync # i32 fd )
}
