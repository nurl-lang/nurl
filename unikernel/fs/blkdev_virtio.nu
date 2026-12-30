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
$ `unikernel/drivers/virtioblk.nu`

@ blkdev_virtio_max → i { ^ 8 }

// Per device number: the driver, one that is not ready when there is none,
// and whether the command line was already asked.
: BlkSlot { VirtioBlk disk b asked }

: ~ ( Vec BlkSlot ) g_blks 0
: ~ b g_blks_made F

// The device's table entry, opened on first use, handed to `f`; `none` for a
// number that has no entry.
// SAFETY: the one function that touches the table. Nothing races on it: the
// guest is one CPU without preemption, and a request waits without yielding,
// so no `f` is entered while another runs.
unsafe @ __with_blk i dev i none ( @ i inout VirtioBlk ) f → i {
    ? ! g_blks_made {
        = g_blks_made T
        = g_blks ( vec_new [BlkSlot] )
        : ~ i k 0
        ~ < k ( blkdev_virtio_max ) {
            ( vec_push [BlkSlot] g_blks @ BlkSlot { ( vblk_none ) F } )
            = k + k 1
        }
    } {}
    ^ ( vec_apply [BlkSlot i] g_blks dev none \ inout BlkSlot b → i {
        ? ! . b asked {
            = . b asked T
            = . b disk ( vblk_open dev 16 )
        } {}
        ^ ( f . b disk )
    } )
}

@ nurl_blk_sector_count i dev → i {
    ^ ( __with_blk dev 0 \ inout VirtioBlk d → i { ^ ( vblk_capacity d ) } )
}

// SAFETY: requires that `buf` holds `nsec` sectors.
raw @ nurl_blk_read i dev i lba * u buf i nsec → i {
    ^ ( __with_blk dev -1 \ inout VirtioBlk d → i { ^ ? ( vblk_read d lba buf nsec ) nsec -1 } )
}

// SAFETY: requires that `buf` holds `nsec` sectors.
raw @ nurl_blk_write i dev i lba * u buf i nsec → i {
    ^ ( __with_blk dev -1 \ inout VirtioBlk d → i { ^ ? ( vblk_write d lba buf nsec ) nsec -1 } )
}

@ nurl_blk_flush i dev → i {
    ^ ( __with_blk dev -1 \ inout VirtioBlk d → i { ^ ? ( vblk_flush d ) 0 -1 } )
}

// Whether the DEVICE refuses writes, which is a different question from
// whether the volume was mounted read-only: `-drive …,readonly=on` is
// the hypervisor's decision and `disk=ro` is ours.
@ nurl_blk_device_readonly i dev → i {
    ^ ( __with_blk dev 1 \ inout VirtioBlk d → i { ^ ? ( vblk_readonly d ) 1 0 } )
}
