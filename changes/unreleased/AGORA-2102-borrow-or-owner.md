### Fixed

- **nurl-cert 0.33.18 certifies programs with a name that is a borrow on one
  path and an owner on another** (AGORA-2102, AGORA-2104), `mermaid-server`,
  `f5tts` and `anomaly` among them. The function with the name is assumed, and
  the certificate says so.
