// src/net.nu — a network interface: frames out of one queue of the driver
// and into another.
//
// What is behind it is not its business: `send` takes a frame from the
// guest, `next` has one for it or an empty vector, `work` lets time pass.

$ `stdlib/core/vec.nu`
$ `stdlib/net/eth.nu`
$ `virtio.nu`

// has an address of its own, says whether the link is up
: i NET_F_MAC 32
: i NET_F_STATUS 65536

// what the driver puts before every frame, and we do: no offloads, so all
// of it is zero but the number of buffers
: i NET_HEADER 12

// the longest frame, without a checksum
: i NET_FRAME 1514

@ net_new i slot i mac ( @ v ( Vec u ) ) send ( @ ( Vec u ) ) next ( @ v ) work → Device {
    : ( Vec u ) config ( vec_new [u] )
    ( eth_push_mac config mac )
    ( vec_push [u] config # u 1 )
    ( vec_push [u] config # u 0 )
    ^ ( virtio_new slot @ VirtioKind {
        1 | NET_F_MAC NET_F_STATUS 2 config
        \ Bus bus ( Vec i ) t i q → v {
            ? == q 1 { ( __net_send bus ( virtio_queue t 1 ) send ) ( work ) } {}
            ( __net_receive bus ( virtio_queue t 0 ) next )
        }
        \ Bus bus ( Vec i ) t → v {
            ( work )
            ( __net_receive bus ( virtio_queue t 0 ) next )
        }
    } )
}

// Everything the driver has to send. A frame longer than a frame can be is
// given back unsent.
@ __net_send Bus bus Queue q ( @ v ( Vec u ) ) send → v {
    : ~ i left VQ_MAX
    ~ > left 0 {
        = left - left 1
        ?? ( queue_take q bus ) {
            T c → {
                : ( Vec u ) got ( chain_read c bus + + NET_HEADER NET_FRAME 1 )
                : i n - ( vec_len [u] got ) NET_HEADER
                ? & >= n 14 <= n NET_FRAME {
                    : ( Vec u ) frame ( vec_new [u] )
                    ( vec_extend_range [u] frame got NET_HEADER n )
                    ( send frame )
                } {}
                ( queue_give q bus c 0 )
            }
            F _ → { ^ v }
        }
    }
}

// Frames for the guest while it has room for them.
@ __net_receive Bus bus Queue q ( @ ( Vec u ) ) next → v {
    : ~ i left VQ_MAX
    ~ & > left 0 > ( queue_waiting q bus ) 0 {
        = left - left 1
        : ( Vec u ) frame ( next )
        ? == ( vec_len [u] frame ) 0 { ^ v } {}
        ?? ( queue_take q bus ) {
            T c → {
                : ( Vec u ) all ( vec_new [u] )
                : ~ i k 0
                ~ < k NET_HEADER { ( vec_push [u] all # u ? == k 10 1 0 ) = k + k 1 }
                ( vec_extend [u] all frame )
                // a buffer it does not fit in stays empty: the frame is lost
                ( queue_give q bus c ? < ( chain_room c ) ( vec_len [u] all ) 0 ( chain_write c bus all ) )
            }
            F _ → { ^ v }
        }
    }
}
