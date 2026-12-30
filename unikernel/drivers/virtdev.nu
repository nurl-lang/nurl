// unikernel/drivers/virtdev.nu — a virtio-mmio device and the memory it
// reads and writes: all of the drivers' raw access.
//
// A device is a bus master. It is handed physical addresses, and from
// then on it reads and writes that memory whenever it likes, until it is
// reset. So a `VirtDev` owns both sides: the register window, and every
// ring and buffer whose address the device was ever given. Rings and
// buffers are never moved or released while the device may use them: a
// buffer is made once, at its full size, and dropping a VirtDev resets the
// device before its memory goes.
//
// Every function here takes any queue number, descriptor, offset and
// length, and refuses the ones that name nothing; so the drivers above
// (virtionet.nu, virtioblk.nu) are checked code. The one exception is
// `vd_post_chain`, which hands the device its caller's own memory: it is
// `raw`.
//
// A buffer belongs to a descriptor: descriptor `k` of a queue, when it is
// one of ours, always names buffer `k`, made the first time `k` is used.
// The pool therefore never outgrows the queue, and a buffer is chosen by
// an index of ours, never by an address read back from the ring.
//
// PHYSICAL ADDRESSES. The guest identity-maps the low 4 GiB, so virtual
// equals physical here. That is a property of this target and not of
// virtio: under a mapping that is not the identity, `__phys` is the one
// place that translates.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/hal/mmio.nu`
$ `stdlib/hal/virtq.nu`
$ `stdlib/hal/virtio.nu`

& `c` @ nurl_boot_cmdline → s

// One queue: its ring, and buffer `k` for descriptor `k`, `size` bytes each
// (empty until the descriptor is first used).
raw : VirtQueue { Virtq ring ( Vec ( Vec u ) ) bufs i size }

// `window` is the size of the register window at `base`. `ok` is F where
// there is no device, or it was stopped.
raw : VirtDev { i base i window b ok ( Vec VirtQueue ) queues }

// A completed request: the head of its chain, and how many bytes the
// device says it wrote. That number is the DEVICE's: nothing here or
// above may take it for the size of a buffer.
: VirtDone { i desc i written }

// SAFETY: `base` is a window vd_find probed. The device forgets every ring
// and buffer in the reset; the fields that own them are dropped after this.
% Drop VirtDev { unsafe @ drop VirtDev self → v { ? . self ok { ( virtio_reset . self base ) } {} } }

// SAFETY: `ok` is F, and nothing here uses the address of a device that is not.
unsafe @ vd_none → VirtDev { ^ @ VirtDev { 0 0 F ( vec_new [VirtQueue] ) } }

// The `which`-th device (from 0, in the order of the command line's
// `virtio_mmio.device=` entries) whose virtio id is `kind`; `ok` is F where
// there is no such device.
// SAFETY: `base` comes only from the kernel command line, where the host (or
// boot/fdt.c, from the device tree) names the windows this machine has, each
// at least 256 bytes of registers.
unsafe @ vd_find i kind i which → VirtDev {
    : s cl ( nurl_boot_cmdline )
    : i n ( virtio_mmio_count cl )
    : ~ i k 0
    : ~ i seen 0
    ~ < k n {
        : VioMmioDev d ( virtio_mmio_from_cmdline cl k )
        ? && && != . d base 0 >= . d size ( vio_reg_config ) == ( virtio_probe . d base ) kind {
            ? == seen which { ^ @ VirtDev { . d base . d size T ( vec_new [VirtQueue] ) } } {}
            = seen + seen 1
        } {}
        = k + k 1
    }
    ^ ( vd_none )
}

// ── the register window ─────────────────────────────────────────────
//
// SAFETY, for all of them: `base` is vd_find's window while `ok` holds, and
// the registers they use lie in its first 256 bytes.

// SAFETY: the window (above).
unsafe @ vd_features VirtDev d i word → i {
    ^ ? . d ok ( virtio_device_features . d base word ) 0
}

// Reset the device and agree on VERSION_1 and those of the `want` bits it
// offers. F when it refuses.
// SAFETY: the window (above).
unsafe @ vd_init VirtDev d i want → b { ^ && . d ok ( virtio_init . d base want ) }

// SAFETY: the window (above).
unsafe @ vd_driver_ok VirtDev d → v { ? . d ok { ( virtio_driver_ok . d base ) } {} }

// SAFETY: the window (above).
unsafe @ vd_notify VirtDev d i q → v { ? . d ok { ( virtio_notify . d base q ) } {} }

// SAFETY: the window (above).
unsafe @ vd_isr_ack VirtDev d → v { ? . d ok { ( virtio_isr_ack . d base ( virtio_isr . d base ) ) } {} }

// A byte of the device's configuration, 0 outside its window. A 32-bit read
// at the aligned word and a shift is what a device that only answers word
// reads needs, and works either way.
// SAFETY: the aligned word around `off` lies in the window.
unsafe @ vd_config_u8 VirtDev d i off → i {
    ? | ! . d ok | < off 0 >= off - & . d window ~ 3 ( vio_reg_config ) { ^ 0 } {}
    : i word ( mmio_read32 + + . d base ( vio_reg_config ) & off ~ 3 )
    ^ & >> word * 8 & off 3 255
}

// Take the device off its queues for good: it is reset as its value is dropped,
// and only then are the rings and buffers it was handed.
@ vd_stop inout VirtDev d → v { = d ( vd_none ) }

// ── the queues ──────────────────────────────────────────────────────

// SAFETY: hands out an address, and its callers give it to a device only
// where the Vec stays at that address until the device's reset.
raw @ __phys ( Vec u ) v → i { ^ # i ( vec_data [u] v ) }

// Give the device its next queue: at most `want` descriptors, with a buffer
// of `size` bytes each. Answers how many descriptors it got, a power of two,
// or 0 when the device has no such queue.
// SAFETY: the ring is `virtq_layout_size n` bytes, which the three offsets lie
// in, and the Virtq pushed here is never replaced or dropped before the
// device is reset (`% Drop VirtDev`).
unsafe @ vd_add_queue inout VirtDev d i want i size → i {
    ? ! . d ok { ^ 0 } {}
    : i q ( vec_len [VirtQueue] . d queues )
    : i most ( virtio_queue_max . d base q )
    : i room ? < want most want most
    ? | < room 1 < size 1 { ^ 0 } {}
    : ~ i n 1
    ~ && <= * 2 n room < n 32768 { = n * 2 n }
    : Virtq ring ( virtq_new n )
    : i at ( __phys ( virtq_mem ring ) )
    : b live ( virtio_queue_setup . d base q n + at ( vq_desc_off ) + at ( vq_avail_off n ) + at ( vq_used_off n ) )
    : ( Vec ( Vec u ) ) bufs ( vec_with_cap [( Vec u )] n )
    : ~ i k 0
    ~ < k n { ( vec_push [( Vec u )] bufs ( vec_new [u] ) ) = k + k 1 }
    // (kept even where the device refused it: it was told the addresses)
    ( vec_push [VirtQueue] . d queues @ VirtQueue { ring bufs size } )
    ^ ? live n 0
}

@ __vd_has VirtDev d i q i desc → b {
    ? ! && . d ok && >= q 0 < q ( vec_len [VirtQueue] . d queues ) { ^ F } {}
    ^ && >= desc 0 < desc ( vec_len [( Vec u )] . ( vec_at [VirtQueue] . d queues q ) bufs )
}

// A free descriptor of queue `q`, and its buffer with it; F when there is
// none.
// SAFETY: a buffer is made once and keeps its address: only an empty one,
// which the device was never told of, is replaced here, and nothing else
// grows, replaces or drops one.
unsafe @ vd_take VirtDev d i q → ?i {
    ? ! ( __vd_has d q 0 ) { ^ @ ?i { F 0 } } {}
    : VirtQueue vq ( vec_at [VirtQueue] . d queues q )
    : ?i got ( virtq_alloc_desc . vq ring )
    ?? got {
        T k → {
            ? ! ( __vd_has d q k ) { ^ @ ?i { F 0 } } {}
            ? == 0 ( vec_len [u] ( vec_at [( Vec u )] . vq bufs k ) ) {
                : b _s ( vec_set [( Vec u )] . vq bufs k ( vec_zeroed [u] . vq size ) )
            } {}
        }
        F → {}
    }
    ^ got
}

// Give a chain back to the free list, once the device is done with it.
@ vd_give_back VirtDev d i q i desc → v {
    ? ( __vd_has d q desc ) { ( virtq_free_chain . ( vec_at [VirtQueue] . d queues q ) ring desc ) } {}
}

// The bytes of buffer `desc`, to be written.
// SAFETY: `desc` is one of the queue's (__vd_has); a Slice cannot move or resize it.
unsafe @ __vd_bytes VirtQueue vq i desc → ( Slice u ) { ^ ( slice_from_vec [u] ( vec_at [( Vec u )] . vq bufs desc ) ) }

// Copy `n` bytes of `src` from `off` to byte `at` of buffer `desc`. F, and
// nothing is copied, where either range is not there.
@ vd_fill VirtDev d i q i desc i at ( Vec u ) src i off i n → b {
    ? ! ( __vd_has d q desc ) { ^ F } {}
    : ( Slice u ) buf ( __vd_bytes ( vec_at [VirtQueue] . d queues q ) desc )
    ? ! && ( __vd_range ( slice_len [u] buf ) at n ) ( __vd_range ( vec_len [u] src ) off n ) { ^ F } {}
    ( slice_copy [u] ( slice_window [u] buf at n ) ( slice_window [u] ( slice_from_vec [u] src ) off n ) )
    ^ T
}

@ __vd_range i len i at i n → b { ^ && && >= at 0 >= n 0 && <= at len <= n - len at }

// The bytes [at, at + n) of buffer `desc`, appended to `out`: those of them
// that are there.
@ vd_read VirtDev d i q i desc i at i n ( Vec u ) out → v {
    ? ! ( __vd_has d q desc ) { ^ v } {}
    ( vec_extend_range [u] out ( vec_at [( Vec u )] . ( vec_at [VirtQueue] . d queues q ) bufs desc ) at n )
}

// Byte `at` of buffer `desc`, -1 where there is none.
@ vd_byte VirtDev d i q i desc i at → i {
    ? ! ( __vd_has d q desc ) { ^ -1 } {}
    ^ ?? ( vec_get [u] ( vec_at [( Vec u )] . ( vec_at [VirtQueue] . d queues q ) bufs desc ) at ) { T x → # i x F → -1 }
}

// Hand buffer `desc` to the device, its first `n` bytes to read, or all of it
// to write.
// SAFETY: the address is the buffer's own and the length at most its size, so
// all the device is told of lives until the reset.
unsafe @ vd_post VirtDev d i q i desc i n b device_writes → v {
    ? ! ( __vd_has d q desc ) { ^ v } {}
    : VirtQueue vq ( vec_at [VirtQueue] . d queues q )
    : ( Vec u ) buf ( vec_at [( Vec u )] . vq bufs desc )
    : i size ( vec_len [u] buf )
    ? == size 0 { ^ v } {}
    : i len ? | device_writes | < n 0 > n size size n
    ( virtq_desc_set . vq ring desc ( __phys buf ) len ? device_writes ( vq_desc_write ) 0 ( vq_null ) )
    ( virtq_avail_push . vq ring desc )
    ( vd_notify d q )
}

// Post three buffers as one request: `n_head` bytes of buffer `head` to read,
// the `n` bytes at `data` (none where `n` is 0: the chain is then two), and
// the first byte of buffer `tail` to write.
// SAFETY: requires that `data` holds `n` bytes, and stays there until the chain is done
// (vd_done) or the device is stopped (vd_stop).
raw @ vd_post_chain VirtDev d i q i head i n_head * u data i n b device_writes i mid i tail → b {
    ? ! && && ( __vd_has d q head ) ( __vd_has d q tail ) | == n 0 ( __vd_has d q mid ) { ^ F } {}
    : VirtQueue vq ( vec_at [VirtQueue] . d queues q )
    : ( Vec u ) hb ( vec_at [( Vec u )] . vq bufs head )
    : ( Vec u ) tb ( vec_at [( Vec u )] . vq bufs tail )
    ? | | == ( vec_len [u] tb ) 0 | < n 0 > n 4294967295 ! ( __vd_range ( vec_len [u] hb ) 0 n_head ) { ^ F } {}
    : i head_at ( __phys hb )
    : i tail_at ( __phys tb )
    ( virtq_desc_set . vq ring head head_at n_head ( vq_desc_next ) ? > n 0 mid tail )
    ? > n 0 {
        ( virtq_desc_set . vq ring mid # i data n | ( vq_desc_next ) ? device_writes ( vq_desc_write ) 0 tail )
    } {}
    ( virtq_desc_set . vq ring tail tail_at 1 ( vq_desc_write ) ( vq_null ) )
    ( virtq_avail_push . vq ring head )
    ( vd_notify d q )
    ^ T
}

// The next request of queue `q` that the device has finished, F when there is
// none.
// SAFETY: the volatile read is of the ring's own used index. It is there so a
// caller's loop asks memory each time round: to the optimiser nobody else
// writes the ring. virtq_get_used refuses a descriptor the queue has not.
unsafe @ vd_done VirtDev d i q → ?VirtDone {
    ? ! ( __vd_has d q 0 ) { ^ @ ?VirtDone { F @ VirtDone { 0 0 } } } {}
    : Virtq ring . ( vec_at [VirtQueue] . d queues q ) ring
    : i _seen ( mmio_read32 + ( __phys ( virtq_mem ring ) ) ( vq_used_off ( virtq_qsize ring ) ) )
    ^ ?? ( virtq_get_used ring ) {
        T desc → @ ?VirtDone { T @ VirtDone { desc ( virtq_last_used_len ring ) } }
        F → @ ?VirtDone { F @ VirtDone { 0 0 } }
    }
}
