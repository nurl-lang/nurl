### Added

- **`nurl-cert` proves code that reads an `Arc`'s payload** (AGORA-1738): `arc_new`, `arc_clone` and `arc_get` are part of the certificate's term, each with its refinement proved in `formal/B`. They were assumed, and so was every function that read a payload.
