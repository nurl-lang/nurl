### Fixed

- **Programs with an HTTP client or server can be certified again** (AGORA-1758): the tracing module's globals, which every such program has now, are left out of the certificate's term where the program does not name them, and its ledger lists them.

### Added

- **`nurl-cert` covers a function that hands back a struct with a slice of its argument** (AGORA-1758), a cursor over a `Vec`.
