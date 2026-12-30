// unikernel/net/netdev_none.nu — the machine has no network interface.
//
// One of two implementations of the same four functions; the other is
// netdev_virtio.nu, and the build picks one. This is not a stub in the
// sense this directory distrusts: "there is no interface" is a true
// statement about a Linux -nostdlib process, which reaches the network
// through a kernel it is not allowed to call, and the socket layer
// above answers it by running everything over loopback — which is
// exactly what the 449 corpus tests exercise.

$ `stdlib/core/vec.nu`

@ netdev_open → i { ^ 0 }

@ netdev_mac → i { ^ 0 }

@ netdev_rx ( Vec u ) out → i { ^ 0 }

@ netdev_tx ( Vec u ) frame → i { ^ 0 }
