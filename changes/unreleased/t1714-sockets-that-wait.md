### Fixed

- **A UDP socket nobody reads does not grow without bound** (AGORA-1714),
  in a unikernel and in `net_sim`. It holds what Linux's does by default,
  212 992 bytes with 256 counted for each datagram; the next ones are lost. One
  whose reader was always a little behind kept every datagram it ever got.

### Performance

- **An open connection that waits costs a unikernel's event loop nothing**
  (AGORA-1714). Every turn asked each waiting fiber whether its socket was
  ready, some 500 instructions for each. The socket layer names the sockets that
  a frame, a timer or a close touched (`sock_next_stirred`), and only their
  fibers are asked. A message and its answer over loopback with 500 connections
  open: 32 000 instructions instead of 286 000, and instead of 39 000 with ten.
- Opening, binding and closing a socket takes the same time however many are
  open, and so does the delivery of a datagram: 28 800 instructions instead of
  113 000 for a connection beside 500 others.
- **The NURL TCP stack moves bulk data nine times as fast** (AGORA-1714):
  100 MB from one stack to another take 0.09 s instead of 0.82, and over a
  unikernel's loopback twice as fast. It copied each byte by itself, four times
  on its way, added checksums up two bytes at a time, and moved the whole send
  buffer for every acknowledgement.
- **A QUIC stream that is read slower than it comes in is not copied over and
  over** (AGORA-1714). Every 16 KB read moved all that waited: 200 MB
  through a buffer with 1 MB waiting take 0.05 s instead of 1.07.
- A connection gives a large send or receive buffer back once it is empty.
  Idle connections and those in TIME_WAIT kept up to 64 KB each.
