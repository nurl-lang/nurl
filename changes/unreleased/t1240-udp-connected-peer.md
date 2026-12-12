### Fixed

- **Unikernel UDP: a connected socket hears only its peer** (AGORA-1240).
  `std/udp.nu` documents `udp_recv` as connected-mode, but on the
  sans-IO stack `sock_udp_connect` only recorded a default peer and
  `__udp_deliver` handed a lone socket every datagram sent to its port.
  The cause sat a layer lower. A socket bound to the wildcard sent from
  the interface's address whatever the destination, so a reply to a
  datagram sent to 127.0.0.1 came back from that address. A filter by
  peer would have dropped it.

  The stack now picks a source as Linux does (`stack_src_for`):
  127.0.0.1 for a loopback destination, whatever address the interface
  has (or before it has one), and the interface's address otherwise.
  UDP sends, `stack_tx_ip4` with no source, and a TCP connect all use
  it, so a connection to 127.0.0.1 is from 127.0.0.1 too, and it works
  before DHCP has given the interface an address. `__udp_deliver` then
  drops a datagram for a connected socket unless it comes from that
  socket's peer, as a reuse-port group already did (AGORA-1237).
  `compiler/tests/net_socket.nu` checks both on a stack with a
  non-loopback address.
