### Added

- **`tcp_local_port`** (AGORA-1394): the port a listener is bound to, read
  from `tcp_local_addr`. Listen on port 0 and ask the listener which port
  the kernel picked; corpus tests that parsed the address by hand use it.

### Fixed

- **Corpus tests no longer share fixed ports** (AGORA-1394). Eight ports
  were bound by two tests each (18917, 18951, 18971–18974, 18981, 18982),
  so a parallel run failed with `NetAddrInUse` when two of them overlapped.
  http_keepalive_cap_modes, http_response_recycle, pkg_tarball_bounded and
  tls_sni_select now listen on port 0. `tools/check_test_ports.py`, run in
  CI, refuses a fixed port bound by two corpus programs.
