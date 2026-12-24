### Fixed

- **A TLS connection over another transport can be written and read by turns** (AGORA-1703).
  `tcp_try_write_wire`, `tcp_try_read_into`, `tcp_wait_io` and
  `tcp_wait_io_wake` on a connection of `std/net_sim.nu` after `tcp_starttls`
  asked a socket it does not have, and failed. They go to the transport now, as
  do its write deadline and `tcp_conn_shutdown`. A `TlsTransport` has four more
  methods: `tt_try_write`, `tt_wait_io`, `tt_write_deadline` and `tt_shutdown`.
- A connection of `std/net_sim.nu` sends nothing once its write deadline has
  passed, as one over a socket does. It went on while its peer had room.
