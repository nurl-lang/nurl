// unikernel/net/netdev_virtio.nu — the interface is a virtio-net
// device.
//
// The guest's half of the pair whose other half is netdev_none.nu:
// three functions, chosen by the build, so the socket layer above has
// one seam rather than a conditional. Everything real is in
// drivers/virtionet.nu; this file is the adapter that turns a driver
// object into the three calls the shim makes.
$ `stdlib/core/vec.nu`
$ `unikernel/drivers/virtionet.nu`

: ~ VirtioNet g_nic 0
: ~ b g_nic_open F

// The interface's MAC address, 0 where there is none.
// SAFETY: nobody uses the driver while it is replaced: the guest is one CPU
// without preemption, and vnet_open does not yield.
unsafe @ netdev_open → i {
    ? g_nic_open { ^ ( vnet_mac g_nic ) } {}
    : VirtioNet nic ( vnet_open 64 )
    ? ! ( vnet_ready nic ) { ^ 0 } {}
    = g_nic nic
    = g_nic_open T
    ^ ( vnet_mac g_nic )
}

// SAFETY, for the two below: once netdev_open has set `g_nic`, it is never
// replaced or dropped. Each lends it to a call and none hands it back: a
// driver has one owner, and dropping it resets the device.

// One frame appended to `out`: its length, or 0 when the device has none.
// The copy is unavoidable at this seam: the driver owns the receive buffer
// and hands it straight back to the device, so a caller that kept a view of
// it would be reading a buffer the device is refilling.
// SAFETY: as above.
unsafe @ netdev_rx ( Vec u ) out → i { ^ ? g_nic_open ( vnet_rx g_nic out ) 0 }

// Send one frame: its length, or 0 when it did not go.
// SAFETY: as above.
unsafe @ netdev_tx ( Vec u ) frame → i {
    : i n ( vec_len [u] frame )
    ^ ? && g_nic_open ( vnet_tx g_nic frame 0 n ) n 0
}
