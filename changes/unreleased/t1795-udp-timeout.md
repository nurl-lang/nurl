### Fixed

- **`udp_set_timeout` holds on a fiber** (AGORA-1795). `udp_recv_from`, `udp_recv` and `udp_recv_into` waited there until a datagram came, so a resolver or a STUN client hung on a lost packet; they end with `NetTimeout`, as they do on a thread. A send that waits for room ends so too. `udp_recv_into_deadline` on a thread leaves the socket's timeout as it was; it set it to none.
- **Unikernel: a wait on a socket with a deadline takes that long on the main context too** (AGORA-1795). With nothing else to run it answered `NetTimeout` at once, so a loop around such a read used the whole CPU.
