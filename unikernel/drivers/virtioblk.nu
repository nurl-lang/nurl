// unikernel/drivers/virtioblk.nu — sectors in, sectors out, over a real
// device.
//
// The same shape as `drivers/virtionet.nu`: the ring bookkeeping is
// `hal/virtq.nu`, the register protocol is `hal/virtio.nu`, the memory is
// `virtdev.nu`'s. virtio-blk is the simpler of the two —
// ONE queue, and a request is three descriptors: a header the driver
// writes, the data, and one status byte the device writes.
//
// SYNCHRONOUS ON PURPOSE. Every request is submitted and then waited
// for. A filesystem call is already a blocking call in every caller
// above it, the guest has one vCPU, and an asynchronous block layer
// would buy queue depth that a cooperative scheduler with one core has
// nothing to do with. What it would cost is a completion path that runs
// while a filesystem is halfway through a directory — which is the bug
// class this avoids entirely rather than manages.
//
// NO BOUNCE, NO COPY. The caller's own buffer is handed straight to the
// device, so what takes one is `raw`: the caller says how much memory is
// there. A request is over, one way or the other, when these functions
// return: a device that never answers is reset, or it would write into
// that memory after its owner released it. Everything else the device sees
// is `virtdev.nu`'s.
$ `stdlib/core/vec.nu`
$ `stdlib/hal/virtio.nu`
$ `unikernel/drivers/virtdev.nu`

// virtio-blk has exactly one queue: requests in, completions out.
@ vblk_q → i { ^ 0 }

@ vblk_type_in → i { ^ 0 }

@ vblk_type_out → i { ^ 1 }

@ vblk_type_flush → i { ^ 4 }

@ vblk_hdr_len → i { ^ 16 }

// The request unit is 512 bytes REGARDLESS of what the device reports
// as its logical block size: `sector` in a request header counts
// 512-byte units (spec 1.1 §5.2.6). A driver that scaled by `blk_size`
// would address the right byte on a 512-byte device and eight times too
// far on a 4096-byte one.
@ vblk_sector → i { ^ 512 }

// The feature bits this driver knows about.
@ vblk_f_ro → i { ^ 32 }  // bit 5: the device refuses writes
@ vblk_f_flush → i { ^ 512 }  // bit 9: the device has a cache to flush

// How often a request looks for its answer before it gives up. A device
// that never completes a request is a machine that hangs with no message,
// and "the disk stopped answering" is something a caller can report where a
// freeze is not. Large, because it is a backstop, not a timeout.
@ vblk_patience → i { ^ 2000000000 }

// Dropping it resets the device (virtdev.nu).
: VirtioBlk {
    VirtDev dev
    i capacity  // in 512-byte sectors
    b flush_ok
    b readonly
    i patience
}

@ vblk_none → VirtioBlk { ^ @ VirtioBlk { ( vd_none ) 0 F T 0 } }

// Capacity is a 64-bit little-endian count of 512-byte sectors at
// config offset 0. One no sector number could reach is taken for none.
@ __read_capacity VirtDev d → i {
    : ~ i c 0
    : ~ i k 0
    ~ < k 8 {
        = c | c << ( vd_config_u8 d k ) * 8 k
        = k + k 1
    }
    ^ ? < c 0 0 c
}

// Bring up the `which`-th virtio-blk device the command line names (from 0,
// in the order the `virtio_mmio.device=` entries appear — the order
// Unikraft numbers `bd0`, `bd1`, … in). One that is not vblk_ready means
// there is no such device — a fact about the machine, not an error. A device
// that is there but will not come up still takes its number: renumbering the
// disks after it would mount the wrong volume.
@ vblk_open i which i qsize → VirtioBlk {
    : ~ VirtDev d ( vd_find ( vio_id_block ) which )
    // What the device offers decides what we ask for. FLUSH is the one
    // that matters: without it there is no way to make a write durable,
    // and a filesystem promising `fsync` over a device that cannot do
    // it would be promising something nobody can deliver. Asking for a
    // bit the device does not offer is harmless — the negotiation ANDs
    // them — but knowing WHICH we got is not, so it is read here.
    : i offered ( vd_features d 0 )
    : b has_flush != 0 & offered ( vblk_f_flush )
    : b is_ro != 0 & offered ( vblk_f_ro )
    ? ! ( vd_init d ? has_flush ( vblk_f_flush ) 0 ) { ^ ( vblk_none ) } {}
    // Three descriptors go into one request, so a queue shorter than
    // that can never carry one.
    ? < ( vd_add_queue d qsize ( vblk_hdr_len ) ) 4 { ^ ( vblk_none ) } {}
    : i capacity ( __read_capacity d )
    ( vd_driver_ok d )
    ^ @ VirtioBlk { d capacity has_flush is_ro ( vblk_patience ) }
}

@ vblk_ready VirtioBlk d → b { ^ . . d dev ok }

@ vblk_capacity VirtioBlk d → i { ^ ? ( vblk_ready d ) . d capacity 0 }

@ vblk_readonly VirtioBlk d → b { ^ . d readonly }

// The header — the type, a reserved word, the sector — and after it a
// status no device answers.
@ __header i type i sector → ( Vec u ) {
    : ( Vec u ) h ( vec_with_cap [u] + ( vblk_hdr_len ) 1 )
    ( vec_push_word_u8 h type 8 F )
    ( vec_push_word_u8 h sector 8 F )
    ( vec_push [u] h # u 255 )
    ^ h
}

// One request, submitted and waited for. `nbytes` is 0 for a request with
// no data (FLUSH), in which case the chain is two descriptors.
//
// The three descriptors are allocated BEFORE anything is published: a
// partially built chain on the available ring is a chain the device
// will follow into whatever the `next` field happened to hold.
// SAFETY: requires that `buf` holds `nbytes` bytes.
raw @ __request inout VirtioBlk d i type i sector * u buf i nbytes b dev_writes → b {
    : i q ( vblk_q )
    : i dh ?? ( vd_take . d dev q ) { T x → x F → -1 }
    : i ds ?? ( vd_take . d dev q ) { T x → x F → -1 }
    : i dd ? > nbytes 0 ?? ( vd_take . d dev q ) { T x → x F → -1 } -1
    : ( Vec u ) h ( __header type sector )
    : b filled && ( vd_fill . d dev q dh 0 h 0 ( vblk_hdr_len ) ) ( vd_fill . d dev q ds 0 h ( vblk_hdr_len ) 1 )
    ? ! && filled ( vd_post_chain . d dev q dh ( vblk_hdr_len ) buf nbytes dev_writes dd ds ) {
        ( vd_give_back . d dev q dh )
        ( vd_give_back . d dev q ds )
        ( vd_give_back . d dev q dd )
        ^ F
    } {}

    ^ ( __await d dh ds )
}

// Wait for the request whose chain starts at `dh` and whose status is buffer
// `ds`: T when the device says it went well. Either way the device is done
// with its memory after.
@ __await inout VirtioBlk d i dh i ds → b {
    : i q ( vblk_q )
    : ~ i spins 0
    : ~ b done F
    ~ && ! done < spins . d patience {
        // (The one request there is: another chain's number is not its end.)
        ?? ( vd_done . d dev q ) { T got → { = done == . got desc dh } F → {} }
        = spins + spins 1
    }
    ( vd_isr_ack . d dev )
    ? ! done {
        // The device still holds the address of `buf`, whose
        // owner is about to have it back.
        ( vd_stop . d dev )
        ^ F
    } {}
    ( vd_give_back . d dev q dh )
    ^ == ( vd_byte . d dev q ds 0 ) 0
}

// Are `nsec` sectors from `lba` on the device? (lba + nsec is never formed:
// it wraps.)
@ __on_device VirtioBlk d i lba i nsec → b {
    : i cap ( vblk_capacity d )
    ^ && && >= lba 0 > nsec 0 && <= lba cap <= nsec - cap lba
}

// SAFETY: requires that `buf` holds `nsec` sectors.
raw @ vblk_read inout VirtioBlk d i lba * u buf i nsec → b {
    ? ! ( __on_device d lba nsec ) { ^ F } {}
    ^ ( __request d ( vblk_type_in ) lba buf * nsec ( vblk_sector ) T )
}

// SAFETY: requires that `buf` holds `nsec` sectors.
raw @ vblk_write inout VirtioBlk d i lba * u buf i nsec → b {
    ? | . d readonly ! ( __on_device d lba nsec ) { ^ F } {}
    ^ ( __request d ( vblk_type_out ) lba buf * nsec ( vblk_sector ) F )
}

// A device that never negotiated FLUSH has no volatile cache to flush,
// so success is the truthful answer — not a refusal, and not a request
// the device would reject as unsupported.
// SAFETY: the request carries no data, so its null address is never used.
unsafe @ vblk_flush inout VirtioBlk d → b {
    ? ! ( vblk_ready d ) { ^ F } {}
    ? | . d readonly ! . d flush_ok { ^ T } {}
    ^ ( __request d ( vblk_type_flush ) 0 # *u 0 0 F )
}
