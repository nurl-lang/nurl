// unikernel/fs/blkdev_virtio.nu — the block device is a virtio-blk
// device.
//
// The guest's half of the pair whose other half is `blkdev_none.nu`:
// four functions, chosen by the build, so the filesystem above has one
// seam rather than a conditional. Everything real is in
// `drivers/virtioblk.nu`; this file is the adapter that turns a driver
// object into the four calls `stdlib/hal/blockdev.nu` declares.
//
// Device N is the N-th virtio-blk device on the command line (see
// `vblk_open`). Each is opened ON FIRST USE and the attempt is made
// once. A machine with no disk asks the command line once per number,
// gets no device, and answers "zero sectors" for ever after — rather
// than re-probing MMIO registers on every read of a filesystem that is
// not there.
$ `stdlib/core/vec.nu`
$ `stdlib/hal/mmio.nu`
$ `stdlib/hal/virtq.nu`
$ `stdlib/hal/virtio.nu`
$ `stdlib/hal/blockdev.nu`
$ `unikernel/drivers/virtioblk.nu`

@ blkdev_virtio_max → i { ^ 8 }

// Per device number: the driver object's address, 0 when there is none,
// and whether the command line was already asked.
: ~ ( Vec i ) g_blks 0
: ~ ( Vec i ) g_probed 0
: ~ b g_blks_made F

@ __blkv_at ( Vec i ) v i k → i { ^ ?? ( vec_get [i] v k ) { T x → x F → 0 } }

// The only function that touches the table, so the one place that
// vouches (as `unsafe`) that nothing races on it: the guest's block
// layer is driven from one context.
unsafe @ __blkdev i dev → *VirtioBlk {
    ? | < dev 0 >= dev ( blkdev_virtio_max ) { ^ # *VirtioBlk 0 } {}
    ? ! g_blks_made {
        = g_blks_made T
        = g_blks ( vec_new [i] )
        = g_probed ( vec_new [i] )
        : ~ i k 0
        ~ < k ( blkdev_virtio_max ) {
            ( vec_push [i] g_blks 0 )
            ( vec_push [i] g_probed 0 )
            = k + k 1
        }
    } {}
    : i have ( __blkv_at g_blks dev )
    ? != have 0 { ^ # *VirtioBlk have } {}
    ? != ( __blkv_at g_probed dev ) 0 { ^ # *VirtioBlk 0 } {}
    : b _p ( vec_set [i] g_probed dev 1 )
    : *VirtioBlk d ( vblk_open dev 16 )
    ? ! ( vblk_ready d ) { ^ # *VirtioBlk 0 } {}
    : b _s ( vec_set [i] g_blks dev # i d )
    ^ d
}

unsafe @ nurl_blk_sector_count i dev → i {
    : *VirtioBlk d ( __blkdev dev )
    ? == # i d 0 { ^ 0 } {}
    ^ ( vblk_capacity d )
}

unsafe @ nurl_blk_read i dev i lba s buf i nsec → i {
    : *VirtioBlk d ( __blkdev dev )
    ? == # i d 0 { ^ - 0 1 } {}
    ^ ? ( vblk_read d lba buf nsec ) nsec - 0 1
}

unsafe @ nurl_blk_write i dev i lba s buf i nsec → i {
    : *VirtioBlk d ( __blkdev dev )
    ? == # i d 0 { ^ - 0 1 } {}
    ^ ? ( vblk_write d lba buf nsec ) nsec - 0 1
}

unsafe @ nurl_blk_flush i dev → i {
    : *VirtioBlk d ( __blkdev dev )
    ? == # i d 0 { ^ - 0 1 } {}
    ^ ? ( vblk_flush d ) 0 - 0 1
}

// Whether the DEVICE refuses writes, which is a different question from
// whether the volume was mounted read-only: `-drive …,readonly=on` is
// the hypervisor's decision and `disk=ro` is ours.
unsafe @ nurl_blk_device_readonly i dev → i {
    : *VirtioBlk d ( __blkdev dev )
    ? == # i d 0 { ^ 1 } {}
    ^ ? ( vblk_readonly d ) 1 0
}
