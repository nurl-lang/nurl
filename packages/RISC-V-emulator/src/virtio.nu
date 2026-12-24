// src/virtio.nu — the virtio transport over memory-mapped registers,
// version 2 of the specification, and its split queues.
//
// A device on it (rng.nu, net.nu) is a number, its features, its
// configuration bytes and two functions: a queue has something new, and
// time has passed. The driver on the other side is the guest and may write
// anything anywhere: every address is checked against memory, a chain has
// at most as many parts as its queue has entries, what a chain can make a
// device hold is bounded by who takes it, and no device takes more than
// VQ_MAX chains at a time.

$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `board.nu`

: i VIRTIO_BASE 268439552
: i VIRTIO_SIZE 4096
: i VIRTIO_SLOTS 8

: i VQ_MAX 256

// ── queues ──────────────────────────────────────────────────────

// the words of a queue
: i VQ_NUM 0
: i VQ_READY 1
: i VQ_DESC 2
: i VQ_DRIVER 3
: i VQ_DEVICE 4
: i VQ_TAKEN 5  // chains taken since it was made ready
: i VQ_USED 6  // chains given back
: i VQ_WORDS 8

// the words of the transport, before the queues'
: i VT_FEAT_SEL 0
: i VT_DRV_SEL 1
: i VT_QUEUE 2
: i VT_STATUS 3
: i VT_INT 4
: i VT_DRV_LO 5
: i VT_DRV_HI 6
: i VT_QUEUES 8

: i VS_DRIVER_OK 4
: i VS_FEATURES_OK 8

// a chain of buffers the driver gave: parts the device reads, then parts it
// writes, each an address and a length
: Chain { i head ( Vec i ) reads ( Vec i ) writes }

// One queue of a transport as a device sees it.
: Queue { ( Vec i ) t i at }

@ __q Queue q i k → i { ^ ( vec_at [i] . q t + . q at k ) }

@ __q_set Queue q i k i x → v { ( vec_put [i] . q t + . q at k x ) }

// Is the driver up and the queue in use?
@ queue_live Queue q → b { ^ & != 0 & ( vec_at [i] . q t VT_STATUS ) VS_DRIVER_OK & != ( __q q VQ_READY ) 0 > ( __q q VQ_NUM ) 0 }

// chains the driver has offered and the device has not taken
@ queue_waiting Queue q Bus bus → i {
    ? ! ( queue_live q ) { ^ 0 } {}
    : i n & - ( bus_get bus + ( __q q VQ_DRIVER ) 2 2 ) ( __q q VQ_TAKEN ) 65535
    // more than the queue holds is nonsense
    ^ ? > n ( __q q VQ_NUM ) 0 n
}

// Take the next chain. A chain that makes no sense comes out without its
// parts from there on; the device gives it back unused.
@ queue_take Queue q Bus bus → ?Chain {
    ? == ( queue_waiting q bus ) 0 { ^ @ ?Chain { F } } {}
    : i num ( __q q VQ_NUM )
    : i taken ( __q q VQ_TAKEN )
    : i head ( bus_get bus + + ( __q q VQ_DRIVER ) 4 * 2 % taken num 2 )
    ( __q_set q VQ_TAKEN & + taken 1 65535 )
    : Chain c @ Chain { head ( vec_new [i] ) ( vec_new [i] ) }
    : ~ i d head
    : ~ i left num
    ~ & > left 0 < d num {
        : i at + ( __q q VQ_DESC ) * d 16
        : i addr ( bus_get bus at 8 )
        : i len ( bus_get bus + at 8 4 )
        : i flags ( bus_get bus + at 12 2 )
        ? ! & ( bus_has bus at 16 ) ( bus_has bus addr len ) { ^ @ ?Chain { T c } } {}
        ? != 0 & flags 2 {
            ( vec_push [i] . c writes addr )
            ( vec_push [i] . c writes len )
        } {
            // what the device reads comes first
            ? > ( vec_len [i] . c writes ) 0 { ^ @ ?Chain { T c } } {}
            ( vec_push [i] . c reads addr )
            ( vec_push [i] . c reads len )
        }
        ? == 0 & flags 1 { ^ @ ?Chain { T c } } {}
        = d ( bus_get bus + at 14 2 )
        = left - left 1
    }
    ^ @ ?Chain { T c }
}

// what the driver sends in this chain, its first `most` bytes
@ chain_read Chain c Bus bus i most → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    : i n ( vec_len [i] . c reads )
    : ~ i k 0
    ~ & < k n < ( vec_len [u] o ) most {
        : i room - most ( vec_len [u] o )
        : i len ( vec_at [i] . c reads + k 1 )
        ( bus_read bus ( vec_at [i] . c reads k ) ? < room len room len o )
        = k + k 2
    }
    ^ o
}

// how many bytes the driver has room for in this chain
@ chain_room Chain c → i {
    : ~ i sum 0
    : i n ( vec_len [i] . c writes )
    : ~ i k 1
    ~ < k n { = sum + sum ( vec_at [i] . c writes k ) = k + k 2 }
    ^ sum
}

// Write bytes into the driver's room, as many as fit; how many that was.
@ chain_write Chain c Bus bus ( Vec u ) bytes → i {
    : ( Slice u ) src ( slice_from_vec [u] bytes )
    : i total ( vec_len [u] bytes )
    : i n ( vec_len [i] . c writes )
    : ~ i done 0
    : ~ i k 0
    ~ & < k n < done total {
        : i len ( vec_at [i] . c writes + k 1 )
        : i part ? < - total done len - total done len
        ( bus_write bus ( vec_at [i] . c writes k ) src done part )
        = done + done part
        = k + k 2
    }
    ^ done
}

// Give a chain back, `written` bytes of it written, and raise the interrupt
// unless the driver asked for none.
@ queue_give Queue q Bus bus Chain c i written → v {
    : i num ( __q q VQ_NUM )
    : i used ( __q q VQ_USED )
    : i at + + ( __q q VQ_DEVICE ) 4 * 8 % used num
    ( bus_put bus at 4 . c head )
    ( bus_put bus + at 4 4 written )
    ( __q_set q VQ_USED & + used 1 65535 )
    ( bus_put bus + ( __q q VQ_DEVICE ) 2 2 & + used 1 65535 )
    ? == 0 & ( bus_get bus ( __q q VQ_DRIVER ) 2 ) 1 { ( vec_put [i] . q t VT_INT | ( vec_at [i] . q t VT_INT ) 1 ) } {}
}

// ── the transport ───────────────────────────────────────────────

: VirtioKind {
    i id
    // feature bits 0 to 31; bit 32, "version 1", comes with the transport
    i features
    i queues
    ( Vec u ) config
    // queue k of the transport has something new
    ( @ v Bus ( Vec i ) i ) notify
    ( @ v Bus ( Vec i ) ) tick
}

@ virtio_queue ( Vec i ) t i k → Queue { ^ @ Queue { t + VT_QUEUES * k VQ_WORDS } }

// the device in slot 0 to 7
@ virtio_new i slot sink VirtioKind kind → Device {
    : ( Vec i ) words ( vec_new [i] )
    : ~ i k 0
    ~ < k + VT_QUEUES * . kind queues VQ_WORDS { ( vec_push [i] words 0 ) = k + k 1 }
    // one set of registers, held by all of the device's functions
    : ( Rc ( Vec i ) ) t ( rc_new [( Vec i )] words )
    : VirtioKind d kind
    ^ @ Device {
        + VIRTIO_BASE * & slot 7 VIRTIO_SIZE
        VIRTIO_SIZE
        + 1 & slot 7
        \ Bus bus i off i n → i { ( __vt_load d ( rc_get [( Vec i )] t ) off n ) }
        \ Bus bus i off i n i x → v { ( __vt_store d ( rc_get [( Vec i )] t ) bus off n x ) }
        \ → b { != ( vec_at [i] ( rc_get [( Vec i )] t ) VT_INT ) 0 }
        \ Bus bus → v { ( __vt_tick d ( rc_get [( Vec i )] t ) bus ) }
    }
}

@ __vt_tick VirtioKind d ( Vec i ) t Bus bus → v {
    ? == 0 & ( vec_at [i] t VT_STATUS ) VS_DRIVER_OK { ^ v } {}
    : ( @ v Bus ( Vec i ) ) tick . d tick
    ( tick bus t )
}

@ __vt_load VirtioKind d ( Vec i ) t i off i n → i {
    ? >= off 256 {
        : ~ i x 0
        : ~ i k 0
        ~ < k n {
            : i at + - off 256 k
            ? < at ( vec_len [u] . d config ) { = x | x << # i ( vec_at [u] . d config at ) * k 8 } {}
            = k + k 1
        }
        ^ x
    } {}
    ? != n 4 { ^ 0 } {}
    : i q ( vec_at [i] t VT_QUEUE )
    ^ ?? off {
        0 → 1953655158  // "virt"
        4 → 2
        8 → . d id
        12 → 1431127377  // "QEMU"
        16 → ?? ( vec_at [i] t VT_FEAT_SEL ) { 0 → . d features 1 → 1 _ → 0 }
        52 → ? < q . d queues VQ_MAX 0
        68 → ? < q . d queues ( __q ( virtio_queue t q ) VQ_READY ) 0
        96 → ( vec_at [i] t VT_INT )
        112 → ( vec_at [i] t VT_STATUS )
        _ → 0
    }
}

@ __vt_store VirtioKind d ( Vec i ) t Bus bus i off i n i x0 → v {
    ? | != n 4 >= off 256 { ^ v } {}
    : i x & x0 4294967295
    : i k ( vec_at [i] t VT_QUEUE )
    : b known < k . d queues
    ?? off {
        20 → { ( vec_put [i] t VT_FEAT_SEL x ) }
        32 → { ?? ( vec_at [i] t VT_DRV_SEL ) { 0 → { ( vec_put [i] t VT_DRV_LO x ) } 1 → { ( vec_put [i] t VT_DRV_HI x ) } _ → {} } }
        36 → { ( vec_put [i] t VT_DRV_SEL x ) }
        48 → { ( vec_put [i] t VT_QUEUE x ) }
        56 → { ? & known <= x VQ_MAX { ( __q_set ( virtio_queue t k ) VQ_NUM x ) } {} }
        68 → {
            ? known {
                : Queue q ( virtio_queue t k )
                ? & != 0 & x 1 == ( __q q VQ_READY ) 0 { ( __q_set q VQ_TAKEN 0 ) ( __q_set q VQ_USED 0 ) } {}
                ( __q_set q VQ_READY & x 1 )
            } {}
        }
        80 → {
            ? & < x . d queues != 0 & ( vec_at [i] t VT_STATUS ) VS_DRIVER_OK {
                : ( @ v Bus ( Vec i ) i ) notify . d notify
                ( notify bus t x )
            } {}
        }
        100 → { ( vec_put [i] t VT_INT & ( vec_at [i] t VT_INT ) ~ x ) }
        112 → { ( __vt_status d t x ) }
        128 → { ? known { ( __q_half ( virtio_queue t k ) VQ_DESC F x ) } {} }
        132 → { ? known { ( __q_half ( virtio_queue t k ) VQ_DESC T x ) } {} }
        144 → { ? known { ( __q_half ( virtio_queue t k ) VQ_DRIVER F x ) } {} }
        148 → { ? known { ( __q_half ( virtio_queue t k ) VQ_DRIVER T x ) } {} }
        160 → { ? known { ( __q_half ( virtio_queue t k ) VQ_DEVICE F x ) } {} }
        164 → { ? known { ( __q_half ( virtio_queue t k ) VQ_DEVICE T x ) } {} }
        _ → {}
    }
}

// one half of an address the driver writes in two
@ __q_half Queue q i word b high i x → v {
    : i old ( __q q word )
    ( __q_set q word ? high | & old 4294967295 << x 32 | & old -4294967296 x )
}

@ __vt_status VirtioKind d ( Vec i ) t i x → v {
    ? == x 0 {
        : ~ i k 0
        ~ < k ( vec_len [i] t ) { ( vec_put [i] t k 0 ) = k + k 1 }
        ^ v
    } {}
    // the features the driver wants must be offered ones, "version 1" among
    // them: otherwise FEATURES_OK does not stay
    : b fine & == 0 & ( vec_at [i] t VT_DRV_LO ) ~ . d features == ( vec_at [i] t VT_DRV_HI ) 1
    ( vec_put [i] t VT_STATUS ? & != 0 & x VS_FEATURES_OK ! fine & x ~ VS_FEATURES_OK & x 255 )
}
