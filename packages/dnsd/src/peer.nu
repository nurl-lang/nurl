// packages/dnsd/src/peer.nu — who sent a request: 24 bytes, in the form of
// std/udp.nu's udp_addr_family and udp_addr_port.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`

// The network of the 24-byte address at `at` (std/udp.nu's form): /24 of
// IPv4, /56 of IPv6, the family above it.
@ network ( Vec u ) peers i at → i {
    : i family ( dns_byte peers at )
    : i n ? == family 4 3 7
    : ~ i h family
    : ~ i k 0
    ~ < k n {
        = h | << & h 0xFFFFFFFFFFFFFF 8 & ( dns_byte peers + + at 4 k ) 255
        = k + k 1
    }
    ^ h
}

@ peer_port ( Vec u ) peers i at → i { ^ ( dns_u16 peers + at 2 ) }
