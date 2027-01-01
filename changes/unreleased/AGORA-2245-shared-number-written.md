### Changed

- **The core IR is of format 7** (AGORA-2245): a `sum` line says `sharew=1` of a
  function that changes in place what an `Arc` shares or a `% Frozen` handle
  lends, itself or through what it calls.

### Fixed

- **nurl-cert 0.33.45: `certify --core-only` accepted a data race** (AGORA-2245):
  a number written into what an `Arc` shares while another thread reads it.
  nurlc refuses that program, and so does nurl-cert now on its core IR alone.
