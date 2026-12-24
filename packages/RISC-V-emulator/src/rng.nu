// src/rng.nu — an entropy device: it fills the driver's buffers.

$ `stdlib/core/vec.nu`
$ `virtio.nu`

// at most this much into one chain
: i RNG_MOST 65536

// `random` returns n bytes.
@ rng_new i slot ( @ ( Vec u ) i ) random → Device {
    ^ ( virtio_new slot @ VirtioKind {
        4 0 1 ( vec_new [u] )
        \ Bus bus ( Vec i ) t i q → v { ( __rng_fill bus ( virtio_queue t 0 ) random ) }
        \ Bus bus ( Vec i ) t → v {}
    } )
}

@ __rng_fill Bus bus Queue q ( @ ( Vec u ) i ) random → v {
    : ~ i left VQ_MAX
    ~ > left 0 {
        = left - left 1
        ?? ( queue_take q bus ) {
            T c → {
                : i room ( chain_room c )
                : ( Vec u ) bytes ( random ? > room RNG_MOST RNG_MOST room )
                ( queue_give q bus c ( chain_write c bus bytes ) )
            }
            F _ → { ^ v }
        }
    }
}
