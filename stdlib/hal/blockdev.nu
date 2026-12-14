// stdlib/hal/blockdev.nu — the seam a filesystem sits on: a numbered
// array of 512-byte sectors, and nothing else.
//
// WHY IT IS SPELLED AS FFI. The four `nurl_blk_*` symbols below are
// DECLARED here and DEFINED by whichever provider the build links —
// `stdlib/fs/blkdev_file.nu` on a host, `unikernel/fs/blkdev_virtio.nu`
// in a guest, `unikernel/fs/blkdev_none.nu` in a guest with no disk.
// That is the same trick `stdlib/std/net.nu` plays with `nurl_tcp_*`
// and `unikernel/net/sockets.nu` answers: a NURL definition supersedes
// an FFI declaration of the same name, so the layer above compiles on
// its own and the machine underneath is chosen at link time rather
// than by a conditional.
//
// WIDTHS. Every one of them returns `i` — 64 bits — because a provider
// written in C returning `int` would have its negative answers read
// through a register whose top half a `movl` had just zeroed, which is
// the bug class that made the guest read `-1` as 4294967295 and take a
// refusal for a success. A C provider must return `long long`.
//
// SECTORS ARE 512 BYTES, always. That is not a simplification of
// virtio: the virtio-blk request unit IS 512 bytes regardless of what
// the device reports as its logical block size (spec 1.1 §5.2.6), and
// a host file is whatever we say it is. A filesystem whose own idea of
// a sector differs says so and refuses to mount rather than reading
// every structure at the wrong offset.
//
// DEVICES ARE NUMBERED. Every call names the device it means, from 0:
// a guest may be handed several disks (Unikraft Cloud's `bd0`, `bd1`, …,
// each mounted where `vfs.fstab` says), and a host test may open several
// image files at once. A number the provider does not have answers like
// a missing device — zero sectors, every transfer refused.
$ `stdlib/core/vec.nu`

& `libc` @ nurl_blk_sector_count i dev → i

& `libc` @ nurl_blk_read i dev i lba *u buf i nsec → i

& `libc` @ nurl_blk_write i dev i lba in *u buf i nsec → i

& `libc` @ nurl_blk_flush i dev → i

@ blk_sector_size → i { ^ 512 }

// How many sectors the device has; 0 means there is no device, which
// is a fact about the machine rather than an error.
@ blk_sector_count i dev → i {
    ? < dev 0 { ^ 0 } {}
    : i n ( nurl_blk_sector_count dev )
    ^ ? < n 0 0 n
}

@ blk_present i dev → b { ^ > ( blk_sector_count dev ) 0 }

// The three calls below take a byte offset INTO a Vec rather than a
// bare pointer, so the bounds check happens once, here, instead of at
// every caller — and a caller that got it wrong reads a refusal rather
// than the allocator's neighbouring bytes.
@ __blk_ptr ( Vec u ) buf i off i nbytes → i {
    : i len ( vec_len [u] buf )
    ? | < off 0 > off len { ^ 0 } {}
    // (off + nbytes is never formed: a large count wraps it past the test)
    ? | < nbytes 0 > nbytes - len off { ^ 0 } {}
    ^ + # i ( vec_data [u] buf ) off
}

@ __blk_range_ok i dev i lba i nsec → b {
    ? < lba 0 { ^ F } {}
    ? <= nsec 0 { ^ F } {}
    : i cap ( blk_sector_count dev )
    ? == cap 0 { ^ F } {}
    // lba in [0, cap], then nsec against what is left — lba + nsec wraps.
    ? | > lba cap > nsec - cap lba { ^ F } {}
    ^ T
}

@ blk_read i dev ( Vec u ) buf i off i lba i nsec → b {
    : i p ( __blk_ptr buf off * nsec ( blk_sector_size ) )
    ? == p 0 { ^ F } {}
    ^ ( blk_read_raw dev # s p lba nsec )
}

@ blk_write i dev ( Vec u ) buf i off i lba i nsec → b {
    : i p ( __blk_ptr buf off * nsec ( blk_sector_size ) )
    ? == p 0 { ^ F } {}
    ^ ( blk_write_raw dev # s p lba nsec )
}

// The same two, straight at a pointer. A filesystem transferring whole
// sectors into a caller's buffer has nowhere to put a Vec, and copying
// through one would double every byte of every read.
@ blk_read_raw i dev * u buf i lba i nsec → b {
    ? ! ( __blk_range_ok dev lba nsec ) { ^ F } {}
    ^ == ( nurl_blk_read dev lba buf nsec ) nsec
}

@ blk_write_raw i dev * u buf i lba i nsec → b {
    ? ! ( __blk_range_ok dev lba nsec ) { ^ F } {}
    ^ == ( nurl_blk_write dev lba buf nsec ) nsec
}

// Everything written is on the medium when this returns true. A
// provider that cannot promise that must answer false rather than
// zero-with-a-shrug: `fsync` returning success is the one lie a
// write-ahead log cannot survive.
@ blk_flush i dev → b {
    ? < dev 0 { ^ F } {}
    ^ == ( nurl_blk_flush dev ) 0
}
