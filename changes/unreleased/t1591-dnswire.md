### Added

- **`stdlib/net/dnswire.nu`**: the DNS wire format (RFC 1035 §4) for clients and servers: bounds-checked reads and writes of the header and its fields, names with and without compression, and the numbers of the protocol. A read past the message is -1, never a panic; a compression pointer is followed only backwards. Its bodies use no raw memory, so a certificate reads them whole. `packages/dnsd` is built on it.

### Changed

- **`net/dnsclient.nu` reads messages through `net/dnswire.nu`**, one codec instead of two.

### Fixed

- **`dns_parse_a` takes a record only for the name it was asked for.** A label that held a dot or a NUL byte was compared as if the byte were a label's end, so a record for one label `www.abc` under `io`, or for `www.abc.io` followed by a NUL and more, was taken as an answer for `www.abc.io`. Such bytes are escaped now (RFC 4343 §2.1).
