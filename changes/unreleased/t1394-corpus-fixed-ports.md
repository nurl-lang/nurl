### Added

- **`tcp_local_port` and `udp_local_port`** (AGORA-1394): the port a
  listener or socket is bound to, read from `tcp_local_addr` /
  `udp_local_addr`. Bind port 0 and ask which port the kernel picked;
  corpus tests that parsed the address by hand use them.

### Fixed

- **Corpus tests no longer share fixed ports** (AGORA-1394). Nine ports
  were bound by two tests each (TCP 18917, 18951, 18971–18974, 18981,
  18982; UDP 18967), so a parallel run failed with `NetAddrInUse` when two
  of them overlapped. http_keepalive_cap_modes, http_response_recycle,
  pkg_tarball_bounded, tls_sni_select and udp_reuseport now bind port 0.
  `tools/check_test_ports.py`, run in CI, refuses a fixed port bound by two
  corpus programs.
