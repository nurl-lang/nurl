// unikernel/tests/virtio_drivers.nu — the virtio drivers against a device
// that misbehaves, on the host.
//
// A device is its register window, so a buffer is a device (as in
// compiler/tests/virtio_mmio.nu), and this program defines the command line
// that names it. The far side is played by hand: it writes the used ring
// and the status byte where a device would. What is asserted is what a real
// device never shows: lengths and descriptors that are lies, and a request
// that is never answered — after which the driver must have reset the
// device before its caller has its memory back.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/hal/mmio.nu`
$ `stdlib/hal/virtq.nu`
$ `stdlib/hal/virtio.nu`
$ `unikernel/drivers/virtionet.nu`
$ `unikernel/drivers/virtioblk.nu`

: ~ i g_fail 0

@ pb s label b ok → v {
    ( nurl_print ? ok `ok   ` `FAIL ` )
    ( nurl_println label )
    ? ! ok { = g_fail + g_fail 1 } {}
}

// ── the far side ─────────────────────────────────────────────────────

: ~ i g_base 0
: ~ ( Vec u ) g_window 0
: ~ String g_line 0

unsafe @ nurl_boot_cmdline → s { ^ ( string_data g_line ) }

// A 32-bit word of memory (mmio_read32 widens with the sign).
unsafe @ word i at → i { ^ & ( mmio_read32 at ) 4294967295 }

@ reg i off → i { ^ ( word + g_base off ) }

unsafe @ set_reg i off i val → v { ( mmio_write32 + g_base off # i32 val ) }

// A device of virtio id `kind` whose queues hold `most` descriptors.
unsafe @ dev_new i kind i most → v {
    = g_window ( vec_zeroed [u] 512 )
    = g_base # i ( vec_data [u] g_window )
    : String line ( string_from `quiet virtio_mmio.device=512@` )
    ( string_push_int line g_base )
    ( string_push_str line `:5` )
    = g_line line
    ( set_reg ( vio_reg_magic ) ( vio_magic_value ) )
    ( set_reg ( vio_reg_version ) 2 )
    ( set_reg ( vio_reg_device_id ) kind )
    ( set_reg ( vio_reg_device_features ) 1 )
    ( set_reg ( vio_reg_queue_num_max ) most )
}

// The ring the driver last told the device of, by its used area.
@ used_at → i { ^ | ( reg ( vio_reg_queue_device_low ) ) << ( reg ( vio_reg_queue_device_high ) ) 32 }

@ desc_at → i { ^ | ( reg ( vio_reg_queue_desc_low ) ) << ( reg ( vio_reg_queue_desc_high ) ) 32 }

// Complete a request: `id` and `len` go into used slot `k`, then the index.
unsafe @ complete i used i k i id i len → v {
    ( mmio_write32 + + used 4 * 8 k # i32 id )
    ( mmio_write32 + + used 8 * 8 k # i32 len )
    ( mmio_write32 used # i32 << + k 1 16 )
}

unsafe @ put_byte i at i x → v {
    : *u p # *u at
    = . p 0 # u x
}

unsafe @ byte_at i at → i {
    : *u p # *u at
    ^ # i . p 0
}

// ── virtio-blk ───────────────────────────────────────────────────────

unsafe @ t_blk → v {
    ( dev_new ( vio_id_block ) 6 )
    // 1000 sectors
    ( set_reg ( vio_reg_config ) 1000 )
    {
        : ~ VirtioBlk d ( vblk_open 0 16 )
        ( pb `blk: comes up` ( vblk_ready d ) )
        ( pb `blk: a queue of 6 is used as 4` == ( reg ( vio_reg_queue_num ) ) 4 )
        ( pb `blk: 1000 sectors` == ( vblk_capacity d ) 1000 )
        : ( Vec u ) buf ( vec_zeroed [u] 512 )
        : *u p ( vec_data [u] buf )
        : i avail + ( desc_at ) ( vq_avail_off 4 )
        ( pb `blk: past the end is refused` ! ( vblk_read d 1000 p 1 ) )
        ( pb `blk: a sector whose sum wraps is refused` ! ( vblk_read d 9223372036854775807 p 1 ) )
        ( pb `blk: a sector below 0 is refused` ! ( vblk_read d -1 p 1 ) )
        ( pb `blk: and the device heard of none` == 0 ( word avail ) )

        // Never answered: the device is off its queues before `buf` is back.
        = . d patience 1000
        ( pb `blk: an unanswered read fails` ! ( vblk_read d 0 p 1 ) )
        ( pb `blk: the device was asked` == 65536 ( word avail ) )
        ( pb `blk: and reset` == 0 ( reg ( vio_reg_status ) ) )
        ( pb `blk: the disk is gone` ! ( vblk_ready d ) )
        ( pb `blk: later reads fail at once` ! ( vblk_read d 0 p 1 ) )
    }
    // Another chain's completion, and no other: it ends nothing, so the read
    // waits as long as it may and the device is stopped.
    ( dev_new ( vio_id_block ) 4 )
    ( set_reg ( vio_reg_config ) 8 )
    {
        : ~ VirtioBlk d ( vblk_open 0 16 )
        : ( Vec u ) buf ( vec_zeroed [u] 512 )
        = . d patience 1000
        ( complete ( used_at ) 0 2 1 )
        ( pb `blk: another chain's end is not this one's` ! ( vblk_read d 0 ( vec_data [u] buf ) 1 ) )
        ( pb `blk: the device is stopped after it` ! ( vblk_ready d ) )
    }
    // Answered before it was asked: the first request of a fresh queue is
    // the chain that starts at descriptor 0.
    ( dev_new ( vio_id_block ) 4 )
    ( set_reg ( vio_reg_config ) 8 )
    {
        : ~ VirtioBlk d ( vblk_open 0 16 )
        : ( Vec u ) buf ( vec_zeroed [u] 512 )
        = . d patience 1000
        // another chain's number, one the queue has not, then the right one
        // with the status still at the 255 the driver wrote
        : i used ( used_at )
        ( complete used 0 2 0 )
        ( complete used 1 0 1 )
        ( pb `blk: a completion without a status is a failure` ! ( vblk_read d 0 ( vec_data [u] buf ) 1 ) )
        ( pb `blk: but the disk is still there` ( vblk_ready d ) )
    }
    ( pb `blk: dropping the driver resets the device` == 0 ( reg ( vio_reg_status ) ) )
    {
        : VirtioBlk none ( vblk_open 1 16 )
        ( pb `blk: there is no second disk` ! ( vblk_ready none ) )
        ( pb `blk: and it has no sectors` == 0 ( vblk_capacity none ) )
    }
}

// ── virtio-net ───────────────────────────────────────────────────────

unsafe @ t_net → v {
    ( dev_new ( vio_id_net ) 8 )
    {
        // (The register window is memory, so the second queue has to find
        // QUEUE_READY as a device that keeps one per queue would answer.)
        : ~ VirtDev v ( vd_find ( vio_id_net ) 0 )
        ( vd_init v 0 )
        ( vd_add_queue v 8 ( vnet_buf_len ) )
        : i rx_used ( used_at )
        : i rx_desc ( desc_at )
        ( set_reg ( vio_reg_queue_ready ) 0 )
        ( vd_add_queue v 8 ( vnet_buf_len ) )
        : i tx_used ( used_at )
        : i tx_desc ( desc_at )
        ( vd_driver_ok v )
        : ~ i k 0
        ~ < k 8 {
            ?? ( vd_take v 0 ) { T d → ( vd_post v 0 d ( vnet_buf_len ) T ) F → {} }
            = k + k 1
        }
        : VirtioNet nic @ VirtioNet { v 1 T }

        : i buf3 | ( word + rx_desc 48 ) << ( word + rx_desc 52 ) 32
        ( put_byte + buf3 12 77 )
        ( put_byte + buf3 2047 99 )
        : ( Vec u ) in ( vec_new [u] )
        ( complete rx_used 0 3 13 )
        ( pb `net: a frame of one byte` && == ( vnet_rx nic in ) 1 && == ( vec_len [u] in ) 1 == # i ( vec_at [u] in 0 ) 77 )
        ( vec_clear [u] in )
        ( complete rx_used 1 3 4294967295 )
        : i got ( vnet_rx nic in )
        ( pb `net: a length that is a lie ends with the buffer` && == got 2036 && == ( vec_len [u] in ) 2036 == # i ( vec_at [u] in 2035 ) 99 )
        ( vec_clear [u] in )
        ( complete rx_used 2 3 5 )
        ( pb `net: less than a header is no frame` && == ( vnet_rx nic in ) 0 == ( vec_len [u] in ) 0 )
        // The table is memory the device can write; the buffer is chosen by
        // number, not by the address that stands there now.
        ( mmio_write32 + rx_desc 48 # i32 64 )
        ( mmio_write32 + rx_desc 52 # i32 0 )
        ( complete rx_used 3 3 13 )
        ( pb `net: an address changed under the driver is not followed` && == ( vnet_rx nic in ) 1 == # i ( vec_at [u] in 0 ) 77 )
        ( vec_clear [u] in )
        ( complete rx_used 4 200 100 )
        ( pb `net: a descriptor the queue has not is no frame` && == ( vnet_rx nic in ) 0 == ( vec_len [u] in ) 0 )

        : ( Vec u ) frame ( vec_zeroed [u] 60 )
        ( vec_put [u] frame 10 # u 42 )
        ( pb `net: a frame past its Vec is refused` ! ( vnet_tx nic frame 10 60 ) )
        ( pb `net: so is one from before it` ! ( vnet_tx nic frame -1 10 ) )
        ( pb `net: and one whose end wraps` ! ( vnet_tx nic frame 9223372036854775807 10 ) )
        ( pb `net: and one longer than a buffer` ! ( vnet_tx nic ( vec_zeroed [u] 3000 ) 0 2037 ) )
        // eight descriptors, however many were refused above
        : ~ i sent 0
        = k 0
        ~ < k 9 {
            ? ( vnet_tx nic frame 10 50 ) { = sent + sent 1 } {}
            = k + k 1
        }
        ( pb `net: a queue of eight holds eight` == sent 8 )
        : i first % ( word + + tx_desc ( vq_avail_off 8 ) 4 ) 65536
        : i pkt | ( word + tx_desc * 16 first ) << ( word + tx_desc + 4 * 16 first ) 32
        ( pb `net: header, then the frame` && == ( byte_at pkt ) 0 && == ( byte_at + pkt 12 ) 42 == ( word + tx_desc + 8 * 16 first ) 62 )
        ( complete tx_used 0 first 0 )
        ( pb `net: a finished one makes room` ( vnet_tx nic frame 0 60 ) )
    }
    ( pb `net: dropping the driver resets the device` == 0 ( reg ( vio_reg_status ) ) )
}

@ main → i {
    ( t_blk )
    ( t_net )
    ( nurl_print `virtio_drivers: ` )
    ( nurl_println ? == g_fail 0 `all ok` `FAILED` )
    ^ ? == g_fail 0 0 1
}
