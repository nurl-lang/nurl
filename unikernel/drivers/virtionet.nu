// unikernel/drivers/virtionet.nu — frames in, frames out, over a real
// device.
//
// Deliberately thin: the ring bookkeeping is `hal/virtq.nu`, the
// register protocol is `hal/virtio.nu`, and everything above the frame
// is the sans-IO stack in `net/`. What is left for this file is the two
// queues' rhythm.
//
// The device's registers, rings and buffers are `virtdev.nu`'s, which
// checks every index and length: this file is checked code.
//
// THE HEADER. With exactly VIRTIO_F_VERSION_1 negotiated and no
// device-specific bits, every packet carries a fixed 12-byte
// `virtio_net_hdr`: all zeros on transmit, ignorable on receive. No
// checksum offload, no TSO, no MRG_RXBUF — every checksum is computed
// by the pure stack, which is what it was built for.
$ `stdlib/core/vec.nu`
$ `stdlib/hal/virtio.nu`
$ `unikernel/drivers/virtdev.nu`

// virtio-net's queue 0 is receive, queue 1 is transmit (spec §5.1.2).
@ vnet_rxq → i { ^ 0 }

@ vnet_txq → i { ^ 1 }

// The modern header, fixed size, zero-filled on transmit.
@ vnet_hdr_len → i { ^ 12 }

// One receive buffer per descriptor: no MRG_RXBUF was negotiated, so
// the device puts each frame in exactly one buffer and a frame that
// does not fit is dropped by the device rather than split. 2048 holds
// the header plus a 1500-byte MTU with room to spare.
@ vnet_buf_len → i { ^ 2048 }

// What is left for a frame once the 12-byte header has its share. Both
// directions are bounded by it: a frame longer than this cannot be
// transmitted (it is refused, not truncated), and a device that claims
// to have written more than this into a 2048-byte buffer is not
// believed.
@ vnet_max_frame → i { ^ 2036 }

// Dropping it resets the device (virtdev.nu).
: VirtioNet {
    VirtDev dev
    i mac  // read from config space, big-endian in the wire sense
    b ready
}

@ vnet_none → VirtioNet { ^ @ VirtioNet { ( vd_none ) 0 F } }

// Six bytes of MAC, most significant first, packed into an integer the
// way net/eth.nu spells one.
@ __read_mac VirtDev d → i {
    : ~ i m 0
    : ~ i k 0
    ~ < k 6 {
        = m | << m 8 ( vd_config_u8 d k )
        = k + k 1
    }
    ^ m
}

// Find the first virtio-net device the command line names that comes up,
// and hand back a driver with both queues live. One that is not `ready`
// means there is no such device — which is a fact about the machine,
// not an error, and the caller decides what to do about it.
@ vnet_open i qsize → VirtioNet {
    : ~ i which 0
    ~ T {
        : VirtDev d ( vd_find ( vio_id_net ) which )
        ? ! . d ok { ^ ( vnet_none ) } {}
        : VirtioNet nic ( __vnet_bring_up d qsize )
        ? . nic ready { ^ nic } {}
        = which + which 1
    }
    ^ ( vnet_none )
}

@ __vnet_bring_up sink VirtDev found i qsize → VirtioNet {
    : ~ VirtDev d found
    // No device-specific features: not even MAC. The address is read
    // from config space either way, and a feature this driver does not
    // implement is a format it would then have to parse.
    ? ! ( vd_init d 0 ) { ^ ( vnet_none ) } {}
    : i mac ( __read_mac d )
    : i posts ( vd_add_queue d qsize ( vnet_buf_len ) )
    ? == posts 0 { ^ ( vnet_none ) } {}
    ? == 0 ( vd_add_queue d qsize ( vnet_buf_len ) ) { ^ ( vnet_none ) } {}

    // DRIVER_OK last, and only once both queues are live: it is the
    // driver telling the device it may start using them, and a device
    // that starts using a queue that is not there writes into whatever
    // address the register still held.
    ( vd_driver_ok d )
    // The receive queue is filled once, here. Every descriptor the device
    // completes is handed straight back with the same buffer (vnet_rx), so
    // the pool never grows: a driver that allocates per packet is a driver
    // that stops working under load, which is exactly when it matters.
    : ~ i k 0
    ~ < k posts {
        ?? ( vd_take d ( vnet_rxq ) ) {
            T desc → ( vd_post d ( vnet_rxq ) desc ( vnet_buf_len ) T )
            F → {}
        }
        = k + k 1
    }
    ^ @ VirtioNet { d mac T }
}

@ vnet_ready VirtioNet nic → b { ^ . nic ready }

@ vnet_mac VirtioNet nic → i { ^ . nic mac }

// One received frame appended to `out`, or 0 bytes. The 12-byte header is
// stripped here — nothing above this file has any use for it, and a stack
// that had to skip it would be a stack that knows which device it is on.
@ vnet_rx VirtioNet nic ( Vec u ) out → i {
    ?? ( vd_done . nic dev ( vnet_rxq ) ) {
        T got → {
            // The length is the DEVICE's number, and the buffer is ours.
            // A device that reports more than it was given a place to
            // write is broken or hostile either way. Clamp, and let the
            // frame be short: the stack above checks lengths again from
            // the IP header.
            : ~ i n ? > . got written ( vnet_hdr_len ) - . got written ( vnet_hdr_len ) 0
            ? > n ( vnet_max_frame ) { = n ( vnet_max_frame ) } {}
            ( vd_read . nic dev ( vnet_rxq ) . got desc ( vnet_hdr_len ) n out )
            // Hand the descriptor straight back: the buffer is still
            // ours and still the right size.
            ( vd_post . nic dev ( vnet_rxq ) . got desc ( vnet_buf_len ) T )
            ^ n
        }
        F → ^ 0
    }
}

// Send `len` bytes of `frame` from `off`: header and payload in one
// buffer, one descriptor. The buffer's first bytes are the header, which
// is all zeros and stays so.
//
// A frame longer than the buffer is REFUSED rather than truncated. The
// stack above never builds one — the MTU is 1500 and the buffer holds
// 2036 — so this is the answer to a bug elsewhere, and "the send failed"
// is a fact its caller can act on where "the peer got half a packet" is
// not.
@ vnet_tx VirtioNet nic ( Vec u ) frame i off i len → b {
    ? | <= len 0 > len ( vnet_max_frame ) { ^ F } {}
    ( __tx_reap . nic dev )
    ?? ( vd_take . nic dev ( vnet_txq ) ) {
        T desc → {
            ? ! ( vd_fill . nic dev ( vnet_txq ) desc ( vnet_hdr_len ) frame off len ) {
                ( vd_give_back . nic dev ( vnet_txq ) desc )
                ^ F
            } {}
            ( vd_post . nic dev ( vnet_txq ) desc + ( vnet_hdr_len ) len F )
            ^ T
        }
        F → ^ F
    }
}

// Reclaim descriptors the device has finished transmitting. Their buffers
// stay with them and are used again.
@ __tx_reap VirtDev d → v {
    : ~ b more T
    ~ more {
        ?? ( vd_done d ( vnet_txq ) ) {
            T sent → ( vd_give_back d ( vnet_txq ) . sent desc )
            F → { = more F }
        }
    }
}
